import AsKeptCore
import Foundation

public enum ArchiveError: Error, Equatable {
    case truncated
    case invalidManifest
    case invalidRecord
    case archiveLimit
    case insufficientStorage
    case wrongRecordHash
    case missingBlob
    case alteredBlob
    case unreferencedBlob
    case unexpectedEntry
    case duplicateEntry
    case pathTraversal
    case duplicateIdentifier(String)
    case danglingReference(String)
    case newerMajor(String)
}

public struct ArchiveRead<Blob: Sendable>: Sendable {
    public let manifestJSON: Data
    public let recordJSON: Data
    public let snapshot: RecordSnapshot
    public let blobs: [String: Blob]
    public let fullyUnderstood: Bool
    public let formatVersion: String
    public let exportedAt: Instant
    public let recordID: EntityID
    // Files from an archive stay available while the reader's result is retained.
    let workspace: ArchiveWorkspace?
}

/// A .askept file contains JSON metadata and stored (uncompressed) original blobs.
public enum AsKeptArchive {
    public static let mimeType = "application/vnd.askept.record+zip"
    public static let readme = """
    This is an AsKept record, a ZIP archive of one property.
    record.json describes the property. Files under blobs/sha256 are the original documents, named by their SHA-256.
    This ZIP is not encrypted. A copy may be wrapped in an age passphrase file. That passphrase is not stored, and a forgotten one cannot be recovered.
    """
    private static let jsonLimit: UInt64 = 64 * 1024 * 1024
    private static let readmeLimit: UInt64 = 1024 * 1024

    public static func export(snapshot: RecordSnapshot, blobs: [String: Data], exportedAt: Instant) throws -> Data {
        try snapshot.validate()
        let sizes = try attachmentSizes(snapshot)
        guard Set(blobs.keys) == Set(sizes.keys) else { throw ArchiveError.unreferencedBlob }
        for (hash, bytes) in blobs {
            guard SHA256.hex(bytes) == hash, UInt64(bytes.count) == sizes[hash] else { throw ArchiveError.alteredBlob }
        }
        let record = try RecordJSON.encode(snapshot)
        let manifest = Manifest.encode(snapshot: snapshot, record: record, blobs: sizes, exportedAt: exportedAt)
        return try reexport(manifest: manifest, record: record, blobs: blobs)
    }

    /// Convenience API for small fixtures.
    public static func reexport(manifest: Data, record: Data, blobs: [String: Data]) throws -> Data {
        try validateOutputMetadata(manifest, record, blobCount: blobs.count)
        var entries = metadataEntries(manifest: manifest, record: record)
        for (hash, data) in blobs.sorted(by: { $0.key < $1.key }) {
            entries.append(StoredZip.Entry(name: blobPath(hash), data: data))
        }
        return try StoredZip.archive(entries)
    }

    public static func export(
        snapshot: RecordSnapshot, exportedAt: Instant, to destination: URL, blob: (String) throws -> URL
    ) throws {
        try snapshot.validate()
        let sizes = try attachmentSizes(snapshot)
        let record = try RecordJSON.encode(snapshot)
        let manifest = Manifest.encode(snapshot: snapshot, record: record, blobs: sizes, exportedAt: exportedAt)
        try write(manifest: manifest, record: record, sizes: sizes, to: destination, blob: blob)
    }

    public static func reexport(manifest: Data, record: Data, to destination: URL, blob: (String) throws -> URL) throws {
        let (header, _) = try decode(manifest: manifest, record: record)
        try write(manifest: manifest, record: record, sizes: header.blobs, to: destination, blob: blob)
    }

    public static func read(_ data: Data) throws -> ArchiveRead<Data> {
        let workspace = try ArchiveWorkspace()
        let file = workspace.url.appendingPathComponent("input")
        try data.write(to: file)
        let (manifest, record, header, decoded, zip, members) = try open(file)
        let blobs = try members.mapValues { member in
            try zip.read(member, limit: member.size)
        }
        for (hash, bytes) in blobs {
            guard SHA256.hex(bytes) == hash else { throw ArchiveError.alteredBlob }
        }
        return try result(manifest: manifest, record: record, header: header, decoded: decoded, blobs: blobs)
    }

