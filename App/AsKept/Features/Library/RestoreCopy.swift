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
    var canReplace: Bool { local.mode != .newerDatabaseSchema }
}

struct RestoreCopySheet: View {
    let library: LibraryScreenModel

    var body: some View {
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
                    Text("This library already contains \(collision.local.name).")
                    LabeledContent("Local record last changed", value: collision.local.updatedAt.isoText)
                    LabeledContent("Incoming copy exported", value: collision.incoming.exportedAt.isoText)
                    if collision.isOlder {
                        Text("The incoming copy is older than the local record.")
                            .fontWeight(.semibold)
                    }
                    Text("Import does not merge records. Replacing discards the current local copy after the replacement has been successfully imported.")
                    if !collision.canKeepBoth {
                        Text("Update AsKept to keep both. This version can only import the incoming copy as a read-only record.")
                    }
                    if !collision.canReplace {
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
                        Button("Cancel") { choose(.cancel) }
                    }
                }
            }
            .disabled(library.restoring)
        case nil:
            ProgressView()
        }
    }

    private func choose(_ choice: RestoreChoice) {
        Task { await library.resolveRestore(choice) }
    }
}
