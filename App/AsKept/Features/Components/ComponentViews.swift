import AsKeptCore
import AsKeptStore
import SwiftUI

struct ComponentList: View {
    let property: PropertyScreenModel
    var components: [Component]
    @Binding var selection: EntityID?

    var body: some View {
        List(components, selection: $selection) { component in
            ComponentRow(component: component)
                .tag(component.id)
        }
        .navigationTitle("Components")
    }
}

struct ComponentDetail: View {
    let property: PropertyScreenModel
    var id: EntityID
    @State private var editing = false
    @State private var replacing = false
    @State private var confirming = false
    @State private var message: String?

    private var component: Component? {
        property.components.first { $0.id == id }
    }

    var body: some View {
        Group {
            if let component {
                detail(component)
            } else {
                ContentUnavailableView("This component is gone", systemImage: "questionmark")
            }
        }
        .navigationTitle(component?.name ?? "Component")
    }

    private func detail(_ component: Component) -> some View {
        let preview = property.componentDeletion(component.id)
        return List {
            Section("Identity") {
                LabeledContent("Kind", value: component.kind.rawValue)
                LabeledContent("Status", value: component.status.rawValue)
                if let manufacturer = component.manufacturer { LabeledContent("Manufacturer", value: manufacturer) }
                if let model = component.model { LabeledContent("Model", value: model) }
                if let serial = component.serialNumber { LabeledContent("Serial number", value: serial) }
                if let parent = component.parentID, let name = property.components.first(where: { $0.id == parent })?.name {
                    LabeledContent("Part of", value: name)
                }
                if let notes = component.notes { Text(notes) }
            }
            if let propertySnapshot = property.snapshot {
                let rules = propertySnapshot.maintenanceRules.filter { $0.subject == .component(component.id) }
                if !rules.isEmpty {
                    Section("Maintenance") {
                        ForEach(rules) { rule in
                            Text(rule.title)
                            if let status = property.ruleStatus(rule) {
                                if let last = status.lastDone {
                                    Text(MaintenancePhrasing.lastDone(last))
                                } else {
                                    Text("No work recorded.")
                                }
                                if let pending = status.pending, status.phase != .notScheduled, status.phase != .unsupported {
                                    Text(MaintenancePhrasing.nextDue(pending.opens))
                                }
                            }
                        }
                    }
                }
            }
            Section("Spaces") {
                let names = property.spaces.filter { component.spaceIDs.contains($0.id) }.map(\.name)
                Text(names.isEmpty ? "None" : names.joined(separator: ", "))
            }
            Section("Systems") {
                let names = property.systems.filter { component.systemIDs.contains($0.id) }.map(\.name)
                Text(names.isEmpty ? "None" : names.joined(separator: ", "))
            }
            RelatedDocuments(property: property, target: .component(component.id))
            HistorySection(property: property, subject: .component(component.id))
            Section("Specs") {
                if component.specs.isEmpty {
                    Text("None")
                } else {
                    ForEach(component.specs) { spec in
                        LabeledContent(spec.label, value: spec.value)
                    }
                }
            }
            if property.canEdit {
                Section {
                    Button("Edit") { editing = true }
                    if component.status.rawValue != Vocabulary.ComponentStatus.retired.rawValue {
                        Button("Retire") { Task { await retire() } }
                        Button("Replace") { replacing = true }
                    }
                    if preview.isBlockedByChildren {
                        Text(Phrasing.message(for: StoreError.childrenBlockDeletion(count: preview.childCount)))
                    } else {
                        Button("Delete", role: .destructive) { confirming = true }
                    }
                } footer: {
                    if preview.ruleCount > 0 || preview.warrantyCount > 0 {
                        Text("Deleting removes \(preview.ruleCount) rules and \(preview.warrantyCount) warranties. Retire keeps them.")
                    }
                }
            }
        }
        .modifier(DocumentDrop(property: property, target: .component(component.id)))
        .sheet(isPresented: $editing) {
            ComponentForm(property: property, draft: ComponentDraft.from(component), title: "Edit component") { draft in
                Task {
                    do {
                        try await property.updateComponent(component.id, draft: draft)
                        editing = false
                    } catch {
                        message = Phrasing.message(for: error)
                    }
                }
            }
        }
        .sheet(isPresented: $replacing) {
            ComponentForm(property: property, draft: ComponentDraft(name: component.name), title: "Replacement") { draft in
                Task {
                    do {
                        _ = try await property.replace(component.id, with: draft)
                        replacing = false
                    } catch {
                        message = Phrasing.message(for: error)
                    }
                }
            }
        }
        .confirmationDialog("Delete \(component.name)?", isPresented: $confirming, titleVisibility: .visible) {
            if preview.eventCount > 0 {
                Button("Delete including \(preview.eventCount) history entries", role: .destructive) {
                    Task { await remove(includingHistory: true) }
                }
            } else {
                Button("Delete", role: .destructive) {
                    Task { await remove(includingHistory: false) }
                }
            }
            Button("Retire") { Task { await retire() } }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Retire is the ordinary choice. It keeps the component and its history.")
        }
        .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func retire() async {
        do {
            try await property.retire(id)
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func remove(includingHistory: Bool) async {
        do {
            try await property.deleteComponent(id, includingHistory: includingHistory)
        } catch {
            message = Phrasing.message(for: error)
        }
    }
}

struct ComponentForm: View {
    let property: PropertyScreenModel
    @State var draft: ComponentDraft
    var title: String
    var save: (ComponentDraft) -> Void
    @Environment(\.dismiss) private var dismiss

    private var kinds: [String] {
        var values = [
            Vocabulary.ComponentKind.equipment.rawValue,
            Vocabulary.ComponentKind.fixture.rawValue,
            Vocabulary.ComponentKind.finish.rawValue,
            Vocabulary.ComponentKind.structure.rawValue,
            Vocabulary.ComponentKind.other.rawValue,
        ]
        if !values.contains(draft.kind) { values.append(draft.kind) }
        return values
    }

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $draft.name)
                    .accessibilityIdentifier("componentName")
                Picker("Kind", selection: $draft.kind) {
                    ForEach(kinds, id: \.self) { Text($0).tag($0) }
                }
                TextField("Manufacturer", text: $draft.manufacturer)
                TextField("Model", text: $draft.model)
                TextField("Serial number", text: $draft.serialNumber)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                Picker("Part of", selection: $draft.parentID) {
                    Text("None").tag(EntityID?.none)
                    ForEach(property.components) { component in
                        Text(component.name).tag(Optional(component.id))
                    }
                }
                Section("Spaces") {
                    ForEach(property.spaces) { space in
                        Toggle(space.name, isOn: membership(\.spaceIDs, id: space.id))
                    }
                }
                Section("Systems") {
                    ForEach(property.systems) { system in
                        Toggle(system.name, isOn: membership(\.systemIDs, id: system.id))
                    }
                }
                Section("Specs") {
                    ForEach($draft.specs) { $spec in
                        TextField("Label", text: $spec.label)
                        TextField("Value", text: $spec.value)
                    }
                    Button("Add spec") {
                        draft.specs.append(SpecDraft(id: property.newID(), label: "", value: ""))
                    }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { save(draft) }
                        .accessibilityIdentifier("saveComponent")
                }
            }
        }
    }

    private func membership(_ keyPath: WritableKeyPath<ComponentDraft, [EntityID]>, id: EntityID) -> Binding<Bool> {
        Binding(
            get: { draft[keyPath: keyPath].contains(id) },
            set: { included in
                if included {
                    if !draft[keyPath: keyPath].contains(id) { draft[keyPath: keyPath].append(id) }
                } else {
                    draft[keyPath: keyPath].removeAll { $0 == id }
                }
            }
        )
    }
}

