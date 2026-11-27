import AsKeptArchive
import AsKeptCore
import AsKeptStore
import CoreTransferable
import Foundation
import UniformTypeIdentifiers

/// Owns the temporary name Quick Look needs to recognize the original format.
struct DocumentFile: Identifiable, Sendable {
    private let workspace: ArchiveWorkspace
    let url: URL
    var id: URL { url }

    init(attachment: Attachment, store: RecordStore, verifying: Bool = true) throws {
        let workspace = try ArchiveWorkspace()
        let type = Self.type(of: attachment)
        var url = workspace.url.appendingPathComponent("Document")
        if let ext = type?.preferredFilenameExtension { url.appendPathExtension(ext) }
        try store.copyAttachment(attachment, to: url, verifying: verifying)
        self.workspace = workspace
        self.url = url
    }

    static func type(of attachment: Attachment) -> UTType? {
        if let type = UTType(mimeType: attachment.mediaType), type != .data { return type }
        return UTType(filenameExtension: (attachment.filename as NSString).pathExtension)
    }
}

/// Provider URLs may expire when their callback returns. Copy them before returning.
struct PickedPhoto: Transferable, Sendable {
    private let workspace: ArchiveWorkspace
    let url: URL
    let filename: String

    init(copying source: URL) throws {
        let workspace = try ArchiveWorkspace()
        let name = source.lastPathComponent
        let url = workspace.url.appendingPathComponent(name)
        try FileManager.default.copyItem(at: source, to: url)
        self.workspace = workspace
        self.url = url
        self.filename = name
    }

    init(captured bytes: Data, filename: String) throws {
        let workspace = try ArchiveWorkspace()
        let url = workspace.url.appendingPathComponent(filename)
        try bytes.write(to: url)
        self.workspace = workspace
        self.url = url
        self.filename = filename
    }

    static var transferRepresentation: some TransferRepresentation {
        FileRepresentation(importedContentType: .image) { received in
            try PickedPhoto(copying: received.file)
        }
    }
}
