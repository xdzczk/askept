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
        try ingest(recordDirectory: recordDirectory, now: now) { temporary in
            try bytes.write(to: temporary, options: .withoutOverwriting)
            return StoredBlob(sha256: SHA256.hex(bytes), byteSize: Int64(bytes.count))
        }
    }

    public static func ingest(recordDirectory: URL, source: URL, now: Instant) throws -> StoredBlob {
        guard source.isFileURL,
              try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw StoreError.corruptRecord("The attachment source is not a regular file.")
        }
        return try ingest(recordDirectory: recordDirectory, now: now) { temporary in
            try Data().write(to: temporary, options: .withoutOverwriting)
            let output = try FileHandle(forWritingTo: temporary)
            defer { output.closeFile() }
            let blob = try digest(source) { try output.write(contentsOf: $0) }
            try output.synchronize()
            return blob
        }
    }

    private static func ingest(
        recordDirectory: URL, now: Instant, stage: (URL) throws -> StoredBlob
    ) throws -> StoredBlob {
        let files = FileManager.default
        let staging = recordDirectory.appendingPathComponent("staging", isDirectory: true)
        try files.createDirectory(at: staging, withIntermediateDirectories: true)
        let temporary = staging.appendingPathComponent(UUID().uuidString)
        defer { do { try files.removeItem(at: temporary) } catch {} }
        let blob = try stage(temporary)
        let destination = location(recordDirectory: recordDirectory, sha256: blob.sha256)
        try files.createDirectory(at: destination.deletingLastPathComponent(), withIntermediateDirectories: true)
        if files.fileExists(atPath: destination.path) {
            guard try digest(destination) == blob else { throw StoreError.corruptRecord("A stored blob did not verify.") }
        } else {
            try stamp(temporary, now: now)
            try files.moveItem(at: temporary, to: destination)
        }
        return blob
    }

    static func digest(_ source: URL, consume: (Data) throws -> Void = { _ in }) throws -> StoredBlob {
        let input = try FileHandle(forReadingFrom: source)
        defer { input.closeFile() }
        var hash = SHA256()
        var count: Int64 = 0
        while let chunk = try input.read(upToCount: 64 * 1024), !chunk.isEmpty {
            count += Int64(chunk.count)
            hash.update(chunk)
            try consume(chunk)
        }
        return StoredBlob(sha256: hash.hexDigest(), byteSize: count)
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
        var measurements: [String: StoredBlob] = [:]
        var missing: Set<String> = []
        var titles: [String] = []
        for attachment in attachments {
            let hash = attachment.sha256
            if measurements[hash] == nil && !missing.contains(hash) {
                let url = location(recordDirectory: recordDirectory, sha256: hash)
                do { measurements[hash] = try digest(url) }
                catch { missing.insert(hash) }
            }
            if let blob = measurements[hash], blob.sha256 == hash, blob.byteSize == attachment.byteSize { continue }
            titles.append(attachment.title ?? attachment.filename)
        }
        return titles
    }

    private static func stamp(_ url: URL, now: Instant) throws {
        let date = Date(timeIntervalSince1970: Double(now.millisecondsSinceUnixEpoch) / 1000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}