struct ContactList: View {
    let property: PropertyScreenModel
    @State private var draft = ContactDraft()
    @State private var editing: EntityID?
    @State private var adding = false
    @State private var message: String?

    var body: some View {
        Group {
            ForEach(property.contacts) { contact in
                if property.canEdit {
                    Button(contact.name) {
                        draft = ContactDraft.from(contact)
                        editing = contact.id
                    }
                } else {
                    Text(contact.name)
                }
            }
            if property.canEdit {
                Button("Add contact") {
                    draft = ContactDraft()
                    adding = true
                }
            }
        }
        .sheet(isPresented: $adding) {
            ContactForm(draft: $draft, title: "New contact") {
                Task { await add() }
            }
        }
        .sheet(isPresented: Binding(get: { editing != nil }, set: { if !$0 { editing = nil } })) {
            ContactForm(draft: $draft, title: "Contact") {
                Task { await update() }
            }
        }
        .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func add() async {
        do {
            try await property.addContact(draft)
            adding = false
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func update() async {
        guard let editing else { return }
        do {
            try await property.updateContact(editing, draft: draft)
            self.editing = nil
        } catch {
            message = Phrasing.message(for: error)
        }
    }
}

struct ContactForm: View {
    @Binding var draft: ContactDraft
    var title: String
    var save: () -> Void
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        NavigationStack {
            Form {
                TextField("Name", text: $draft.name)
                TextField("Organization", text: $draft.organization)
                TextField("Role", text: $draft.role)
                TextField("Phone", text: $draft.phone)
                TextField("Email", text: $draft.email)
                TextField("Notes", text: $draft.notes, axis: .vertical)
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) { Button("Save") { save() } }
            }
        }
    }
}

extension ComponentSpec: Identifiable {}
