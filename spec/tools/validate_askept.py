#!/usr/bin/env python3
"""Validate a plain .askept archive with the Python standard library.

This code is under the Unlicense. The format is specified under CC0.
"""

import argparse
import datetime
import hashlib
import json
import re
import stat
import struct
import sys
import zipfile

MIME = b"application/vnd.askept.record+zip"
JSON_LIMIT = 64 * 1024**2
README_LIMIT = 1024**2
FIXED = {"mimetype", "README.txt", "manifest.json", "record.json"}
COLLECTIONS = {
    "space": "spaces", "system": "systems", "component": "components",
    "contact": "contacts", "rule": "maintenance_rules", "event": "events",
    "warranty": "warranties", "attachment": "attachments",
}
UUID = re.compile(r"[0-9a-f]{8}(?:-[0-9a-f]{4}){3}-[0-9a-f]{12}")
HASH = re.compile(r"[0-9a-f]{64}")
BLOB = re.compile(r"blobs/sha256/([0-9a-f]{2})/([0-9a-f]{64})")
VERSION = re.compile(r"(0|[1-9][0-9]{0,9})\.(0|[1-9][0-9]{0,9})")
INSTANT = re.compile(r"[0-9]{4}-[0-9]{2}-[0-9]{2}T[0-9]{2}:[0-9]{2}:[0-9]{2}\.[0-9]{3}Z")
CHUNK = 64 * 1024
EOCD = struct.Struct("<4s4H2IH")
ZIP64_LOCATOR = struct.Struct("<4sIQI")
ZIP64_EOCD = struct.Struct("<4sQ2H2I4Q")
MAX_COMMENT = 0xFFFF
CENTRAL_HEADER_SIZE = 46


class InvalidArchive(ValueError):
    pass


def require(condition, detail):
    if not condition:
        raise InvalidArchive(detail)


def matching(value, pattern):
    return isinstance(value, str) and pattern.fullmatch(value) is not None


def byte_count(value):
    return type(value) is int and 0 <= value <= (1 << 63) - 1


def instant(value):
    if not matching(value, INSTANT):
        return False
    try:
        datetime.datetime.fromisoformat(value.removesuffix("Z") + "+00:00")
    except ValueError:
        return False
    return True


def object_json(raw):
    def invalid_constant(value):
        raise InvalidArchive("non-JSON numeric value " + value)

    def unique_members(pairs):
        result = {}
        for name, value in pairs:
            require(name not in result, "duplicate JSON object member")
            result[name] = value
        return result

    def require_unicode_scalars(value):
        if isinstance(value, str):
            require(re.search(r"[\ud800-\udfff]", value) is None, "unpaired Unicode surrogate")
        elif isinstance(value, list):
            for item in value:
                require_unicode_scalars(item)
        elif isinstance(value, dict):
            for name, item in value.items():
                require_unicode_scalars(name)
                require_unicode_scalars(item)

    depth = units = 0
    quoted = escaped = False
    for byte in raw:
        if quoted:
            if escaped:
                escaped = False
            elif byte == 92:
                escaped = True
            elif byte == 34:
                quoted = False
            continue
        if byte == 34:
            quoted = True
            units += 1
        elif byte in (91, 123):
            depth += 1
            units += 1
        elif byte in (93, 125):
            depth -= 1
        elif byte in (44, 58):
            units += 1
        else:
            continue
        require(0 <= depth <= 64 and units <= 2_000_000, "JSON exceeds structural limits")
    value = json.loads(raw.decode("utf-8"), parse_constant=invalid_constant, object_pairs_hook=unique_members)
    require(isinstance(value, dict), "expected a JSON object")
    # The decoder joins valid surrogate pairs and leaves unpaired escapes as surrogates.
    if b"\\ud" in raw or b"\\uD" in raw:
        require_unicode_scalars(value)
    return value


def read_member(archive, entry, limit):
    require(entry.file_size <= limit, "archive metadata exceeds its size limit")
    with archive.open(entry) as source:
        data = source.read(limit + 1)
    require(len(data) == entry.file_size, "incorrect ZIP member size")
    return data


