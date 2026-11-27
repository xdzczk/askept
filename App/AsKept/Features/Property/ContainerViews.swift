import AsKeptCore
import AsKeptStore
import SwiftUI

struct StructureDraft: Sendable {
    var name = ""
    var kind = ""
    var notes = ""
    var parentID: EntityID?
}

enum ContainerRef: Hashable {
    case space(EntityID)
    case system(EntityID)

    var group: ContainerGroup {
        switch self {
        case .space: .spaces
        case .system: .systems
        }
    }

    var id: EntityID {
        switch self {
        case .space(let id), .system(let id): id
        }
    }

    var subject: SubjectRef {
        switch self {
        case .space(let id): .space(id)
        case .system(let id): .system(id)
        }
    }

    var documentTarget: AttachmentLinkTarget {
        switch self {
        case .space(let id): .space(id)
        case .system(let id): .system(id)
        }
    }
}

enum ContainerGroup {
    case spaces, systems

    var title: LocalizedStringKey { self == .spaces ? "Spaces" : "Systems" }
    var newTitle: LocalizedStringKey { self == .spaces ? "New space" : "New system" }
    var editTitle: LocalizedStringKey { self == .spaces ? "Edit space" : "Edit system" }
    var addTitle: LocalizedStringKey { self == .spaces ? "Add space" : "Add system" }
    var namePrompt: LocalizedStringKey { self == .spaces ? "Kitchen" : "Heating" }
    var kindPrompt: LocalizedStringKey { self == .spaces ? "Room, level, or outdoor area" : "Electrical, water, or other" }
    var icon: String { self == .spaces ? "door.left.hand.open" : "point.3.connected.trianglepath.dotted" }

    @MainActor
    func items(_ property: PropertyScreenModel) -> [ContainerItem] {
        switch self {
        case .spaces: property.spaces.map(ContainerItem.init)
        case .systems: property.systems.map(ContainerItem.init)
        }
    }
}

struct ContainerItem: Identifiable {
    let ref: ContainerRef
    let draft: StructureDraft
    var id: EntityID { ref.id }

    init(_ space: Space) {
        ref = .space(space.id)
        draft = StructureDraft(name: space.name, kind: space.kind ?? "", notes: space.notes ?? "", parentID: space.parentID)
    }

    init(_ system: System) {
        ref = .system(system.id)
        draft = StructureDraft(name: system.name, kind: system.kind ?? "", notes: system.notes ?? "", parentID: system.parentID)
    }
}

struct ContainersView: View {
    let property: PropertyScreenModel
    let group: ContainerGroup
    @State private var adding = false

    var body: some View {
        let items = group.items(property)
        List {
            if items.isEmpty {
                ContentUnavailableView(group == .spaces ? "No spaces yet" : "No systems yet", systemImage: group.icon)
            }
            ForEach(items.filter { $0.draft.parentID == nil }) { item in
                ContainerLink(property: property, item: item)
            }
            if property.canEdit {
                Button(group.addTitle, systemImage: "plus") { adding = true }
                    .accessibilityIdentifier(group == .spaces ? "addSpace" : "addSystem")
            }
        }
        .recordList()
        .navigationTitle(group.title)
        .sheet(isPresented: $adding) { StructureForm(property: property, group: group, draft: StructureDraft()) }
    }
}

private struct ContainerLink: View {
    let property: PropertyScreenModel
    let item: ContainerItem

    var body: some View {
        NavigationLink {
            ContainerDetail(property: property, container: item.ref)
        } label: {
            RecordRow(title: Text(item.draft.name)) {
                if !item.draft.kind.isEmpty { Text(item.draft.kind) }
            }
        }
    }
}

