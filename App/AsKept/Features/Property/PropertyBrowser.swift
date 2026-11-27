import AsKeptCore
import AsKeptStore
import SwiftUI

struct PropertyBrowser: View {
    let library: LibraryScreenModel
    let property: PropertyScreenModel?
    var showsSwitcher = true
    @State private var editingProperty = false
    @State private var draft = PropertyDraft()
    @State private var addingSpace = false
    @State private var addingSystem = false
    @State private var addingComponent = false
    @State private var name = ""
    @State private var message: String?

    var body: some View {
        Group {
            if library.selectedNeedsNewerApp {
                NewerRecordPage()
            } else if let property, let snapshot = property.snapshot {
                list(property, snapshot: snapshot)
            } else {
                ProgressView("Opening the record")
            }
        }
        .navigationTitle(property?.snapshot?.property.name ?? "Property")
        .alert("Could not save", isPresented: showingMessage) {
            Button("OK", role: .cancel) { message = nil }
        } message: {
            Text(message ?? "")
        }
    }

    private var showingMessage: Binding<Bool> {
        Binding(get: { message != nil }, set: { if !$0 { message = nil } })
    }

    private func list(_ property: PropertyScreenModel, snapshot: RecordSnapshot) -> some View {
        List {
            Section {
                if showsSwitcher && library.records.count > 1 {
                    Picker("Property", selection: Bindable(library).selectedID) {
                        ForEach(library.records) { record in
                            Text(record.name).tag(Optional(record.id))
                        }
                    }
                    .accessibilityIdentifier("propertySwitcher")
                }
                if property.canEdit {
                    Button("Edit property") {
                        draft = draftFrom(snapshot.property)
                        editingProperty = true
                    }
                }
            }
            Section("Spaces") {
                ForEach(property.spaces) { space in
                    NavigationLink(space.name) {
                        ContainerDetail(property: property, container: .space(space.id))
                    }
                }
            }
            Section("Systems") {
                ForEach(property.systems) { system in
                    NavigationLink(system.name) {
                        ContainerDetail(property: property, container: .system(system.id))
                    }
                }
            }
            Section("Components") {
                ForEach(property.components) { component in
                    NavigationLink {
                        ComponentDetail(property: property, id: component.id)
                    } label: {
                        ComponentRow(component: component)
                    }
                }
            }
            RelatedDocuments(property: property)
            Section("Maintenance") {
                NavigationLink("Rules") { RuleList(property: property) }
            }
            Section("Contacts") {
                NavigationLink("Contacts and contractors") { ContactList(property: property) }
            }
        }
        .modifier(DocumentDrop(property: property))
        .toolbar {
            if property.canEdit {
                Menu("Add", systemImage: "plus") {
                    Button("Space") { name = ""; addingSpace = true }
                    Button("System") { name = ""; addingSystem = true }
                    Button("Component") { addingComponent = true }
                }
                .accessibilityIdentifier("addStructure")
            }
        }
        .sheet(isPresented: $editingProperty) {
            PropertyForm(draft: $draft, title: "Property") {
                Task { await saveProperty(property) }
            }
        }
        .sheet(isPresented: $addingSpace) {
            NameSheet(title: "New space", name: $name) {
                Task { await addSpace(property) }
            }
        }
        .sheet(isPresented: $addingSystem) {
            NameSheet(title: "New system", name: $name) {
                Task { await addSystem(property) }
            }
        }
        .sheet(isPresented: $addingComponent) {
            ComponentForm(property: property, draft: ComponentDraft(), title: "New component") { draft in
                Task {
                    do {
                        _ = try await property.addComponent(draft)
                        addingComponent = false
                    } catch {
                        message = Phrasing.message(for: error)
                    }
                }
            }
        }
    }

    private func draftFrom(_ property: Property) -> PropertyDraft {
        PropertyDraft(
            name: property.name,
            kind: property.kind ?? "",
            address: property.address ?? "",
            countryCode: property.countryCode ?? "",
            timeZone: property.timeZone,
            currencyCode: property.currencyCode,
            builtYear: property.builtYear.map(String.init) ?? "",
            notes: property.notes ?? ""
        )
    }

