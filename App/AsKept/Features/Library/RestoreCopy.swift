import AsKeptArchive
import AsKeptCore
import AsKeptStore
import Foundation
import SwiftUI

struct ImportFile: Sendable {
    let url: URL
    let workspace: ArchiveWorkspace
}

enum RestoreStep {
    case passphrase(ImportFile)
    case collision(RestoreCollision)
}

enum RestoreChoice {
    case replace
    case keepBoth
    case cancel
}

struct RestoreCollision {
    let incoming: ArchiveRead<URL>
    let local: RecordSummary

    var isOlder: Bool { incoming.exportedAt < local.updatedAt }
    var canKeepBoth: Bool { incoming.fullyUnderstood }
    var canReplace: Bool { local.canOpen }
}

struct RestoreCopySheet: View {
    let library: LibraryScreenModel

    var body: some View {
        restoreForm
            .safeAreaInset(edge: .bottom) {
                if library.restoring {
                    ProgressView("Opening the copy").padding(8)
                }
            }
    }

    @ViewBuilder
    private var restoreForm: some View {
        switch library.restoreStep {
        case .passphrase:
            PassphraseEntry(
                title: "Open an encrypted copy",
                detail: "A forgotten passphrase cannot be recovered. AsKept does not keep it.",
                confirm: false,
                message: library.restoreError
            ) { text in
                Task { await library.finishRestore(passphrase: text) }
            }
            .disabled(library.restoring)
        case .collision(let collision):
            NavigationStack {
                Form {
                    if let message = library.restoreError {
                        Label(message, systemImage: "exclamationmark.triangle").foregroundStyle(.secondary)
                    }
                    Text("This library already contains \(collision.local.name).")
                    if collision.local.issue == nil {
                        LabeledContent("Local record last changed", value: copyDate(collision.local.updatedAt))
                    }
                    LabeledContent("Incoming copy exported", value: copyDate(collision.incoming.exportedAt))
                    if collision.isOlder {
                        Text("The incoming copy is older than the local record.")
                            .fontWeight(.semibold)
                    }
                    Text("Replace updates the whole local record after the incoming copy has been verified. Keep Both creates a separate property record.")
                    if !collision.canKeepBoth {
                        Text("Update AsKept to keep both. This version can only import the incoming copy as a read-only record.")
                    }
                    if let issue = collision.local.issue {
                        Text(Phrasing.message(for: StoreError.unavailable(issue)))
                        if collision.canKeepBoth {
                            Text("Keep Both restores a separate property and preserves the unavailable local record.")
                        }
                    } else if !collision.canReplace {
                        Text("The local record requires a newer version of AsKept. Update the app to replace it.")
                    }
                    if collision.canReplace {
                        Button("Replace", role: .destructive) { choose(.replace) }
                    }
                    if collision.canKeepBoth {
                        Button("Keep Both") { choose(.keepBoth) }
                    }
                }
                .formStyle(.grouped)
                .navigationTitle("Restore a copy")
                .toolbar {
                    ToolbarItem(placement: .cancellationAction) {
                        Button("Cancel") { choose(.cancel) }.keyboardShortcut(.cancelAction)
                    }
                }
            }
            .disabled(library.restoring)
        case nil:
            ProgressView()
        }
    }

    private func copyDate(_ instant: Instant) -> String {
        let date = Date(timeIntervalSince1970: Double(instant.millisecondsSinceUnixEpoch) / 1_000)
        return date.formatted(date: .abbreviated, time: .shortened)
    }

    private func choose(_ choice: RestoreChoice) {
        Task { await library.resolveRestore(choice) }
    }
}