def central_directory(handle):
    """Return the directory offset and count after checking ZIP end records."""
    file_size = handle.seek(0, 2)
    tail_start = max(0, file_size - EOCD.size - MAX_COMMENT)
    handle.seek(tail_start)
    tail = handle.read(file_size - tail_start)
    index = tail.rfind(b"PK\x05\x06")
    require(index >= 0 and index + EOCD.size <= len(tail), "missing or truncated ZIP end record")
    _, disk, directory_disk, disk_count, count, size, offset, comment_size = EOCD.unpack_from(tail, index)
    # Reject ambiguous endings too. zipfile must read the same EOCD we checked.
    require(index + EOCD.size + comment_size == len(tail), "invalid ZIP end comment")
    require(disk == directory_disk == 0 and disk_count == count, "multi-disk ZIP")

    directory_end = tail_start + index
    locator_at = directory_end - ZIP64_LOCATOR.size
    if locator_at >= 0:
        handle.seek(locator_at)
        locator = handle.read(ZIP64_LOCATOR.size)
        if locator.startswith(b"PK\x06\x07"):
            _, locator_disk, zip64_at, total_disks = ZIP64_LOCATOR.unpack(locator)
            require(locator_disk == 0 and total_disks == 1, "multi-disk ZIP64")
            # Use the fixed layout supported by zipfile. An extensible record
            # could make zipfile interpret different bytes than this preflight.
            require(zip64_at == locator_at - ZIP64_EOCD.size, "invalid ZIP64 locator offset")
            handle.seek(zip64_at)
            signature, length, _, _, disk, directory_disk, disk_count, count64, size64, offset64 = (
                ZIP64_EOCD.unpack(handle.read(ZIP64_EOCD.size))
            )
            require(signature == b"PK\x06\x06" and length == 44, "invalid ZIP64 end record")
            require(disk == directory_disk == 0 and disk_count == count64, "multi-disk ZIP64")
            require(count in (count64, 0xFFFF) and size in (size64, 0xFFFFFFFF)
                    and offset in (offset64, 0xFFFFFFFF), "inconsistent ZIP64 end record")
            directory_end, count, size, offset = zip64_at, count64, size64, offset64

    require(size <= JSON_LIMIT, "invalid ZIP central directory size")
    require(count <= 100_000, "ZIP entry count exceeds the reader limit")
    require(offset + size == directory_end and count <= size // CENTRAL_HEADER_SIZE,
            "invalid ZIP central directory bounds")
    return offset, count


def local_zip64_sizes(extra):
    offset = 0
    while offset + 4 <= len(extra):
        tag, size = struct.unpack_from("<HH", extra, offset)
        offset += 4
        require(offset + size <= len(extra), "truncated local ZIP extra field")
        if tag == 1:
            require(size >= 16, "missing local ZIP64 sizes")
            return struct.unpack_from("<QQ", extra, offset)
        offset += size
    raise InvalidArchive("missing local ZIP64 sizes")


def entries_of(archive, handle, central_offset, count):
    entries = {}
    next_offset = 0
    infos = sorted(archive.infolist(), key=lambda entry: entry.header_offset)
    require(len(infos) == count, "incorrect ZIP directory entry count")
    for entry in infos:
        name = entry.orig_filename
        require(not name.startswith("/") and "\\" not in name and ".." not in name.split("/"), "path traversal")
        require(name == entry.filename and name not in entries, "duplicate or invalid ZIP entry")
        mode = stat.S_IFMT(entry.external_attr >> 16)
        require(not entry.is_dir() and mode in (0, stat.S_IFREG), "entry must be a regular file")
        require(entry.compress_type == zipfile.ZIP_STORED and entry.compress_size == entry.file_size,
                "entry must be stored")
        require(entry.flag_bits & ~0x800 == 0, "unsupported ZIP entry flags")
        require(entry.header_offset == next_offset, "gap or overlap between ZIP entries")
        handle.seek(entry.header_offset)
        header = handle.read(30)
        require(len(header) == 30 and header.startswith(b"PK\x03\x04"), "missing local ZIP header")
        flags, method = struct.unpack_from("<HH", header, 6)
        crc, compressed, uncompressed, name_size, extra_size = struct.unpack_from("<IIIHH", header, 14)
        require(flags == entry.flag_bits and method == entry.compress_type and crc == entry.CRC
                and compressed in (entry.compress_size, 0xFFFF_FFFF)
                and uncompressed in (entry.file_size, 0xFFFF_FFFF)
                and handle.read(name_size) == name.encode("utf-8"), "inconsistent local ZIP header")
        next_offset += 30 + name_size + extra_size + entry.file_size
        require(next_offset <= central_offset, "local ZIP entry overlaps central directory")
        if 0xFFFF_FFFF in (compressed, uncompressed):
            require(local_zip64_sizes(handle.read(extra_size)) == (entry.file_size, entry.compress_size),
                    "inconsistent local ZIP64 sizes")
        entries[name] = entry
    require(next_offset == central_offset and FIXED <= entries.keys(), "invalid ZIP layout")
    require(entries["mimetype"].header_offset == 0, "mimetype must be the first entry")
    return entries


