import AsKeptArchive
import AsKeptCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers
#if os(macOS)
import AppKit
#else
import UIKit
#endif

enum ExportLog {
    static let revisionKey = "askept.lastExportRevision"
    static func remember(_ id: EntityID, at instant: Instant, defaults: UserDefaults = .standard) {
        defaults.set(instant.isoText, forKey: key(id))
        defaults.set(defaults.integer(forKey: revisionKey) &+ 1, forKey: revisionKey)
    }

    static func lastExport(_ id: EntityID, defaults: UserDefaults = .standard) -> Instant? {
        guard let text = defaults.string(forKey: key(id)) else { return nil }
        return Instant(isoText: text)
    }

    private static func key(_ id: EntityID) -> String {
        "askept.lastExport.\(id.rawValue)"
    }
}

enum RecordDocument {
    static var contentType: UTType {
        UTType(filenameExtension: "askept") ?? .data
    }

    static func filename(for name: String) -> String {
        let cleaned = name.map { character -> Character in
            if character.isLetter || character.isNumber || character == " " || character == "-" {
                return character
            }
            return "-"
        }
        let text = String(cleaned).trimmingCharacters(in: .whitespaces)
        return (text.isEmpty ? "AsKept" : text) + ".askept"
    }
}

struct ExportFile: Identifiable, Sendable {
    var id: URL { url }
    let recordID: EntityID
    let url: URL
    let workspace: ArchiveWorkspace
}

#if os(macOS)
@MainActor
enum CopySavePanel {
    static func save(_ file: ExportFile) async throws -> Bool {
        let panel = NSSavePanel()
        panel.allowedContentTypes = [RecordDocument.contentType]
        panel.nameFieldStringValue = file.url.lastPathComponent
        let response = await withCheckedContinuation { continuation in
            panel.begin { continuation.resume(returning: $0) }
        }
        guard response == .OK, let destination = panel.url else { return false }
        try await Task.detached {
            let files = FileManager.default
            let accessed = destination.startAccessingSecurityScopedResource()
            defer { if accessed { destination.stopAccessingSecurityScopedResource() } }
            let folder = try files.url(for: .itemReplacementDirectory, in: .userDomainMask,
                                       appropriateFor: destination, create: true)
            defer { do { try files.removeItem(at: folder) } catch {} }
            let staged = folder.appendingPathComponent(file.url.lastPathComponent)
            try files.copyItem(at: file.url, to: staged)
            let output = try FileHandle(forWritingTo: staged)
            defer { try? output.close() }
            try output.synchronize()
            try output.close()
            if files.fileExists(atPath: destination.path) {
                _ = try files.replaceItemAt(destination, withItemAt: staged)
            } else {
                try files.moveItem(at: staged, to: destination)
            }
        }.value
        return true
    }
}
#else
struct CopyExportPicker: UIViewControllerRepresentable {
    let file: ExportFile
    let finished: (Bool) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(finished: finished) }

    func makeUIViewController(context: Context) -> UIDocumentPickerViewController {
        let picker = UIDocumentPickerViewController(forExporting: [file.url], asCopy: true)
        picker.delegate = context.coordinator
        return picker
    }

    func updateUIViewController(_ picker: UIDocumentPickerViewController, context: Context) {}

    @MainActor
    final class Coordinator: NSObject, UIDocumentPickerDelegate {
        let finished: (Bool) -> Void
        init(finished: @escaping (Bool) -> Void) { self.finished = finished }

        func documentPicker(_ controller: UIDocumentPickerViewController, didPickDocumentsAt urls: [URL]) {
            finished(!urls.isEmpty)
        }

        func documentPickerWasCancelled(_ controller: UIDocumentPickerViewController) { finished(false) }
    }
}
#endif

struct PassphraseEntry: View {
    var title: LocalizedStringKey
    var detail: LocalizedStringKey
    var confirm: Bool
    var message: String?
    var submit: (String) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var text = ""
    @State private var again = ""
    @State private var localMessage: String?

    var body: some View {
        NavigationStack {
            Form {
                Text(detail)
                SecureField("Passphrase", text: $text)
                    .accessibilityIdentifier("passphrase")
                if confirm {
                    SecureField("Confirm passphrase", text: $again)
                        .accessibilityIdentifier("confirmPassphrase")
                }
                if let shown = localMessage ?? message {
                    Text(shown).foregroundStyle(.red)
                }
            }
            .recordForm()
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") { confirmAndSubmit() }
                        .keyboardShortcut(.defaultAction)
                        .accessibilityIdentifier("continuePassphrase")
                }
            }
        }
    }

    private func confirmAndSubmit() {
        if text.isEmpty {
            localMessage = String(localized: "A passphrase is required.")
            return
        }
        if confirm && text != again {
            localMessage = String(localized: "The two passphrases do not match.")
            return
        }
        localMessage = nil
        let submitted = text
        text = ""
        again = ""
        submit(submitted)
    }
}
