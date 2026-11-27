import AsKeptCore
import SwiftUI

struct FirstLaunchView: View {
    let library: LibraryScreenModel
    let restoreCopy: () -> Void
    @State private var creating = false
    @State private var loadingSample = false
    @State private var message: String?

    var body: some View {
        GeometryReader { geometry in
            ScrollView {
                VStack(alignment: .leading, spacing: RecordSpacing.page) {
                    VStack(alignment: .leading, spacing: RecordSpacing.label) {
                        AsKeptSignature(prominent: true)
                        Text("The living record of your home.")
                            .font(.title2.weight(.medium))
                            .foregroundStyle(BrandColor.primaryText)
                        Rectangle()
                            .fill(BrandColor.detail)
                            .frame(width: 36, height: 2)
                            .accessibilityHidden(true)
                        Text("Your property. Its history. Your records.")
                            .foregroundStyle(BrandColor.secondaryText)
                    }
                    VStack(alignment: .leading, spacing: RecordSpacing.row) {
                        launchAction("Create a property", icon: "plus") { creating = true }
                            .accessibilityIdentifier("createProperty")
                            .buttonStyle(.borderedProminent)
                            .controlSize(.large)
                            .keyboardShortcut(.defaultAction)
                        launchAction("Restore an .askept copy", icon: "arrow.down.doc", action: restoreCopy)
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("restoreArchive")
                        launchAction("Explore sample property", icon: "house", action: explore)
                            .buttonStyle(.bordered)
                            .accessibilityIdentifier("exploreSample")
                        if loadingSample { ProgressView("Opening sample property") }
                    }
                    .controlSize(.large)
                    .frame(maxWidth: 322, alignment: .leading)
                    .disabled(loadingSample)
                    Text("Your record stays on this device.")
                        .font(.subheadline)
                        .foregroundStyle(BrandColor.secondaryText)
                }
                .frame(maxWidth: 480, alignment: .leading)
                .padding(RecordSpacing.page)
                .frame(maxWidth: .infinity, minHeight: geometry.size.height)
            }
        }
        .sheet(isPresented: $creating) {
            NewPropertyForm(library: library)
        }
        .alert("Could not open sample property", isPresented: $message.isPresent) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func launchAction(_ title: LocalizedStringKey, icon: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: icon)
                .frame(maxWidth: .infinity, alignment: .leading)
                .multilineTextAlignment(.leading)
                .padding(.vertical, RecordSpacing.tight)
        }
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
            .recordForm()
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