    public static func read(from source: URL) throws -> ArchiveRead<URL> {
        guard source.isFileURL, try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ArchiveError.unexpectedEntry
        }
        let (manifest, record, header, decoded, zip, members) = try open(source)
        let workspace = try ArchiveWorkspace()
        try ArchiveWorkspace.requireSpace(for: header.blobs.values, at: workspace.url)
        var blobs: [String: URL] = [:]
        for hash in members.keys.sorted() {
            guard let member = members[hash] else { throw ArchiveError.missingBlob }
            let file = workspace.url.appendingPathComponent(hash)
            try Data().write(to: file)
            let output = try FileHandle(forWritingTo: file)
            defer { output.closeFile() }
            var digest = SHA256()
            try zip.stream(member, limit: member.size) { chunk in
                try output.write(contentsOf: chunk)
                digest.update(chunk)
            }
            guard digest.hexDigest() == hash else { throw ArchiveError.alteredBlob }
            try output.synchronize()
            blobs[hash] = file
        }
        return try result(manifest: manifest, record: record, header: header, decoded: decoded, blobs: blobs, workspace: workspace)
    }

    /// Revalidates retained documents and their original blobs before lift or re-export.
    public static func readRetained(manifest: Data, record: Data, blob: (String) throws -> URL) throws -> ArchiveRead<URL> {
        let (header, decoded) = try decode(manifest: manifest, record: record)
        var files: [String: URL] = [:]
        for (hash, size) in header.blobs {
            let file = try blob(hash)
            try verify(file, size: size, hash: hash)
            files[hash] = file
        }
        return try result(manifest: manifest, record: record, header: header, decoded: decoded, blobs: files)
    }

    private static func open(_ source: URL) throws -> (Data, Data, Manifest, RecordJSON.Decoded, StoredZip, [String: StoredZip.Member]) {
        let zip = try StoredZip(at: source, reading: true)
        var entries: [String: StoredZip.Member] = [:]
        for member in try zip.members() {
            guard entries.updateValue(member, forKey: member.name) == nil else { throw ArchiveError.duplicateEntry }
        }
        guard let mime = entries.removeValue(forKey: "mimetype"), mime.offset == 0,
              mime.size == mimeType.utf8.count, try zip.read(mime, limit: 128) == Data(mimeType.utf8),
              let readme = entries.removeValue(forKey: "README.txt"),
              String(data: try zip.read(readme, limit: readmeLimit), encoding: .utf8) != nil
        else { throw ArchiveError.unexpectedEntry }
        guard let headerMember = entries.removeValue(forKey: "manifest.json"),
              let recordMember = entries.removeValue(forKey: "record.json") else { throw ArchiveError.truncated }

        let manifest = try zip.read(headerMember, limit: jsonLimit)
        let header = try Manifest(manifest)
        guard header.recordSize == recordMember.size else { throw ArchiveError.wrongRecordHash }
        let record = try zip.read(recordMember, limit: jsonLimit)
        let decoded = try decodeRecord(record, header: header)

        var members: [String: StoredZip.Member] = [:]
        for (name, member) in entries {
            let hash = String(name.suffix(64))
            guard Manifest.isHash(hash), name == blobPath(hash) else { throw ArchiveError.unexpectedEntry }
            guard let expected = header.blobs[hash] else { throw ArchiveError.unreferencedBlob }
            guard member.size == expected else { throw ArchiveError.alteredBlob }
            members[hash] = member
        }
        guard members.count == header.blobs.count else { throw ArchiveError.missingBlob }
        return (manifest, record, header, decoded, zip, members)
    }

    private static func decode(manifest: Data, record: Data) throws -> (Manifest, RecordJSON.Decoded) {
        guard manifest.count <= jsonLimit, record.count <= jsonLimit else { throw ArchiveError.archiveLimit }
        let header = try Manifest(manifest)
        return (header, try decodeRecord(record, header: header))
    }

    private static func decodeRecord(_ record: Data, header: Manifest) throws -> RecordJSON.Decoded {
        guard record.count == header.recordSize, SHA256.hex(record) == header.recordHash else { throw ArchiveError.wrongRecordHash }
        let decoded = try RecordJSON.decode(record)
        let snapshot = decoded.snapshot
        guard snapshot.property.id == header.recordID else { throw ArchiveError.danglingReference(header.recordID.rawValue) }
        do {
            try snapshot.validate()
        } catch let error as RecordValidationError {
            switch error.code {
            case .duplicateIdentifier(let id): throw ArchiveError.duplicateIdentifier(id.rawValue)
            case .missingReference(_, _, let id): throw ArchiveError.danglingReference(id.rawValue)
            default: throw ArchiveError.danglingReference(snapshot.property.id.rawValue)
            }
        }
        let referenced = try attachmentSizes(snapshot)
        if !Set(referenced.keys).isSubset(of: Set(header.blobs.keys)) { throw ArchiveError.missingBlob }
        if Set(referenced.keys) != Set(header.blobs.keys) { throw ArchiveError.unreferencedBlob }
        guard referenced == header.blobs else { throw ArchiveError.alteredBlob }
        return decoded
    }

    private static func result<Blob>(
        manifest: Data, record: Data, header: Manifest, decoded: RecordJSON.Decoded, blobs: [String: Blob],
        workspace: ArchiveWorkspace? = nil
    ) throws -> ArchiveRead<Blob> {
        ArchiveRead(manifestJSON: manifest, recordJSON: record, snapshot: decoded.snapshot, blobs: blobs,
                    fullyUnderstood: try decoded.isFullyUnderstood(record), formatVersion: header.version,
                    exportedAt: header.exportedAt, recordID: header.recordID, workspace: workspace)
    }

    private static func attachmentSizes(_ snapshot: RecordSnapshot) throws -> [String: UInt64] {
        var sizes: [String: UInt64] = [:]
        for attachment in snapshot.attachments {
            guard Manifest.isHash(attachment.sha256), let size = UInt64(exactly: attachment.byteSize)
            else { throw ArchiveError.alteredBlob }
            if let existing = sizes.updateValue(size, forKey: attachment.sha256), existing != size {
                throw ArchiveError.alteredBlob
            }
        }
        return sizes
    }

    private static func write(
        manifest: Data, record: Data, sizes: [String: UInt64], to destination: URL, blob: (String) throws -> URL
    ) throws {
        try validateOutputMetadata(manifest, record, blobCount: sizes.count)
        // Do not expose an incomplete output even if the disk fills.
        let workspace = try ArchiveWorkspace(near: destination, prefix: ".askept-export-")
        let partial = workspace.url.appendingPathComponent("output")
        let reserve = UInt64(manifest.count + record.count + 1024) + UInt64(sizes.count) * 512
        let forceZIP64 = try needsZIP64(sizes: sizes.values, overhead: reserve, entries: sizes.count + 4)
        try ArchiveWorkspace.requireSpace(for: [reserve] + sizes.values, at: workspace.url)
        let zip = try StoredZip(at: partial, reading: false, forceZIP64: forceZIP64)
        for entry in metadataEntries(manifest: manifest, record: record) { try zip.add(entry) }
        for (hash, size) in sizes.sorted(by: { $0.key < $1.key }) {
            let source = try blob(hash)
            try verify(source, size: size, hash: hash)
            try zip.addFile(source, name: blobPath(hash), size: size)
        }
        try zip.finish()
        let output = try FileHandle(forWritingTo: partial)
        do {
            try output.synchronize()
            try output.close()
        } catch {
            try? output.close()
            throw error
        }
        try workspace.publishOutput(to: destination)
    }

    private static func validateOutputMetadata(_ manifest: Data, _ record: Data, blobCount: Int) throws {
        guard manifest.count <= jsonLimit, record.count <= jsonLimit, blobCount <= ZipDirectory.maxEntries - 4 else {
            throw ArchiveError.archiveLimit
        }
        try JSONText.checkComplexity(manifest)
        try JSONText.checkComplexity(record)
    }

    static func needsZIP64(sizes: some Sequence<UInt64>, overhead: UInt64, entries: Int) throws -> Bool {
        var total = overhead
        for size in sizes {
            let (next, overflow) = total.addingReportingOverflow(size)
            guard !overflow, next <= Int64.max else { throw ArchiveError.archiveLimit }
            total = next
        }
        return total >= UInt32.max || entries >= UInt16.max
    }

    private static func verify(_ file: URL, size: UInt64, hash: String) throws {
        let input = try FileHandle(forReadingFrom: file)
        defer { input.closeFile() }
        guard try input.seekToEnd() == size else { throw ArchiveError.alteredBlob }
        try input.seek(toOffset: 0)
        var digest = SHA256()
        while let chunk = try input.read(upToCount: StoredZip.chunkSize), !chunk.isEmpty { digest.update(chunk) }
        guard digest.hexDigest() == hash else { throw ArchiveError.alteredBlob }
    }

    private static func metadataEntries(manifest: Data, record: Data) -> [StoredZip.Entry] {
        [
            StoredZip.Entry(name: "mimetype", data: Data(mimeType.utf8)),
            StoredZip.Entry(name: "README.txt", data: Data(readme.utf8)),
            StoredZip.Entry(name: "manifest.json", data: manifest),
            StoredZip.Entry(name: "record.json", data: record),
        ]
    }

    private static func blobPath(_ hash: String) -> String {
        "blobs/sha256/\(hash.prefix(2))/\(hash)"
    }
}
