import Foundation

/// Owns temporary files through inspection, a collision prompt, and installation.
public final class ArchiveWorkspace: Sendable {
    public let url: URL

    public init() throws {
        url = FileManager.default.temporaryDirectory.appendingPathComponent("askept-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: url, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
    }

    deinit { do { try FileManager.default.removeItem(at: url) } catch {} }
}
