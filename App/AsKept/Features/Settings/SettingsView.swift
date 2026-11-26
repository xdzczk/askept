import AsKeptArchive
import AsKeptCore
import AsKeptStore
import SwiftUI
import UniformTypeIdentifiers

struct SettingsView: View {
    let environment: AppEnvironment
    let library: LibraryScreenModel
    var timeZone: String?
    let restoreCopy: () -> Void
    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderHour") private var reminderHour = 9
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @State private var verification: String?
    @State private var encryptCopy = false
    @State private var passphrase = ""
    @State private var confirm = ""
    @State private var preparing = false
    #if !os(macOS)
    @State private var exportFile: ExportFile?
    #endif
    @State private var message: String?
    @State private var deletingRecord: RecordSummary?
    @State private var confirmDelete = false
    @State private var deletionError: String?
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
                        .onChange(of: encryptCopy) { _, _ in
                            passphrase = ""
                            confirm = ""
                        }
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
                    Button("Restore a copy", action: restoreCopy)
                        .accessibilityIdentifier("restoreCopy")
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
                if let selected = library.records.first(where: { $0.id == library.selectedID }) {
                    Section("Local property record") {
                        Button("Delete local property record…", role: .destructive) {
                            deletingRecord = selected
                            confirmDelete = true
                        }
                        .disabled(preparing || library.restoring)
                        .accessibilityIdentifier("deleteLocalRecord")
                        if let deletionError { Text(deletionError).foregroundStyle(.red) }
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
        .alert("Delete local property record?", isPresented: $confirmDelete, presenting: deletingRecord) { record in
            Button("Delete from This Device", role: .destructive) {
                Task {
                    deletionError = nil
                    do {
                        try await library.delete(record.id)
                        dismiss()
                    } catch {
                        deletionError = Phrasing.message(for: error)
                    }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: { record in
            Text("This permanently removes “\(record.name)” and its documents from this device. Exported copies stay where you saved them.")
        }
        #if !os(macOS)
        .sheet(item: $exportFile) { file in
            CopyExportPicker(file: file) { saved in
                if saved { ExportLog.remember(file.recordID, at: environment.clock.now()) }
                exportFile = nil
            }
        }
        #endif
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
        let submitted = encryptCopy ? passphrase : nil
        passphrase = ""
        confirm = ""
        preparing = true
        defer { preparing = false }
        do {
            let file = try await library.exportSelected(passphrase: submitted)
            #if os(macOS)
            if try await CopySavePanel.save(file) {
                ExportLog.remember(file.recordID, at: environment.clock.now())
            }
            #else
            exportFile = file
            #endif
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