def manifest_fields(manifest):
    require(manifest.get("format") == "askept-record", "invalid manifest format")
    version = manifest.get("format_version")
    require(matching(version, VERSION), "invalid format version")
    major, minor = map(int, version.split("."))
    require(max(major, minor) <= 0xFFFF_FFFF and major != 0, "invalid format version")
    require(major == 1, f"newer major {version}")
    require(matching(manifest.get("record_id"), UUID) and instant(manifest.get("exported_at")), "invalid record ID or export date")
    generator = manifest.get("generator")
    require(manifest.get("purpose") in ("backup", "transfer") and isinstance(generator, dict)
            and all(isinstance(generator.get(k), str) and generator[k] for k in ("name", "version")),
            "invalid purpose or generator")
    record = manifest.get("record")
    require(isinstance(record, dict) and record.get("path") == "record.json"
            and matching(record.get("sha256"), HASH) and byte_count(record.get("bytes")), "invalid record declaration")
    declarations = manifest.get("blobs")
    require(isinstance(declarations, list), "missing blob declarations")
    blobs = {}
    for declaration in declarations:
        require(isinstance(declaration, dict) and matching(declaration.get("sha256"), HASH)
                and byte_count(declaration.get("bytes")), "invalid blob declaration")
        digest = declaration["sha256"]
        require(digest not in blobs, "duplicate blob declaration")
        blobs[digest] = declaration["bytes"]
    return record, blobs


def record_blobs(record, record_id):
    property_ = record.get("property")
    require(isinstance(property_, dict) and property_.get("id") == record_id, "record ID mismatch")
    seen = {record_id}

    def claim(row):
        require(isinstance(row, dict) and matching(row.get("id"), UUID), "invalid entity identifier")
        id_ = row["id"]
        require(id_ not in seen, "duplicate entity identifier")
        seen.add(id_)
        return id_

    rows = {}
    ids = {}
    for kind, key in COLLECTIONS.items():
        items = record.get(key, [])
        require(isinstance(items, list), f"invalid {key} collection")
        rows[kind] = items
        ids[kind] = {claim(item) for item in items}

    def ref(row, field, kind, optional=False):
        if optional and field not in row:
            return
        value = row.get(field)
        require(matching(value, UUID) and value in ids[kind], "dangling reference")

    def target(row, field, kinds):
        value = row.get(field)
        require(isinstance(value, dict) and value.get("type") in kinds, "unknown reference type")
        kind = value["type"]
        if kind != "property":
            ref(value, "id", kind)
        return kind, value.get("id")

    def acyclic(items, field):
        edges = {row["id"]: row[field] for row in items if field in row}
        checked = set()
        for start in edges:
            path = set()
            node = start
            while node is not None and node not in checked:
                require(node not in path, "cyclic record hierarchy")
                path.add(node)
                node = edges.get(node)
            checked.update(path)

    for kind in ("space", "system", "component"):
        for row in rows[kind]:
            ref(row, "parent_id", kind, optional=True)
        acyclic(rows[kind], "parent_id")
    for component in rows["component"]:
        ref(component, "replaced_by_id", "component", optional=True)
        for kind in ("space", "system"):
            members = component.get(f"{kind}_ids", [])
            require(isinstance(members, list) and all(matching(i, UUID) and i in ids[kind] for i in members)
                    and len(members) == len(set(members)), "invalid component memberships")
        for spec in component.get("specs", []):
            claim(spec)
    acyclic(rows["component"], "replaced_by_id")
    for kind in ("rule", "event"):
        for row in rows[kind]:
            target(row, "subject", ("property", "component", "space", "system"))
            ref(row, "contact_id", "contact", optional=True)
            if kind == "event":
                ref(row, "rule_id", "rule", optional=True)
    for row in rows["warranty"]:
        ref(row, "component_id", "component")
        ref(row, "contact_id", "contact", optional=True)

    blobs = {}
    for attachment in rows["attachment"]:
        digest, size = attachment.get("sha256"), attachment.get("byte_size")
        require(matching(digest, HASH) and byte_count(size) and blobs.setdefault(digest, size) == size,
                "invalid attachment size or hash")
        targets = set()
        for link in attachment.get("links", []):
            claim(link)
            linked = target(link, "target", ("component", "space", "system", "event"))
            require(linked not in targets, "duplicate attachment link")
            targets.add(linked)
    return blobs


