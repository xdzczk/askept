import AsKeptCore
import AsKeptStore
import SwiftUI

struct ComponentList: View {
    let property: PropertyScreenModel
    @State private var adding = false

    var body: some View {
        let components = property.components
        let active = components.filter { $0.status != .ComponentStatus.retired }
        let retired = components.filter { $0.status == .ComponentStatus.retired }
        List {
            if components.isEmpty {
                ContentUnavailableView(
                    "No components yet", systemImage: "shippingbox",
                    description: Text("Add fixtures, equipment, and finishes to give them a record of their own.")
                )
            }
            ForEach(active) { component in link(component) }
            if !retired.isEmpty {
                Section("Retired") { ForEach(retired) { component in link(component) } }
            }
            if property.canEdit {
                Button("Add component", systemImage: "plus") { adding = true }
                    .accessibilityIdentifier("addComponent")
            }
        }
        .recordList()
        .navigationTitle("Components")
        .sheet(isPresented: $adding) {
            ComponentForm(property: property, draft: ComponentDraft(), title: "New component") {
                _ = try await property.addComponent($0)
            }
        }
    }

    private func link(_ component: Component) -> some View {
        NavigationLink {
            ComponentDetail(property: property, id: component.id)
        } label: { ComponentRow(component: component) }
        .accessibilityIdentifier("componentRow")
    }
}

struct ComponentRow: View {
    let component: Component

    var body: some View {
        RecordRow(title: Text(component.name)) {
            Text(component.model ?? ComponentDisplay.kind(component.kind.rawValue))
            if component.status == .ComponentStatus.retired {
                Text("Retired").font(.caption).foregroundStyle(BrandColor.tertiaryText)
            }
        }
    }
}

enum ComponentDisplay {
    static let kinds = [
        Vocabulary.ComponentKind.equipment.rawValue, Vocabulary.ComponentKind.fixture.rawValue,
        Vocabulary.ComponentKind.finish.rawValue, Vocabulary.ComponentKind.structure.rawValue,
        Vocabulary.ComponentKind.other.rawValue,
    ]

    static func kind(_ value: String) -> String {
        switch value {
        case "equipment": String(localized: "Equipment")
        case "fixture": String(localized: "Fixture")
        case "finish": String(localized: "Finish")
        case "structure": String(localized: "Structure")
        case "other": String(localized: "Other")
        default: value
        }
    }

    static func status(_ value: Vocabulary) -> String {
        switch value {
        case .ComponentStatus.active: String(localized: "Active")
        case .ComponentStatus.retired: String(localized: "Retired")
        default: value.rawValue
        }
    }
}