struct ContainerDetail: View {
    let property: PropertyScreenModel
    let container: ContainerRef
    @State private var editing = false
    @State private var addingChild = false
    @State private var addingComponent = false
    @State private var deleting = false
    @State private var working = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        let group = container.group
        let items = group.items(property)
        if let item = items.first(where: { $0.id == container.id }) {
            let preview = deletionPreview
            List {
                if !item.draft.kind.isEmpty || !item.draft.notes.isEmpty || item.draft.parentID != nil {
                    Section {
                        if !item.draft.kind.isEmpty { LabeledContent("Type", value: item.draft.kind) }
                        if let parent = items.first(where: { $0.id == item.draft.parentID }) {
                            NavigationLink {
                                ContainerDetail(property: property, container: parent.ref)
                            } label: { LabeledContent("Part of", value: parent.draft.name) }
                        }
                        if !item.draft.notes.isEmpty { Text(item.draft.notes) }
                    }
                }
                let children = items.filter { $0.draft.parentID == container.id }
                if !children.isEmpty || property.canEdit {
                    Section(group == .spaces ? "Spaces here" : "Related systems") {
                        ForEach(children) { ContainerLink(property: property, item: $0) }
                        if property.canEdit {
                            Button(group.addTitle, systemImage: "plus") { addingChild = true }
                        }
                    }
                }
                Section("Components") {
                    if members.isEmpty {
                        Text("No components have been linked here.").foregroundStyle(.secondary)
                    }
                    ForEach(members) { component in
                        NavigationLink {
                            ComponentDetail(property: property, id: component.id)
                        } label: { ComponentRow(component: component) }
                    }
                    if property.canEdit {
                        Button("Add component", systemImage: "plus") { addingComponent = true }
                    }
                }
                SubjectMaintenance(property: property, subject: container.subject)
                RelatedDocuments(property: property, target: container.documentTarget)
                HistorySection(property: property, subject: container.subject)
                if property.canEdit {
                    Section {
                        if preview.isBlockedByChildren {
                            Text("Move or delete child items before deleting this item.").foregroundStyle(.secondary)
                        } else {
                            Button("Delete \(item.draft.name)…", role: .destructive) { deleting = true }
                        }
                    }
                }
            }
            .recordList()
            .disabled(working)
            .navigationTitle(item.draft.name)
            .modifier(DocumentDrop(property: property, target: container.documentTarget))
            .toolbar {
                if property.canEdit { Button(group.editTitle) { editing = true }.disabled(working) }
            }
            .sheet(isPresented: $editing) {
                StructureForm(property: property, group: group, draft: item.draft, editing: container)
            }
            .sheet(isPresented: $addingChild) {
                StructureForm(property: property, group: group, draft: StructureDraft(parentID: container.id))
            }
            .sheet(isPresented: $addingComponent) {
                ComponentForm(property: property, draft: newComponent, title: "New component") {
                    _ = try await property.addComponent($0)
                }
            }
            .confirmationDialog("Delete \(item.draft.name)?", isPresented: $deleting, titleVisibility: .visible) {
                if preview.eventCount > 0 {
                    Button("Delete with history", role: .destructive) { remove(history: true) }
                } else {
                    Button("Delete", role: .destructive) { remove(history: false) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if preview.eventCount > 0 {
                    Text("This removes the item and \(preview.eventCount) history entries. Linked components and documents stay in the record.")
                } else {
                    Text("Linked components and documents stay in the record. Rules for this item are removed.")
                }
            }
            .alert("Could not delete item", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        } else {
            ContentUnavailableView("Item unavailable", systemImage: group.icon)
        }
    }

    private var members: [Component] {
        switch container {
        case .space(let id): property.components(space: id)
        case .system(let id): property.components(system: id)
        }
    }

    private var newComponent: ComponentDraft {
        switch container {
        case .space(let id): ComponentDraft(spaceIDs: [id])
        case .system(let id): ComponentDraft(systemIDs: [id])
        }
    }

    private var deletionPreview: DeletionPreview {
        switch container {
        case .space(let id): property.spaceDeletion(id)
        case .system(let id): property.systemDeletion(id)
        }
    }

    private func remove(history: Bool) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                switch container {
                case .space(let id): try await property.deleteSpace(id, includingHistory: history)
                case .system(let id): try await property.deleteSystem(id, includingHistory: history)
                }
                dismiss()
            } catch { message = Phrasing.message(for: error) }
        }
    }
}

private struct StructureForm: View {
    let property: PropertyScreenModel
    let group: ContainerGroup
    @State var draft: StructureDraft
    var editing: ContainerRef?
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var message: String?
    @State private var working = false

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $draft.name, prompt: Text(group.namePrompt))
                    .focused($nameFocused)
                    .accessibilityIdentifier("structureName")
                TextField("Type", text: $draft.kind, prompt: Text(group.kindPrompt))
                Picker("Part of", selection: $draft.parentID) {
                    Text("No parent").tag(EntityID?.none)
                    ForEach(parentCandidates) { Text($0.draft.name).tag(Optional($0.id)) }
                }
                TextField("Notes", text: $draft.notes, axis: .vertical)
            }
            .recordForm()
            .disabled(working)
            .navigationTitle(editing == nil ? group.newTitle : group.editTitle)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(working || draft.name.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("saveStructure")
                }
            }
            .alert("Could not save item", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
            #if os(macOS)
            .onAppear { nameFocused = true }
            #endif
        }
        .interactiveDismissDisabled(working)
    }

    private var parentCandidates: [ContainerItem] {
        let items = group.items(property)
        guard let editing else { return items }
        let parents = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0.draft.parentID) })
        return items.filter { item in
            var cursor: EntityID? = item.id
            var visited: Set<EntityID> = []
            while let id = cursor, visited.insert(id).inserted {
                if id == editing.id { return false }
                cursor = parents[id] ?? nil
            }
            return true
        }
    }

    private func save() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                switch editing {
                case .space(let id):
                    guard let current = property.spaces.first(where: { $0.id == id }) else { throw StoreError.notFound }
                    try await property.saveSpace(draft, editing: current)
                case .system(let id):
                    guard let current = property.systems.first(where: { $0.id == id }) else { throw StoreError.notFound }
                    try await property.saveSystem(draft, editing: current)
                case nil:
                    if group == .spaces { try await property.saveSpace(draft) }
                    else { try await property.saveSystem(draft) }
                }
                dismiss()
            } catch { message = Phrasing.message(for: error) }
        }
    }
}
