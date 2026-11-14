#!/usr/bin/env python3
"""Check an .askept ZIP against the draft record format.

The code in this file is under the Unlicense, with the rest of spec/tools.
The format it checks is the CC0 specification.
"""

import hashlib
import json
import sys
import zipfile

MIME = "application/vnd.askept.record+zip"
KNOWN_RECORD_KEYS = {
    "attachments",
    "components",
    "contacts",
    "events",
    "maintenance_rules",
    "property",
    "spaces",
    "systems",
    "warranties",
}


def fail(message):
    print(message, file=sys.stderr)
    return 1


def main(argv):
    if len(argv) != 2:
        return fail("usage: validate_askept.py <file.askept>")
    path = argv[1]
    with open(path, "rb") as handle:
        prefix = handle.read(len(b"age-encryption.org/v1"))
    if prefix.startswith(b"age-encryption.org/v1"):
        return fail("age passphrase file; decrypt it before validating the archive")
    try:
        archive = zipfile.ZipFile(path)
    except zipfile.BadZipFile:
        return fail("truncated")
    names = archive.namelist()
    for name in names:
        if name.startswith("/") or ".." in name.split("/"):
            return fail("path traversal")
    if "mimetype" not in names or archive.read("mimetype") != MIME.encode():
        return fail("unexpected entry")
    try:
        manifest = json.loads(archive.read("manifest.json"))
        record = archive.read("record.json")
        document = json.loads(record)
    except KeyError:
        return fail("truncated")
    except json.JSONDecodeError:
        return fail("truncated")
    recorded = manifest.get("record", {})
    digest = hashlib.sha256(record).hexdigest()
    if digest != recorded.get("sha256") or len(record) != recorded.get("bytes"):
        return fail("wrong record hash")
    blobs = {}
    for name in names:
        if not name.startswith("blobs/"):
            continue
        payload = archive.read(name)
        digest = hashlib.sha256(payload).hexdigest()
        expected = name.rsplit("/", 1)[-1]
        if digest != expected:
            return fail("altered blob")
        blobs[digest] = payload
    version = str(manifest.get("format_version", ""))
    major = int(version.split(".", 1)[0] or "0")
    if major > 1:
        return fail(f"newer major {version}")
    unknown = sorted(set(document) - KNOWN_RECORD_KEYS)
    if unknown:
        print("unknown members: " + ", ".join(unknown))
    referenced = set()
    for attachment in document.get("attachments", []):
        referenced.add(attachment.get("sha256"))
    if not referenced.issubset(blobs):
        return fail("missing blob")
    if set(blobs) != referenced:
        return fail("unreferenced blob")
    print("ok")
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
