import AsKeptCore
import Foundation
import SwiftUI
import UniformTypeIdentifiers

struct PassphrasePrompt: Identifiable {
    var id: String { "restore" }
    var data: Data
    var keepBoth: Bool
}

enum ExportLog {
    static func remember(_ id: EntityID, at instant: Instant, defaults: UserDefaults = .standard) {
        defaults.set(instant.isoText, forKey: key(id))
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

struct ByteFile: FileDocument {
    static var readableContentTypes: [UTType] { [RecordDocument.contentType, .data] }
    var data: Data

    init(data: Data) { self.data = data }

    init(configuration: ReadConfiguration) throws {
        data = configuration.file.regularFileContents ?? Data()
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: data)
    }
}

struct PassphraseEntry: View {
    var title: String
    var detail: String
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
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Continue") { confirmAndSubmit() }
                        .accessibilityIdentifier("continuePassphrase")
                }
            }
        }
    }

    private func confirmAndSubmit() {
        if text.isEmpty {
            localMessage = "A passphrase is required."
            return
        }
        if confirm && text != again {
            localMessage = "The two passphrases do not match."
            return
        }
        localMessage = nil
        submit(text)
    }
}
