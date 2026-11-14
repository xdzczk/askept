import SwiftUI

struct SettingsView: View {
    let environment: AppEnvironment
    let library: LibraryScreenModel
    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderHour") private var reminderHour = 9
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @State private var verification: String?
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
                    Text("Export and import copy a whole record. Later changes on either side are not carried across. The file is not encrypted.")
                    Button("Verify this record") {
                        Task { await verify() }
                    }
                    if let verification {
                        Text(verification)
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