struct ComponentDetail: View {
    let property: PropertyScreenModel
    let id: EntityID
    @State private var editing = false
    @State private var logging = false
    @State private var replacing = false
    @State private var retiring = false
    @State private var deleting = false
    @State private var working = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let snapshot = property.snapshot, let component = snapshot.components.first(where: { $0.id == id }) {
            detail(component, snapshot: snapshot)
        } else {
            ContentUnavailableView("Component unavailable", systemImage: "shippingbox")
        }
    }

    private func detail(_ component: Component, snapshot: RecordSnapshot) -> some View {
        let preview = property.componentDeletion(id)
        return List {
            RecordHeading(title: component.name) {
                Text(ComponentDisplay.kind(component.kind.rawValue))
            }
            .recordHeadingRow()
            Section {
                LabeledContent("Status", value: ComponentDisplay.status(component.status))
                    .accessibilityIdentifier("componentIdentity")
                if let manufacturer = component.manufacturer { LabeledContent("Manufacturer", value: manufacturer) }
                if let model = component.model { LabeledContent("Model", value: model) }
                if let serial = component.serialNumber {
                    LabeledContent("Serial number") {
                        Text(serial).font(.body.monospaced()).textSelection(.enabled)
                    }
                }
                if let parent = snapshot.components.first(where: { $0.id == component.parentID }) {
                    componentLink(parent, caption: "Part of")
                }
                if let replacement = snapshot.components.first(where: { $0.id == component.replacedByID }) {
                    componentLink(replacement, caption: "Replaced by")
                }
                ForEach(snapshot.components.filter { $0.replacedByID == id }) { predecessor in
                    componentLink(predecessor, caption: "Replaces")
                }
                if let notes = component.notes { Text(notes) }
            } header: {
                RecordSectionHeading(title: Text("Identity"))
            }
            .recordRowSurface()
            memberships(component)
            if !component.specs.isEmpty {
                Section {
                    ForEach(component.specs, id: \.id) { spec in
                        LabeledContent(spec.label, value: spec.value)
                    }
                } header: {
                    RecordSectionHeading(title: Text("Specifications"))
                }
                .recordRowSurface()
            }
            if !property.isHeld, let latest = latestWork(snapshot) {
                Section("Last recorded work") {
                    NavigationLink {
                        EventDetail(property: property, id: latest.id)
                    } label: { EventRow(event: latest, property: property, showSubject: false) }
                }
            }
            SubjectMaintenance(property: property, subject: .component(id))
            WarrantySection(property: property, componentID: id)
            relatedContacts(snapshot)
            RelatedDocuments(property: property, target: .component(id), excludingKind: .AttachmentKind.warranty)
            HistorySection(property: property, subject: .component(id))
            if property.canEdit && preview.isBlockedByChildren {
                Text("Move or delete the parts of this component before deleting it.").foregroundStyle(.secondary)
            }
        }
        #if os(macOS)
        .labeledContentStyle(SpecificationFieldStyle())
        #endif
        .recordList(maxWidth: 690)
        .disabled(working)
        #if os(iOS)
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        #endif
        .navigationTitle(component.name)
        .modifier(DocumentDrop(property: property, target: .component(id)))
        .toolbar {
            if property.canEdit {
                ToolbarItem(placement: .primaryAction) {
                    Menu("Component actions", systemImage: "ellipsis.circle") {
                        Button("Log an event") { logging = true }
                        Button("Edit component") { editing = true }
                        if component.status != .ComponentStatus.retired {
                            Button("Retire component…") { retiring = true }
                            Button("Replace component…") { replacing = true }
                        }
                        if !preview.isBlockedByChildren {
                            Divider()
                            Button("Delete component…", role: .destructive) { deleting = true }
                        }
                    }
                    .accessibilityIdentifier("componentActions")
                    .disabled(working)
                }
            }
        }
        .sheet(isPresented: $logging) {
            EventForm(property: property, draft: property.newEventDraft(subject: .component(id)), title: "Log an event",
                      attachingAfterSave: true, save: { try await property.logEvent($0) })
        }
        .sheet(isPresented: $editing) {
            ComponentForm(property: property, draft: .from(component), title: "Edit component", editing: id) {
                try await property.updateComponent(id, draft: $0)
            }
        }
        .sheet(isPresented: $replacing) {
            ComponentForm(property: property, draft: replacementDraft(component), title: "Replacement component", replacing: id) {
                _ = try await property.replace(id, with: $0)
            }
        }
        .confirmationDialog("Retire \(component.name)?", isPresented: $retiring, titleVisibility: .visible) {
            Button("Retire component") { perform { try await property.retire(id) } }
            Button("Cancel", role: .cancel) {}
        } message: { Text("Its history, warranties, and documents stay in the record.") }
        .alert("Delete \(component.name)?", isPresented: $deleting) {
            Button(preview.eventCount == 0 ? "Delete component" : "Delete with history", role: .destructive) {
                perform {
                    try await property.deleteComponent(id, includingHistory: preview.eventCount > 0)
                    dismiss()
                }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the component, \(preview.eventCount) history entries, \(preview.ruleCount) rules, and \(preview.warrantyCount) warranties. Documents stay in the record.")
        }
        .alert("Could not update component", isPresented: $message.isPresent) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
    }

    private func componentLink(_ component: Component, caption: LocalizedStringKey) -> some View {
        NavigationLink {
            ComponentDetail(property: property, id: component.id)
        } label: { LabeledContent(caption, value: component.name) }
    }

    @ViewBuilder
    private func memberships(_ component: Component) -> some View {
        let spaces = property.spaces.filter { component.spaceIDs.contains($0.id) }
        let systems = property.systems.filter { component.systemIDs.contains($0.id) }
        if !spaces.isEmpty {
            Section("Spaces") {
                ForEach(spaces) { space in
                    NavigationLink(space.name) { ContainerDetail(property: property, container: .space(space.id)) }
                }
            }
        }
        if !systems.isEmpty {
            Section("Systems") {
                ForEach(systems) { system in
                    NavigationLink(system.name) { ContainerDetail(property: property, container: .system(system.id)) }
                }
            }
        }
    }

    @ViewBuilder
    private func relatedContacts(_ snapshot: RecordSnapshot) -> some View {
        let subject = SubjectRef.component(id)
        let contacts = Set(snapshot.events.lazy.filter { $0.subject == subject }.compactMap(\.contactID))
            .union(snapshot.maintenanceRules.lazy.filter { $0.subject == subject }.compactMap(\.contactID))
            .union(snapshot.warranties.lazy.filter { $0.componentID == id }.compactMap(\.contactID))
        if !contacts.isEmpty {
            Section("People and contractors") {
                ForEach(property.contacts.filter { contacts.contains($0.id) }) { contact in
                    NavigationLink(contact.name) { ContactDetail(property: property, id: contact.id) }
                }
            }
        }
    }

    private func latestWork(_ snapshot: RecordSnapshot) -> Event? {
        let work = snapshot.events.filter { $0.subject == .component(id) && Outcome.isWorkKind($0.kind.rawValue) }
        return Timeline.group(work, limit: 1).first?.months.first?.entries.first?.event
    }

    private func replacementDraft(_ component: Component) -> ComponentDraft {
        ComponentDraft(name: component.name, kind: component.kind.rawValue, parentID: component.parentID,
                       spaceIDs: component.spaceIDs, systemIDs: component.systemIDs)
    }

    private func perform(_ action: @escaping @MainActor () async throws -> Void) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do { try await action() }
            catch { message = Phrasing.message(for: error) }
        }
    }
}

