import AsKeptCore
import SwiftUI

struct FirstLaunchView: View {
    let library: LibraryScreenModel
    let restoreCopy: () -> Void
    @State private var creating = false
    @State private var loadingSample = false
    @State private var message: String?

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 28) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("AsKept").font(.largeTitle.bold()).accessibilityAddTraits(.isHeader)
                    Text("The living record of your home.").font(.title2)
                    Text("Everything your home contains. Everything that happened to it. Everything it needs next.")
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 4) {
                    Text("Your record stays on this device.").font(.headline)
                    Text("There is no account and no cloud database.").foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Button("Create a property") { creating = true }
                        .accessibilityIdentifier("createProperty")
                        .buttonStyle(.borderedProminent)
                        .keyboardShortcut(.defaultAction)
                    Button("Restore an .askept copy", action: restoreCopy)
                        .accessibilityIdentifier("restoreArchive")
                    Button("Explore sample property") { explore() }
                        .accessibilityIdentifier("exploreSample")
                    if loadingSample { ProgressView("Opening sample property") }
                }
                .disabled(loadingSample)
            }
            .frame(maxWidth: 500, alignment: .leading)
            .padding(32)
            .frame(maxWidth: .infinity, alignment: .center)
        }
        .sheet(isPresented: $creating) {
            NewPropertyForm(library: library)
        }
        .alert("Could not open sample property", isPresented: $message.isPresent) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func explore() {
        loadingSample = true
        Task {
            defer { loadingSample = false }
            do { _ = try await library.loadSample() }
            catch { message = Phrasing.message(for: error) }
        }
    }
}

struct NewPropertyForm: View {
    let library: LibraryScreenModel

    var body: some View {
        PropertyForm(draft: .localDefaults, title: "New property") { draft in
            _ = try await library.create(draft)
        }
    }
}

struct PropertyForm: View {
    @State var draft: PropertyDraft
    var title: LocalizedStringKey
    var save: (PropertyDraft) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var message: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                Section("Property details") {
                    TextField("Name", text: $draft.name, prompt: Text("Home"))
                        .focused($nameFocused)
                        .accessibilityIdentifier("propertyName")
                    TextField("Property type", text: $draft.kind, prompt: Text("House, apartment, or other"))
                    TextField("Address", text: $draft.address, axis: .vertical)
                    TextField("Year built", text: $draft.builtYear).numericEntry()
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                }
                Section("Location and currency") {
                    TextField("Country code", text: $draft.countryCode)
                    TextField("Time zone", text: $draft.timeZone)
                    TextField("Default currency code", text: $draft.currencyCode)
                }
            }
            .disabled(working)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { commit() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(working || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("saveProperty")
                }
            }
            .alert("Could not save property", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
            #if os(macOS)
            .onAppear { nameFocused = true }
            #endif
        }
        .interactiveDismissDisabled(working)
    }

    private func commit() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await save(draft)
                dismiss()
            } catch { message = Phrasing.message(for: error) }
        }
    }
}
