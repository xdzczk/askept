import AsKeptArchive
import AsKeptCore
import AsKeptStore
import SwiftUI

struct SettingsView: View {
    let environment: AppEnvironment
    let library: LibraryScreenModel
    var timeZone: String?
    let restoreCopy: () -> Void
    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderHour") private var reminderHour = 9
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @AppStorage(ExportLog.revisionKey) private var exportRevision = 0
    @State private var verification: RecordVerification?
    @State private var verifying = false
    @State private var collecting = false
    @State private var encryptCopy = true
    @State private var passphrase = ""
    @State private var confirm = ""
    @State private var preparing = false
    #if !os(macOS)
    @State private var exportFile: ExportFile?
    #endif
    @State private var message: String?
    @State private var deletingRecord: RecordSummary?
    @State private var confirmDelete = false
    @State private var deleting = false
    @State private var addingProperty = false
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                Section("This device") {
                    Text("This device keeps its own property library.")
                    if let selected { LabeledContent("Open property", value: selected.name) }
                    Button("Create another property") { addingProperty = true }
                }
                reminders
                copies
                recordCheck
                if environment.allowsSampleInSettings {
                    Section("Sample property") {
                        Button("Explore sample property") { loadSample() }
                    }
                }
                if let selected, selected.canRemove {
                    Section("Local property record") {
                        Button("Delete local property record…", role: .destructive) {
                            deletingRecord = selected
                            confirmDelete = true
                        }
                        .disabled(preparing || library.restoring || deleting)
                        .accessibilityIdentifier("deleteLocalRecord")
                    }
                }
            }
            .recordForm()
            .formStyle(.grouped)
            .navigationTitle("Settings")
            .toolbar {
                ToolbarItem(placement: .confirmationAction) {
                    Button("Done") { dismiss() }
                        .keyboardShortcut(.cancelAction)
                        .disabled(preparing || deleting)
                }
            }
        }
        .sheet(isPresented: $addingProperty) { NewPropertyForm(library: library) }
        .interactiveDismissDisabled(preparing || deleting)
        .alert("AsKept settings", isPresented: $message.isPresent) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
        .alert("Delete local property record?", isPresented: $confirmDelete, presenting: deletingRecord) { record in
            Button("Delete from this device", role: .destructive) { delete(record) }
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

    private var selected: RecordSummary? {
        library.records.first { $0.id == library.selectedID }
    }

    private var reminders: some View {
        Section("Reminders") {
            Toggle("Reminders on this device", isOn: $remindersEnabled)
            if remindersEnabled {
                DatePicker("Reminder time", selection: reminderTime, displayedComponents: .hourAndMinute)
                Text("The time uses the property’s time zone.")
                    .font(.footnote).foregroundStyle(.secondary)
                if let problem = environment.reminders.lastProblem {
                    Label(problem, systemImage: "exclamationmark.circle").font(.footnote)
                }
            }
        }
    }

    private var reminderTime: Binding<Date> {
        Binding(
            get: {
                Calendar.current.date(bySettingHour: reminderHour, minute: reminderMinute, second: 0, of: Date()) ?? Date()
            },
            set: {
                let parts = Calendar.current.dateComponents([.hour, .minute], from: $0)
                reminderHour = parts.hour ?? 9
                reminderMinute = parts.minute ?? 0
            }
        )
    }

    private var copies: some View {
        Section("Copies") {
            Text("Export makes an .askept copy of the property and its documents. Later edits stay on the device where you make them.")
            if let selected, selected.canOpen {
                let last = lastCopy(selected.id, revision: exportRevision)
                if let last {
                    LabeledContent("Last successful export", value: last)
                } else {
                    Text("No copy has been exported on this device.").foregroundStyle(.secondary)
                }
                Toggle("Encrypt the copy", isOn: $encryptCopy)
                    .onChange(of: encryptCopy) { clearPassphrase() }
                if encryptCopy {
                    SecureField("Passphrase", text: $passphrase)
                    SecureField("Confirm passphrase", text: $confirm)
                    Text("You’ll need this passphrase to open the copy. A forgotten passphrase cannot be recovered.")
                        .font(.footnote).foregroundStyle(.secondary)
                } else {
                    Text("Anyone with the unencrypted file can read it.")
                        .font(.footnote).foregroundStyle(.secondary)
                }
                Button("Export a copy") { Task { await export() } }
                    .disabled(preparing)
                    .accessibilityIdentifier("exportCopy")
                if preparing { ProgressView("Preparing your copy") }
            }
            Button("Restore a copy", action: restoreCopy)
                .disabled(preparing)
                .accessibilityIdentifier("restoreCopy")
        }
    }

    private var recordCheck: some View {
        Section("Record care") {
            Button("Verify record") { Task { await verify() } }
                .disabled(verifying || selected?.canOpen != true)
                .accessibilityIdentifier("verifyRecord")
            if verifying { ProgressView("Checking documents and record") }
            if let verification {
                if verification.damagedTitles.isEmpty && verification.integrityOK && verification.foreignKeysOK {
                    Label("The record checks out.", systemImage: "checkmark.circle")
                } else {
                    if !verification.integrityOK || !verification.foreignKeysOK {
                        Label("Some record information could not be verified.", systemImage: "exclamationmark.circle")
                    }
                    if !verification.damagedTitles.isEmpty {
                        Label("Missing or damaged documents", systemImage: "exclamationmark.circle")
                        ForEach(Array(verification.damagedTitles.enumerated()), id: \.offset) { _, title in
                            Text(title)
                        }
                    }
                }
            }
            if selected?.mode == .editable {
                Button("Remove unused file data") { Task { await collect() } }.disabled(collecting)
                Text("Only file data older than 30 days that no document uses is eligible.")
                    .font(.footnote).foregroundStyle(.secondary)
            }
        }
    }

    private func lastCopy(_ id: EntityID, revision: Int) -> String? {
        guard let instant = ExportLog.lastExport(id) else { return nil }
        if let day = instant.civilDate(inTimeZone: timeZone ?? "UTC") { return RecordDate.label(.day(day)) }
        return String(instant.isoText.prefix(10))
    }

    private func clearPassphrase() {
        passphrase = ""
        confirm = ""
    }

    private func export() async {
        guard !preparing else { return }
        if encryptCopy && passphrase.isEmpty {
            message = String(localized: "A passphrase is required.")
            return
        }
        if encryptCopy && passphrase != confirm {
            message = String(localized: "The two passphrases do not match.")
            return
        }
        let submitted = encryptCopy ? passphrase : nil
        clearPassphrase()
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
            message = Phrasing.message(for: error, fallback: String(localized: "The copy could not be saved. Check the destination and available space."))
        }
    }

    private func verify() async {
        guard !verifying else { return }
        verifying = true
        verification = nil
        defer { verifying = false }
        do {
            guard let store = try await library.openSelected() else { throw StoreError.notFound }
            verification = try await Task.detached { try store.verify() }.value
        } catch {
            message = Phrasing.message(for: error, fallback: String(localized: "AsKept could not verify the open record."))
        }
    }

    private func collect() async {
        guard !collecting else { return }
        collecting = true
        defer { collecting = false }
        do {
            guard let store = try await library.openSelected() else { throw StoreError.notFound }
            let now = environment.clock.now()
            let removed = try await Task.detached { try store.garbageCollect(now: now) }.value
            message = removed.isEmpty ? String(localized: "There was no unused file data to remove.")
                : String(localized: "Unused file data was removed.")
        } catch {
            message = Phrasing.message(for: error, fallback: String(localized: "AsKept could not remove unused file data."))
        }
    }

    private func loadSample() {
        Task {
            do {
                _ = try await library.loadSample()
                dismiss()
            } catch { message = Phrasing.message(for: error) }
        }
    }

    private func delete(_ record: RecordSummary) {
        guard !deleting else { return }
        deleting = true
        Task {
            defer { deleting = false }
            do {
                try await library.delete(record.id)
                dismiss()
            } catch {
                message = Phrasing.message(for: error, fallback: String(localized: "AsKept could not remove this property from the device."))
            }
        }
    }
}