struct ComponentForm: View {
    let property: PropertyScreenModel
    @State var draft: ComponentDraft
    var title: LocalizedStringKey
    var editing: EntityID?
    var replacing: EntityID?
    var save: (ComponentDraft) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var working = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Identity") {
                    TextField("Name", text: $draft.name)
                        .focused($nameFocused)
                        .accessibilityIdentifier("componentName")
                    OpenVocabularyPicker("Kind", value: $draft.kind, choices: ComponentDisplay.kinds,
                                         label: ComponentDisplay.kind)
                    TextField("Manufacturer", text: $draft.manufacturer)
                    TextField("Model", text: $draft.model)
                    TextField("Serial number", text: $draft.serialNumber)
                    TextField("Notes", text: $draft.notes, axis: .vertical)
                    let parents = property.components.filter { $0.id != editing }
                    if !parents.isEmpty {
                        Picker("Part of component", selection: $draft.parentID) {
                            Text("No parent").tag(EntityID?.none)
                            ForEach(parents) { Text($0.name).tag(Optional($0.id)) }
                        }
                    }
                }
                if editing == nil {
                    DisclosureGroup("Installation date (optional)") {
                        PartialDateFields(draft: $draft.installation)
                    }
                }
                if let replacing, !property.transferableRules(for: replacing).isEmpty {
                    Section {
                        Toggle("Carry maintenance rules forward", isOn: $draft.carryRules)
                    } footer: {
                        Text("The old rules are paused. Recorded work stays with the original component.")
                    }
                }
                if !property.spaces.isEmpty {
                    Section("Spaces") {
                        ForEach(property.spaces) { space in
                            Toggle(space.name, isOn: membership(\.spaceIDs, id: space.id))
                        }
                    }
                }
                if !property.systems.isEmpty {
                    Section("Systems") {
                        ForEach(property.systems) { system in
                            Toggle(system.name, isOn: membership(\.systemIDs, id: system.id))
                        }
                    }
                }
                Section("Specifications") {
                    ForEach($draft.specs) { $spec in
                        VStack(alignment: .leading) {
                            TextField("Label", text: $spec.label)
                            TextField("Value", text: $spec.value)
                            Button("Remove specification", role: .destructive) {
                                let id = spec.id
                                draft.specs.removeAll { $0.id == id }
                            }
                        }
                    }
                    Button("Add specification", systemImage: "plus") {
                        draft.specs.append(SpecDraft(id: property.newID(), label: "", value: ""))
                    }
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
                        .accessibilityIdentifier("saveComponent")
                }
            }
            .alert("Could not save component", isPresented: $message.isPresent) {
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

    private func membership(_ keyPath: WritableKeyPath<ComponentDraft, [EntityID]>, id: EntityID) -> Binding<Bool> {
        Binding(
            get: { draft[keyPath: keyPath].contains(id) },
            set: { included in
                draft[keyPath: keyPath].removeAll { $0 == id }
                if included { draft[keyPath: keyPath].append(id) }
            }
        )
    }
}

#if os(macOS)
private struct SpecificationFieldStyle: LabeledContentStyle {
    func makeBody(configuration: Configuration) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline, spacing: RecordSpacing.label) {
                configuration.label.frame(width: 148, alignment: .leading)
                configuration.content
            }
            VStack(alignment: .leading, spacing: RecordSpacing.tight) {
                configuration.label
                configuration.content
            }
        }
    }
}
#endif
