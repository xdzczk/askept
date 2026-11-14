import AsKeptArchive
import AsKeptCore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let environment: AppEnvironment
    let library: LibraryScreenModel
    var timeZone: String?
    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderHour") private var reminderHour = 9
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @State private var verification: String?
    @State private var encryptCopy = false
    @State private var passphrase = ""
    @State private var confirm = ""
    @State private var preparing = false
    @State private var exportData: Data?
    @State private var showExporter = false
    @State private var exportName = "AsKept.askept"
    @State private var message: String?
    @State private var restoring = false
    @State private var keepBoth = false
    @State private var restorePrompt: PassphrasePrompt?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("This device") {
                    Text("This device keeps its own copy of the record. Nothing here is shared with another device, and there is no list of devices.")
                    LabeledContent("Library") {
                        Text(environment.library.root.path)
                            .font(.caption)
                            .textSelection(.enabled)
                    }
                }
                Section("Reminders") {
                    Toggle("Reminders on this device", isOn: $remindersEnabled)
                    Stepper("Hour \(reminderHour)", value: $reminderHour, in: 0...23)
                    Stepper("Minute \(reminderMinute)", value: $reminderMinute, in: 0...59)
                    Text("Reminders, when they are scheduled, belong to this device only. Turning them on here does not change any other device, and logging work somewhere else does not cancel them. The time is the property's time zone.")
                }
                Section("Copies") {
                    Text("Export and import copy a whole record. Later changes on either side are not carried across.")
                    if let last = lastCopyText {
                        Text(last)
                    } else if library.selectedID != nil {
                        Text("This device has not made a copy of the open record yet.")
                    }
                    Toggle("Encrypt this copy", isOn: $encryptCopy)
                    if encryptCopy {
                        SecureField("Passphrase", text: $passphrase)
                        SecureField("Confirm passphrase", text: $confirm)
                        Text("A forgotten passphrase cannot be recovered. AsKept does not keep it, and there is no account that can reset it.")
                    } else {
                        Text("This copy is not encrypted. Anyone who has the file can read it.")
                    }
                    Button(preparing ? "Preparing the copy…" : "Export a copy") {
                        Task { await export() }
                    }
                    .disabled(preparing || library.selectedID == nil)
                    .accessibilityIdentifier("exportCopy")
                    Button("Restore a copy") { restoring = true }
                        .accessibilityIdentifier("restoreCopy")
                    Toggle("Keep both if this library already has that record", isOn: $keepBoth)
                    Button("Verify this record") {
                        Task { await verify() }
                    }
                    if let verification {
                        Text(verification)
                    }
                    if let message {
                        Text(message).foregroundStyle(.red)
                    }
                }
                if environment.allowsSampleInSettings {
                    Section("Sample") {
                        Button("Load the sample property") {
                            Task { try? await library.loadSample() }
                        }
                    }
                }
            }
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                }
            }
        }
        .fileExporter(
            isPresented: $showExporter,
            document: ByteFile(data: exportData ?? Data()),
            contentType: RecordDocument.contentType,
            defaultFilename: exportName
        ) { result in
            if case .success = result, let id = library.selectedID {
                ExportLog.remember(id, at: environment.clock.now())
            }
            exportData = nil
        }
        .fileImporter(isPresented: $restoring, allowedContentTypes: [RecordDocument.contentType, .data]) { result in
            guard case .success(let url) = result else { return }
            Task { await restore(url) }
        }
        .sheet(item: $restorePrompt) { prompt in
            PassphraseEntry(
                title: "Open an encrypted copy",
                detail: "A forgotten passphrase cannot be recovered. AsKept does not keep it.",
                confirm: false,
                message: message
            ) { text in
                Task { await finish(prompt, passphrase: text) }
            }
        }
    }

    private var lastCopyText: String? {
        guard let id = library.selectedID, let instant = ExportLog.lastExport(id) else { return nil }
        let date = timeZone.flatMap { instant.civilDate(inTimeZone: $0) }?.isoText ?? String(instant.isoText.prefix(10))
        return "Last copy written on this device: \(date)."
    }

    private func export() async {
        message = nil
        if encryptCopy {
            guard passphrase.isEmpty == false else {
                message = "A passphrase is required."
                return
            }
            guard passphrase == confirm else {
                message = "The two passphrases do not match."
                return
            }
        }
        preparing = true
        defer { preparing = false }
        do {
            let name = library.records.first { $0.id == library.selectedID }?.name ?? "AsKept"
            exportName = RecordDocument.filename(for: name)
            exportData = try await library.exportSelected(passphrase: encryptCopy ? passphrase : nil)
            showExporter = true
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func restore(_ url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            if AgeFile.isEncrypted(data) {
                restorePrompt = PassphrasePrompt(data: data, keepBoth: keepBoth)
                return
            }
            _ = try await library.restore(data: data, keepBoth: keepBoth)
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func finish(_ prompt: PassphrasePrompt, passphrase: String) async {
        do {
            _ = try await library.restore(data: prompt.data, keepBoth: prompt.keepBoth, passphrase: passphrase)
            restorePrompt = nil
            message = nil
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func verify() async {
        do {
            guard let store = try await library.openSelected() else {
                verification = "No record is open."
                return
            }
            let report = try await Task.detached { try store.verify() }.value
            if report.damagedTitles.isEmpty && report.integrityOK && report.foreignKeysOK {
                verification = "The record checks out."
            } else {
                let names = report.damagedTitles.joined(separator: ", ")
                verification = names.isEmpty ? "The database did not check out." : "Damaged: \(names)"
            }
        } catch {
            verification = Phrasing.message(for: error)
        }
    }
}
