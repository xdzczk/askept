import AsKeptCore
import CoreGraphics
import ImageIO
import QuickLookThumbnailing
import SwiftUI
import UniformTypeIdentifiers

enum DocumentThumbnail {
    nonisolated static func cacheFile(for attachment: Attachment, in directory: URL) -> URL {
        directory.appendingPathComponent(attachment.sha256).appendingPathExtension("png")
    }

    static func load(
        _ attachment: Attachment, property: PropertyScreenModel, in directory: URL? = nil
    ) async throws -> CGImage? {
        guard let type = DocumentFile.type(of: attachment), type.conforms(to: .image) || type.conforms(to: .pdf) else {
            return nil
        }
        let directory = directory ?? URL.cachesDirectory.appendingPathComponent("AsKept/thumbnails", isDirectory: true)
        let cache = cacheFile(for: attachment, in: directory)
        if FileManager.default.fileExists(atPath: cache.path),
           let source = CGImageSourceCreateWithURL(cache as CFURL, nil),
           let cached = CGImageSourceCreateImageAtIndex(source, 0, nil) {
            return cached
        }
        let file = try await property.documentFile(attachment, verifying: false)
        let request = QLThumbnailGenerator.Request(
            fileAt: file.url, size: CGSize(width: 80, height: 80), scale: 2, representationTypes: .thumbnail
        )
        let image = try await QLThumbnailGenerator.shared.generateBestRepresentation(for: request).cgImage
        withExtendedLifetime(file) {}
        do {
            try save(image, to: cache)
        } catch {
            // The generated image is still usable when the disposable cache cannot be written.
        }
        return image
    }

    private static func save(_ image: CGImage, to cache: URL) throws {
        let bytes = NSMutableData()
        guard let destination = CGImageDestinationCreateWithData(bytes, UTType.png.identifier as CFString, 1, nil) else { return }
        CGImageDestinationAddImage(destination, image, nil)
        guard CGImageDestinationFinalize(destination) else { return }
        try FileManager.default.createDirectory(at: cache.deletingLastPathComponent(), withIntermediateDirectories: true)
        try (bytes as Data).write(to: cache, options: .atomic)
    }
}
