import AsKeptCore
import SwiftUI
import UniformTypeIdentifiers

struct FirstLaunchView: View {
    let library: LibraryScreenModel
    @State private var draft = PropertyDraft()
    @State private var creating = false
    @State private var restoring = false
    @State private var keepBoth = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            VStack(alignment: .leading, spacing: 24) {
                VStack(alignment: .leading, spacing: 8) {
                    Text("AsKept")
                        .font(.largeTitle.bold())
                    Text("The record stays on this device.")
                        .font(.title3)
                    Text("There is no account. Another device does not see this library. A file you export later is a copy, and later changes are not carried across.")
                        .foregroundStyle(.secondary)
                }
                VStack(alignment: .leading, spacing: 12) {
                    Button("Create a property") { creating = true }
                        .accessibilityIdentifier("createProperty")
                        .buttonStyle(.borderedProminent)
                    Button("Restore from an .askept file") { restoring = true }
                        .accessibilityIdentifier("restoreArchive")
                    Toggle("Keep both if this library already has that record", isOn: $keepBoth)
                    Button("Explore the sample property") {
                        Task { await explore() }
                    }
                    .accessibilityIdentifier("exploreSample")
                }
                if let message {
                    Text(message).foregroundStyle(.red)
                }
                Spacer()
            }
            .padding(32)
            .frame(maxWidth: 560, alignment: .leading)
            .navigationTitle("Start")
        }
        .sheet(isPresented: $creating) {
            PropertyForm(draft: $draft, title: "New property") {
                Task { await create() }
            }
        }
        .fileImporter(isPresented: $restoring, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            Task { await restore(url) }
        }
    }

    private func create() async {
        do {
            _ = try await library.create(draft)
            creating = false
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func restore(_ url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        do {
            let data = try Data(contentsOf: url)
            _ = try await library.restore(data: data, keepBoth: keepBoth)
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func explore() async {
        do {
            _ = try await library.loadSample()
        } catch {
            message = Phrasing.message(for: error)
        }
    }
}

struct PropertyForm: View {
    @Binding var draft: PropertyDraft
    var title: String
    var save: () -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $draft.name)
                    .accessibilityIdentifier("propertyName")
                TextField("Kind", text: $draft.kind)
                TextField("Address", text: $draft.address)
                TextField("Country code", text: $draft.countryCode)
                TextField("Time zone", text: $draft.timeZone)
                TextField("Currency", text: $draft.currencyCode)
                TextField("Year built", text: $draft.builtYear)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                if let message {
                    Text(message).foregroundStyle(.red)
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { validateAndSave() }
                        .accessibilityIdentifier("saveProperty")
                }
            }
        }
    }

    private func validateAndSave() {
        guard let id = EntityID("00000000-0000-7000-8000-000000000001"),
              let now = Instant(isoText: "2026-01-01T00:00:00.000Z") else {
            return
        }
        do {
            _ = try draft.make(id: id, now: now)
            message = nil
            save()
        } catch {
            message = Phrasing.message(for: error)
        }
    }
}