def validate(path):
    with open(path, "rb") as handle:
        require(handle.read(22) != b"age-encryption.org/v1\n", "decrypt the age file before validation")
        # zipfile loads the full central directory during initialization. Bound it first.
        offset, count = central_directory(handle)
        with zipfile.ZipFile(handle) as archive:
            entries = entries_of(archive, handle, offset, count)
            require(read_member(archive, entries["mimetype"], len(MIME)) == MIME, "incorrect mimetype")
            read_member(archive, entries["README.txt"], README_LIMIT).decode("utf-8")
            manifest = object_json(read_member(archive, entries["manifest.json"], JSON_LIMIT))
            declaration, blobs = manifest_fields(manifest)
            record = read_member(archive, entries["record.json"], JSON_LIMIT)
            require(len(record) == declaration["bytes"]
                    and hashlib.sha256(record).hexdigest() == declaration["sha256"], "wrong record hash or size")
            document = object_json(record)
            require(record_blobs(document, manifest["record_id"]) == blobs, "manifest does not match attachment blobs")

            present = set()
            for name, entry in entries.items():
                if name in FIXED:
                    continue
                match = BLOB.fullmatch(name)
                require(match and match[1] == match[2][:2], "unexpected ZIP entry")
                digest = match[2]
                require(digest in blobs, "undeclared blob")
                require(entry.file_size == blobs[digest], "incorrect blob size")
                actual = hashlib.sha256()
                remaining = blobs[digest]
                with archive.open(entry) as source:
                    while chunk := source.read(CHUNK):
                        remaining -= len(chunk)
                        require(remaining >= 0, "incorrect blob size")
                        actual.update(chunk)
                require(remaining == 0 and actual.hexdigest() == digest, "altered blob")
                present.add(digest)
            require(present == blobs.keys(), "missing blob")
            return manifest, document


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive")
    parser.add_argument("--fingerprint", action="store_true", help="print the verified snapshot and blob digests")
    args = parser.parse_args()
    try:
        manifest, record = validate(args.archive)
    except (OSError, ValueError, KeyError, TypeError, zipfile.BadZipFile) as error:
        print(error, file=sys.stderr)
        return 1
    if args.fingerprint:
        fingerprint = {
            "record_id": manifest["record_id"],
            "record_sha256": manifest["record"]["sha256"],
            "blobs": sorted(manifest["blobs"], key=lambda blob: blob["sha256"]),
        }
        print(json.dumps(fingerprint, indent=2, sort_keys=True))
        return 0
    unknown = sorted(set(record) - {"property", *COLLECTIONS.values()})
    if unknown:
        print("unknown members: " + ", ".join(unknown))
    print("ok")
    return 0


if __name__ == "__main__":
    sys.exit(main())
