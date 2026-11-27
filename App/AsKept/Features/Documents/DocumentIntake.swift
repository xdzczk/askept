import AsKeptCore
import PhotosUI
import SwiftUI
import UniformTypeIdentifiers

struct DocumentIntake: View {
    let property: PropertyScreenModel
    var target: AttachmentLinkTarget?
    var kind: Vocabulary?
    var compact = false
    @State private var importing = false
    @State private var pickingPhoto = false
    @State private var photo: PhotosPickerItem?
    @State private var working = false
    @State private var message: String?
    @State private var takingPhoto = false
    @State private var showingPaste = false

    var body: some View {
        if property.canEdit {
            Group {
                Menu("Attach document", systemImage: "paperclip") {
                    Button("Choose files", systemImage: "folder") { importing = true }
                    Button("Choose a photo", systemImage: "photo") { pickingPhoto = true }
                    #if os(iOS)
                    if DocumentCamera.isAvailable {
                        Button("Take a photo", systemImage: "camera") { takingPhoto = true }
                    }
                    #endif
                    if compact {
                        Button("Paste a file or image…", systemImage: "clipboard") { showingPaste = true }
                    }
                }
                .accessibilityIdentifier("attachDocument")
                .disabled(working)
                .popover(isPresented: $showingPaste) {
                    VStack(alignment: .leading, spacing: RecordSpacing.label) {
                        Text("Paste a file or image").font(.headline)
                        Text("Copy a file or image first, then paste it into this property.")
                            .font(.subheadline).foregroundStyle(BrandColor.secondaryText)
                        pasteButton
                        Button("Done") { showingPaste = false }.keyboardShortcut(.cancelAction)
                    }
                    .padding(RecordSpacing.section)
                    .frame(idealWidth: 260, maxWidth: 330)
                    .presentationCompactAdaptation(.popover)
                }
                if working { ProgressView("Adding documents") }
                if !compact { pasteButton }
            }
            .fileImporter(isPresented: $importing, allowedContentTypes: [.data], allowsMultipleSelection: true) { result in
                run {
                    for url in try result.get() { try await add(url) }
                }
            }
            .photosPicker(isPresented: $pickingPhoto, selection: $photo, matching: .images, preferredItemEncoding: .current)
            .onChange(of: photo) { _, item in
                guard let item else { return }
                run {
                    defer { photo = nil }
                    guard let file = try await item.loadTransferable(type: PickedPhoto.self) else {
                        throw FormError.attachmentFile
                    }
                    try await add(file.url, filename: file.filename, photo: true)
                }
            }
            #if os(iOS)
            .sheet(isPresented: $takingPhoto) {
                DocumentCamera { result in
                    takingPhoto = false
                    run {
                        let file = try result.get()
                        try await add(file.url, filename: file.filename, photo: true)
                    }
                }
            }
            #endif
            #if os(macOS)
            .onPasteCommand(of: [.fileURL, .image], perform: addProviders)
            #endif
            .alert("Could not attach document", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private var pasteButton: some View {
        PasteButton(supportedContentTypes: [.fileURL, .image]) { providers in
            showingPaste = false
            addProviders(providers)
        }
        .disabled(working)
        .accessibilityLabel("Paste a file or image")
    }

    private func addProviders(_ providers: [NSItemProvider]) {
        run {
            for provider in providers {
                if provider.hasItemConformingToTypeIdentifier(UTType.fileURL.identifier) {
                    let url: URL = try await withCheckedThrowingContinuation { continuation in
                        _ = provider.loadObject(ofClass: URL.self) { url, error in
                            if let url { continuation.resume(returning: url) }
                            else { continuation.resume(throwing: error ?? FormError.attachmentFile) }
                        }
                    }
                    try await add(url)
                } else if let type = provider.registeredContentTypes.first(where: { $0.conforms(to: .image) }) {
                    let copied: PickedPhoto = try await withCheckedThrowingContinuation { continuation in
                        _ = provider.loadFileRepresentation(forTypeIdentifier: type.identifier) { url, error in
                            continuation.resume(with: Result {
                                guard let url else { throw error ?? FormError.attachmentFile }
                                return try PickedPhoto(copying: url)
                            })
                        }
                    }
                    try await add(copied.url, filename: copied.filename, photo: true)
                }
            }
        }
    }

    private func add(_ url: URL, filename: String? = nil, photo: Bool = false) async throws {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        let name = filename ?? url.lastPathComponent
        let type = UTType(filenameExtension: (name as NSString).pathExtension)
        try await property.attach(
            from: url, filename: name, mediaType: type?.preferredMIMEType ?? "application/octet-stream",
            kind: kind ?? (photo || type?.conforms(to: .image) == true ? .AttachmentKind.photo : .AttachmentKind.other),
            target: target
        )
    }

    private func run(_ action: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { try await action() }
            catch {
                let failure = error as NSError
                guard failure.domain != NSCocoaErrorDomain || failure.code != NSUserCancelledError else { return }
                message = (error as? FormError)?.message ?? String(localized: "Check that the file is available and this device has enough space, then try again.")
            }
        }
    }
}

struct DocumentDrop: ViewModifier {
    let property: PropertyScreenModel
    var target: AttachmentLinkTarget?
    @State private var message: String?

    func body(content: Content) -> some View {
        #if os(macOS)
        if property.canEdit {
            content.dropDestination(for: URL.self) { urls, _ in
                guard urls.contains(where: \.isFileURL) else { return false }
                Task { await attach(urls.filter(\.isFileURL)) }
                return true
            }
            .alert("Could not attach dropped files", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        } else {
            content
        }
        #else
        content
        #endif
    }

    private func attach(_ urls: [URL]) async {
        for url in urls {
            let accessed = url.startAccessingSecurityScopedResource()
            defer { if accessed { url.stopAccessingSecurityScopedResource() } }
            let type = UTType(filenameExtension: url.pathExtension)
            do {
                try await property.attach(
                    from: url, filename: url.lastPathComponent,
                    mediaType: type?.preferredMIMEType ?? "application/octet-stream",
                    kind: type?.conforms(to: .image) == true ? .AttachmentKind.photo : .AttachmentKind.other, target: target
                )
            } catch {
                message = String(localized: "Check that the files are available and this device has enough space, then try again.")
            }
        }
    }
}

extension Optional where Wrapped == String {
    var isPresent: Bool {
        get { self != nil }
        set { if !newValue { self = nil } }
    }
}
