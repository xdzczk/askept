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

    deinit { do { try FileManager.default.removeItem(at: url) } catch {} }
}
