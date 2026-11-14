import AsKeptCore
import Foundation

public enum ArchiveError: Error, Equatable {
    case truncated
    case wrongRecordHash
    case missingBlob
    case alteredBlob
    case unreferencedBlob
    case unexpectedEntry
    case pathTraversal
    case duplicateIdentifier(String)
    case danglingReference(String)
    case newerMajor(String)
}

public struct ArchiveRead: Hashable, Sendable {
    public var manifestJSON: Data
    public var recordJSON: Data
    public var snapshot: RecordSnapshot
    public var blobs: [String: Data]
    public var fullyUnderstood: Bool
    public var formatVersion: String
    public var exportedAt: Instant
    public var recordID: EntityID
}

/// A `.askept` file: an uncompressed ZIP of a manifest, `record.json`, and blobs.
public enum AsKeptArchive {
    public static let mimeType = "application/vnd.askept.record+zip"
    public static let readme = """
    This is an AsKept record, a ZIP archive of one property.
    record.json describes the property. Files under blobs/sha256 are the original documents, named by their SHA-256.
    This ZIP is not encrypted. A copy may be wrapped in an age passphrase file. That passphrase is not stored, and a forgotten one cannot be recovered.
    """

    public static func export(snapshot: RecordSnapshot, blobs: [String: Data], exportedAt: Instant) throws -> Data {
        try snapshot.validate()
        let record = RecordJSON.encode(snapshot)
        let referenced = Set(snapshot.attachments.map(\.sha256))
        guard Set(blobs.keys) == referenced else { throw ArchiveError.unreferencedBlob }
        for attachment in snapshot.attachments {
            guard let bytes = blobs[attachment.sha256], SHA256.hex(bytes) == attachment.sha256, Int64(bytes.count) == attachment.byteSize else {
                throw ArchiveError.alteredBlob
            }
        }
        let manifest = manifestJSON(snapshot: snapshot, record: record, blobs: blobs, exportedAt: exportedAt)
        var entries = [
            StoredZip.Entry(name: "mimetype", data: Data(mimeType.utf8)),
            StoredZip.Entry(name: "README.txt", data: Data(readme.utf8)),
            StoredZip.Entry(name: "manifest.json", data: manifest),
            StoredZip.Entry(name: "record.json", data: record),
        ]
        for hash in blobs.keys.sorted() {
            let prefix = String(hash.prefix(2))
            entries.append(StoredZip.Entry(name: "blobs/sha256/\(prefix)/\(hash)", data: blobs[hash] ?? Data()))
        }
        return StoredZip.archive(entries)
    }

    /// Writes a held record back out with the documents that arrived, unchanged.
    public static func reexport(manifest: Data, record: Data, blobs: [String: Data]) -> Data {
        var entries = [
            StoredZip.Entry(name: "mimetype", data: Data(mimeType.utf8)),
            StoredZip.Entry(name: "README.txt", data: Data(readme.utf8)),
            StoredZip.Entry(name: "manifest.json", data: manifest),
            StoredZip.Entry(name: "record.json", data: record),
        ]
        for hash in blobs.keys.sorted() {
            entries.append(StoredZip.Entry(name: "blobs/sha256/\(hash.prefix(2))/\(hash)", data: blobs[hash] ?? Data()))
        }
        return StoredZip.archive(entries)
    }

