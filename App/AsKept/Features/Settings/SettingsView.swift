import SwiftUI

struct SettingsView: View {
    let environment: AppEnvironment
    let library: LibraryScreenModel
    @AppStorage("remindersEnabled") private var remindersEnabled = true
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
                    Text("Reminders, when they are scheduled, belong to this device only. Turning them on here does not change any other device, and logging work somewhere else does not cancel them.")
                }
                Section("Copies") {
                    Text("Export and import copy a whole record. Later changes on either side are not carried across.")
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
}
