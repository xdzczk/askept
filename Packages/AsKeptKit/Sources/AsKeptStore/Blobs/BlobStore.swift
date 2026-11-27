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
        let values = try source.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard source.isFileURL, values.isRegularFile == true, values.isSymbolicLink == false else {
            throw StoreError.corruptRecord("A stored document is not a regular file.")
        }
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
        guard isDigest(sha256) else { throw StoreError.corruptRecord("Invalid document hash.") }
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
        let files = FileManager.default
        let hashed = root.appendingPathComponent("sha256", isDirectory: true)
        guard try isPhysicalDirectory(root), files.fileExists(atPath: hashed.path),
              try isPhysicalDirectory(hashed) else { return [] }
        var removed: [String] = []
        for bucket in try files.contentsOfDirectory(at: hashed, includingPropertiesForKeys: nil) {
            guard bucket.lastPathComponent.utf8.count == 2, try isPhysicalDirectory(bucket) else { continue }
            for url in try files.contentsOfDirectory(at: bucket, includingPropertiesForKeys: nil) {
                let name = url.lastPathComponent
                guard isDigest(name), name.hasPrefix(bucket.lastPathComponent), !referenced.contains(name) else { continue }
                let attributes = try files.attributesOfItem(atPath: url.path)
                guard attributes[.type] as? FileAttributeType == .typeRegular,
                      let modified = attributes[.modificationDate] as? Date else { continue }
                let cutoff = Date(timeIntervalSince1970: Double(now.millisecondsSinceUnixEpoch) / 1000
                                  - Double(graceDays) * 86_400)
                guard modified < cutoff else { continue }
                try files.removeItem(at: url)
                removed.append(name)
            }
        }
        return removed.sorted()
    }

    public static func damagedTitles(recordDirectory: URL, attachments: [Attachment]) -> [String] {
        var measurements: [String: StoredBlob] = [:]
        var missing: Set<String> = []
        var titles: [String] = []
        for attachment in attachments {
            let hash = attachment.sha256
            if isDigest(hash), measurements[hash] == nil && !missing.contains(hash) {
                let url = location(recordDirectory: recordDirectory, sha256: hash)
                do { measurements[hash] = try digest(url) }
                catch { missing.insert(hash) }
            }
            if let blob = measurements[hash], blob.sha256 == hash, blob.byteSize == attachment.byteSize { continue }
            titles.append(attachment.title ?? attachment.filename)
        }
        return titles
    }

    private static func isDigest(_ text: String) -> Bool {
        text.utf8.count == 64 && text.utf8.allSatisfy { (48...57).contains($0) || (97...102).contains($0) }
    }

    private static func isPhysicalDirectory(_ url: URL) throws -> Bool {
        let values = try url.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        return values.isDirectory == true && values.isSymbolicLink == false
    }

    private static func stamp(_ url: URL, now: Instant) throws {
        let date = Date(timeIntervalSince1970: Double(now.millisecondsSinceUnixEpoch) / 1000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
    }
}