    private func saveProperty(_ property: PropertyScreenModel) async {
        do {
            try await property.updateProperty(draft)
            editingProperty = false
            await library.reload()
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func addSpace(_ property: PropertyScreenModel) async {
        do {
            try await property.addSpace(name: name, kind: nil)
            addingSpace = false
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func addSystem(_ property: PropertyScreenModel) async {
        do {
            try await property.addSystem(name: name)
            addingSystem = false
        } catch {
            message = Phrasing.message(for: error)
        }
    }
}

struct ComponentRow: View {
    let component: Component

    var body: some View {
        VStack(alignment: .leading) {
            Text(component.name)
            Text(component.status.rawValue == "retired" ? "Retired" : component.kind.rawValue)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }
}

struct NameSheet: View {
    var title: String
    @Binding var name: String
    var save: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $name)
                    .accessibilityIdentifier("structureName")
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .accessibilityIdentifier("saveStructure")
                }
            }
        }
    }
}

struct ContainerDetail: View {
    let property: PropertyScreenModel
    var container: ContainerRef
    @State private var name = ""
    @State private var editing = false
    @State private var confirming = false
    @State private var message: String?

    var body: some View {
        List {
            if property.canEdit, let title {
                Section {
                    Button("Rename") {
                        name = title
                        editing = true
                    }
                }
            }
            RelatedDocuments(property: property, target: documentTarget)
            HistorySection(property: property, subject: historySubject)
            Section("Components") {
                ForEach(members) { component in
                    NavigationLink {
                        ComponentDetail(property: property, id: component.id)
                    } label: {
                        ComponentRow(component: component)
                    }
                }
            }
            if property.canEdit, let preview {
                Section {
                    if preview.isBlockedByChildren {
                        Text(Phrasing.message(for: StoreError.childrenBlockDeletion(count: preview.childCount)))
                    } else {
                        Button("Delete", role: .destructive) { confirming = true }
                    }
                }
            }
        }
        .navigationTitle(title ?? "Item")
        .modifier(DocumentDrop(property: property, target: documentTarget))
        .sheet(isPresented: $editing) {
            NameSheet(title: "Rename", name: $name) {
                Task { await rename() }
            }
        }
        .confirmationDialog("Delete \(title ?? "this item")?", isPresented: $confirming, titleVisibility: .visible) {
            if let preview, preview.eventCount > 0 {
                Button("Delete including \(preview.eventCount) history entries", role: .destructive) {
                    Task { await remove(includingHistory: true) }
                }
            } else {
                Button("Delete", role: .destructive) {
                    Task { await remove(includingHistory: false) }
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            if let preview, preview.eventCount > 0 {
                Text("History stays unless you delete it with this item. Rules on it are removed either way.")
            } else {
                Text("This cannot be undone.")
            }
        }
        .alert("Could not delete", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private var documentTarget: AttachmentLinkTarget {
        switch container {
        case .space(let id): .space(id)
        case .system(let id): .system(id)
        }
    }

    private var historySubject: SubjectRef {
        switch container {
        case .space(let id): .space(id)
        case .system(let id): .system(id)
        }
    }

    private var title: String? {
        switch container {
        case .space(let id):
            property.spaces.first { $0.id == id }?.name
        case .system(let id):
            property.systems.first { $0.id == id }?.name
        }
    }

    private var members: [Component] {
        switch container {
        case .space(let id):
            property.components(space: id)
        case .system(let id):
            property.components(system: id)
        }
    }

    private var preview: DeletionPreview? {
        switch container {
        case .space(let id):
            property.spaceDeletion(id)
        case .system(let id):
            property.systemDeletion(id)
        }
    }

    private func rename() async {
        do {
            switch container {
            case .space(let id):
                guard let space = property.spaces.first(where: { $0.id == id }) else { return }
                try await property.updateSpace(space, name: name, kind: space.kind)
            case .system(let id):
                guard let system = property.systems.first(where: { $0.id == id }) else { return }
                try await property.updateSystem(system, name: name)
            }
            editing = false
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func remove(includingHistory: Bool) async {
        do {
            switch container {
            case .space(let id):
                try await property.deleteSpace(id, includingHistory: includingHistory)
            case .system(let id):
                try await property.deleteSystem(id, includingHistory: includingHistory)
            }
        } catch {
            message = Phrasing.message(for: error)
        }
    }
}

enum ContainerRef {
    case space(EntityID)
    case system(EntityID)
}