    public static func read(_ data: Data) throws -> ArchiveRead {
        let entries: [StoredZip.Entry]
        do {
            entries = try StoredZip.extract(data)
        } catch let error as ArchiveError {
            throw error
        } catch {
            throw ArchiveError.truncated
        }
        var files: [String: Data] = [:]
        for entry in entries {
            if files[entry.name] != nil { throw ArchiveError.unexpectedEntry }
            files[entry.name] = entry.data
        }
        guard files["mimetype"] == Data(mimeType.utf8) else { throw ArchiveError.unexpectedEntry }
        guard let manifestData = files["manifest.json"], let record = files["record.json"] else {
            throw ArchiveError.truncated
        }
        guard let manifest = try JSONSerialization.jsonObject(with: manifestData) as? [String: Any] else {
            throw ArchiveError.truncated
        }
        let version = manifest["format_version"] as? String ?? ""
        let major = Int(version.split(separator: ".").first ?? "") ?? 0
        if major > 1 { throw ArchiveError.newerMajor(version) }
        guard let recordID = EntityID(manifest["record_id"] as? String ?? "") else { throw ArchiveError.truncated }
        guard let exportedAt = Instant(isoText: manifest["exported_at"] as? String ?? "") else { throw ArchiveError.truncated }
        let recordInfo = manifest["record"] as? [String: Any]
        let expectedHash = recordInfo?["sha256"] as? String ?? ""
        let expectedBytes = (recordInfo?["bytes"] as? NSNumber)?.intValue ?? -1
        guard SHA256.hex(record) == expectedHash, record.count == expectedBytes else { throw ArchiveError.wrongRecordHash }
        let snapshot = try RecordJSON.decode(record)
        guard snapshot.property.id == recordID else { throw ArchiveError.danglingReference(recordID.rawValue) }
        do {
            try snapshot.validate()
        } catch let error as RecordValidationError {
            switch error.code {
            case .duplicateIdentifier(let id):
                throw ArchiveError.duplicateIdentifier(id.rawValue)
            case .missingReference(_, _, let id):
                throw ArchiveError.danglingReference(id.rawValue)
            default:
                throw ArchiveError.danglingReference(snapshot.property.id.rawValue)
            }
        }
        var blobs: [String: Data] = [:]
        for (name, bytes) in files where name.hasPrefix("blobs/") {
            let hash = name.split(separator: "/").last.map(String.init) ?? ""
            let prefix = String(hash.prefix(2))
            guard name == "blobs/sha256/\(prefix)/\(hash)", hash.count == 64 else { throw ArchiveError.unexpectedEntry }
            guard SHA256.hex(bytes) == hash else { throw ArchiveError.alteredBlob }
            blobs[hash] = bytes
        }
        let referenced = Set(snapshot.attachments.map(\.sha256))
        if referenced.isSubset(of: Set(blobs.keys)) == false { throw ArchiveError.missingBlob }
        if Set(blobs.keys) != referenced { throw ArchiveError.unreferencedBlob }
        for attachment in snapshot.attachments {
            guard let bytes = blobs[attachment.sha256], Int64(bytes.count) == attachment.byteSize else {
                throw ArchiveError.alteredBlob
            }
        }
        let allowed: Set<String> = ["mimetype", "README.txt", "manifest.json", "record.json"]
        for name in files.keys where allowed.contains(name) == false && name.hasPrefix("blobs/") == false {
            throw ArchiveError.unexpectedEntry
        }
        return ArchiveRead(
            manifestJSON: manifestData,
            recordJSON: record,
            snapshot: snapshot,
            blobs: blobs,
            fullyUnderstood: RecordJSON.isFullyUnderstood(record),
            formatVersion: version,
            exportedAt: exportedAt,
            recordID: recordID
        )
    }

    private static func manifestJSON(
        snapshot: RecordSnapshot,
        record: Data,
        blobs: [String: Data],
        exportedAt: Instant
    ) -> Data {
        let listed = blobs.keys.sorted().map { hash -> [String: Any] in
            ["bytes": blobs[hash]?.count ?? 0, "sha256": hash]
        }
        let object: [String: Any] = [
            "blobs": listed,
            "exported_at": exportedAt.isoText,
            "format": "askept-record",
            "format_version": "1.0",
            "generator": ["name": "AsKept for Apple platforms", "version": "0.1.0"],
            "purpose": "backup",
            "record": ["bytes": record.count, "path": "record.json", "sha256": SHA256.hex(record)],
            "record_id": snapshot.property.id.rawValue,
        ]
        return JSONText.data(from: object)
    }
}
