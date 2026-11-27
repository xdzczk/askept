import AsKeptFilesystem
import Foundation

/// Owns temporary files through inspection, a collision prompt, and installation.
public final class ArchiveWorkspace: Sendable {
    public let url: URL

    public convenience init() throws {
        try self.init(in: FileManager.default.temporaryDirectory, prefix: "askept-")
    }

    convenience init(near destination: URL, prefix: String) throws {
        try self.init(in: destination.deletingLastPathComponent(), prefix: prefix)
    }

    private init(in parent: URL, prefix: String) throws {
        let directory = parent.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false,
                                                attributes: [.posixPermissions: 0o700])
        url = directory
    }

    /// Publish a closed output on the same volume. An existing destination is preserved.
    func publishOutput(to destination: URL) throws {
        let partial = url.appendingPathComponent("output")
        let code = askept_atomic_rename(partial.path, destination.path, 0)
        if code != 0 { throw NSError(domain: NSPOSIXErrorDomain, code: Int(code)) }
    }

    /// A preflight estimate. Actual filesystem writes still handle a volume filling concurrently.
    public static func requireSpace(for sizes: some Sequence<UInt64>, at directory: URL) throws {
        let required = try sizes.reduce(UInt64(0)) { total, size in
            let (sum, overflow) = total.addingReportingOverflow(size)
            guard !overflow, sum <= Int64.max else { throw ArchiveError.archiveLimit }
            return sum
        }
        let fileSystem = try FileManager.default.attributesOfFileSystem(forPath: directory.path)
        if let free = fileSystem[.systemFreeSize] as? NSNumber, required > free.uint64Value {
            throw ArchiveError.insufficientStorage
        }
    }

    deinit { do { try FileManager.default.removeItem(at: url) } catch {} }
}
