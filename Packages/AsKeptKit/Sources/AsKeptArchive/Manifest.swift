import AsKeptCore
import CoreFoundation
import Foundation

struct Manifest {
    let version: String
    let recordID: EntityID
    let exportedAt: Instant
    let recordHash: String
    let recordSize: UInt64
    let blobs: [String: UInt64]

    init(_ bytes: Data) throws {
        let parsed: Any
        do { parsed = try JSONText.parseUTF8(bytes) }
        catch ArchiveError.archiveLimit { throw ArchiveError.archiveLimit }
        catch { throw ArchiveError.invalidManifest }
        guard let manifest = parsed as? [String: Any],
              manifest["format"] as? String == "askept-record",
              let version = manifest["format_version"] as? String,
              let major = Self.majorVersion(version)
        else { throw ArchiveError.invalidManifest }
        if major > 1 { throw ArchiveError.newerMajor(version) }
        guard major == 1,
              let id = manifest["record_id"] as? String, let recordID = EntityID(id),
              let exported = manifest["exported_at"] as? String, let exportedAt = Instant(isoText: exported),
              let purpose = manifest["purpose"] as? String, ["backup", "transfer"].contains(purpose),
              let generator = manifest["generator"] as? [String: Any],
              let name = generator["name"] as? String, !name.isEmpty,
              let release = generator["version"] as? String, !release.isEmpty,
              let record = manifest["record"] as? [String: Any], record["path"] as? String == "record.json",
              let recordHash = record["sha256"] as? String, Self.isHash(recordHash),
              let recordSize = Self.size(record["bytes"]),
              let declarations = manifest["blobs"] as? [[String: Any]]
        else { throw ArchiveError.invalidManifest }
        var blobs: [String: UInt64] = [:]
        for entry in declarations {
            guard let hash = entry["sha256"] as? String, Self.isHash(hash),
                  let size = Self.size(entry["bytes"]), blobs.updateValue(size, forKey: hash) == nil
            else { throw ArchiveError.invalidManifest }
        }
        self.version = version
        self.recordID = recordID
        self.exportedAt = exportedAt
        self.recordHash = recordHash
        self.recordSize = recordSize
        self.blobs = blobs
    }

    static func encode(snapshot: RecordSnapshot, record: Data, blobs: [String: UInt64], exportedAt: Instant) -> Data {
        JSONText.data(from: [
            "blobs": blobs.sorted { $0.key < $1.key }.map { ["sha256": $0.key, "bytes": $0.value] as [String: Any] },
            "exported_at": exportedAt.isoText,
            "format": "askept-record",
            "format_version": "1.0",
            "generator": ["name": "AsKept for Apple platforms", "version": "0.1.0"],
            "purpose": "backup",
            "record": ["bytes": record.count, "path": "record.json", "sha256": SHA256.hex(record)],
            "record_id": snapshot.property.id.rawValue,
        ])
    }

    static func isHash(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func size(_ field: Any?) -> UInt64? {
        guard let number = field as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              !["f", "d"].contains(String(cString: number.objCType)),
              let value = Int64(number.stringValue), value >= 0
        else { return nil }
        return UInt64(value)
    }

    private static func majorVersion(_ version: String) -> UInt32? {
        let parts = version.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 2, parts.allSatisfy({ part in
            !part.isEmpty && (part.count == 1 || part.first != "0")
                && part.utf8.allSatisfy { (48...57).contains($0) } && UInt32(part) != nil
        }) else { return nil }
        return UInt32(parts[0])
    }
}
