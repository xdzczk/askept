import AsKeptCore
import Foundation

public struct StoredBlob: Hashable, Sendable {
    public var sha256: String
    public var byteSize: Int64
}

public struct RecordVerification: Hashable, Sendable {
    public var damagedTitles: [String]
    public var integrityOK: Bool
    public var foreignKeysOK: Bool
}

/// Content-addressed files for one record directory. Rows are the caller's job.
public enum BlobStore {
    public static let graceDays = 30

    public static func location(recordDirectory: URL, sha256: String) -> URL {
        let prefix = String(sha256.prefix(2))
        return recordDirectory
            .appendingPathComponent("blobs", isDirectory: true)
            .appendingPathComponent("sha256", isDirectory: true)
            .appendingPathComponent(prefix, isDirectory: true)
            .appendingPathComponent(sha256, isDirectory: false)
    }

    /// Writes the bytes into `blobs/` before any database row exists.
    /// The same bytes are stored once. `now` is the file's age for garbage collection.
    public static func ingest(recordDirectory: URL, bytes: Data, now: Instant) throws -> StoredBlob {
        let hash = SHA256.hex(bytes)
        let destination = location(recordDirectory: recordDirectory, sha256: hash)
        if FileManager.default.fileExists(atPath: destination.path) {
            return StoredBlob(sha256: hash, byteSize: Int64(bytes.count))
        }
        let staging = recordDirectory.appendingPathComponent("staging", isDirectory: true)
        try FileManager.default.createDirectory(at: staging, withIntermediateDirectories: true)
        let temporary = staging.appendingPathComponent(hash)
        try bytes.write(to: temporary, options: .atomic)
        let stagedHash = SHA256.hex(try Data(contentsOf: temporary))
        guard stagedHash == hash else { throw StoreError.corruptRecord("Staged bytes changed while hashing.") }
        try FileManager.default.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if FileManager.default.fileExists(atPath: destination.path) == false {
            try FileManager.default.moveItem(at: temporary, to: destination)
        } else {
            try? FileManager.default.removeItem(at: temporary)
        }
        try stamp(destination, now: now)
        return StoredBlob(sha256: hash, byteSize: Int64(bytes.count))
    }

    public static func read(recordDirectory: URL, sha256: String) throws -> Data {
        let url = location(recordDirectory: recordDirectory, sha256: sha256)
        guard FileManager.default.fileExists(atPath: url.path) else { throw StoreError.notFound }
        return try Data(contentsOf: url)
    }

    /// Removes a blob only when nothing references it and it is older than `graceDays`.
    public static func garbageCollect(
        recordDirectory: URL,
        referenced: Set<String>,
        now: Instant,
        graceDays: Int = BlobStore.graceDays
    ) throws -> [String] {
        let root = recordDirectory.appendingPathComponent("blobs", isDirectory: true)
        guard FileManager.default.fileExists(atPath: root.path) else { return [] }
        let files = try FileManager.default.subpathsOfDirectory(atPath: root.path)
        var removed: [String] = []
        for relative in files {
            let url = root.appendingPathComponent(relative)
            var isDirectory: ObjCBool = false
            guard FileManager.default.fileExists(atPath: url.path, isDirectory: &isDirectory), isDirectory.boolValue == false else {
                continue
            }
            let name = url.lastPathComponent
            if referenced.contains(name) { continue }
            let attributes = try FileManager.default.attributesOfItem(atPath: url.path)
            let modified = attributes[.modificationDate] as? Date ?? Date(timeIntervalSince1970: 0)
            let ageMilliseconds = now.millisecondsSinceUnixEpoch - Int64(modified.timeIntervalSince1970 * 1000)
            let grace = Int64(graceDays) * 86_400_000
            guard ageMilliseconds > grace else { continue }
            try FileManager.default.removeItem(at: url)
            removed.append(name)
        }
        return removed.sorted()
    }

    public static func damagedTitles(recordDirectory: URL, attachments: [Attachment]) -> [String] {
        var titles: [String] = []
        for attachment in attachments {
            let url = location(recordDirectory: recordDirectory, sha256: attachment.sha256)
            guard let data = try? Data(contentsOf: url), SHA256.hex(data) == attachment.sha256, Int64(data.count) == attachment.byteSize else {
                titles.append(attachment.title ?? attachment.filename)
                continue
            }
        }
        return titles
    }

    private static func stamp(_ url: URL, now: Instant) throws {
        let date = Date(timeIntervalSince1970: Double(now.millisecondsSinceUnixEpoch) / 1000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}
