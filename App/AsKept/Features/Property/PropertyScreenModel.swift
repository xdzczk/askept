import AsKeptCore
import AsKeptStore
import Observation

@MainActor
@Observable
final class PropertyScreenModel {
    private let store: RecordStore
    private let identifiers: IdentifierSource
    private let clock: any Clock
    private(set) var snapshot: RecordSnapshot?
    private(set) var errorMessage: String?
    private var observation: Task<Void, Never>?

    init(store: RecordStore, identifiers: IdentifierSource, clock: any Clock) {
        self.store = store
        self.identifiers = identifiers
        self.clock = clock
    }

    func load() async {
        await reload()
        observation?.cancel()
        let store = store
        observation = Task {
            do {
                for try await next in store.snapshots() {
                    snapshot = next
                }
            } catch {
                errorMessage = Phrasing.message(for: error)
            }
        }
    }

    func stop() {
        observation?.cancel()
    }

    var spaces: [Space] {
        (snapshot?.spaces ?? []).sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.name < rhs.name
        }
    }

    var systems: [System] {
        (snapshot?.systems ?? []).sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.name < rhs.name
        }
    }

    var components: [Component] {
        (snapshot?.components ?? []).sorted { $0.name < $1.name }
    }

    var contacts: [Contact] {
        (snapshot?.contacts ?? []).sorted { $0.name < $1.name }
    }

    func components(space: EntityID) -> [Component] {
        components.filter { $0.spaceIDs.contains(space) }
    }

    func components(system: EntityID) -> [Component] {
        components.filter { $0.systemIDs.contains(system) }
    }

    func newID() -> EntityID {
        identifiers.next()
    }

    func updateProperty(_ draft: PropertyDraft) async throws {
        guard let current = snapshot?.property else { throw StoreError.notFound }
        var property = try draft.make(id: current.id, now: clock.now())
        property.createdAt = current.createdAt
        let saved = property
        try await write { try $0.updateProperty(saved) }
    }

    func addSpace(name: String, kind: String?) async throws {
        let now = clock.now()
        let space = Space(
            id: identifiers.next(),
            name: try requiredName(name),
            createdAt: now,
            updatedAt: now,
            kind: PropertyDraft.blank(kind ?? ""),
            sortOrder: spaces.count
        )
        try await write { try $0.addSpace(space) }
    }

    func updateSpace(_ space: Space, name: String, kind: String?) async throws {
        var edited = space
        edited.name = try requiredName(name)
        edited.kind = PropertyDraft.blank(kind ?? "")
        edited.updatedAt = clock.now()
        let saved = edited
        try await write { try $0.updateSpace(saved) }
    }

    func deleteSpace(_ id: EntityID, includingHistory: Bool) async throws {
        try await write { try $0.deleteSpace(id, includingHistory: includingHistory) }
    }

    func addSystem(name: String) async throws {
        let now = clock.now()
        let system = System(
            id: identifiers.next(),
            name: try requiredName(name),
            createdAt: now,
            updatedAt: now,
            sortOrder: systems.count
        )
        try await write { try $0.addSystem(system) }
    }

    func updateSystem(_ system: System, name: String) async throws {
        var edited = system
        edited.name = try requiredName(name)
        edited.updatedAt = clock.now()
        let saved = edited
        try await write { try $0.updateSystem(saved) }
    }

    func deleteSystem(_ id: EntityID, includingHistory: Bool) async throws {
        try await write { try $0.deleteSystem(id, includingHistory: includingHistory) }
    }

    func addComponent(_ draft: ComponentDraft) async throws -> EntityID {
        let id = identifiers.next()
        let component = try component(id: id, draft: draft, createdAt: clock.now(), status: .ComponentStatus.active, replacedBy: nil)
        try await write { try $0.addComponent(component) }
        return id
    }

    func updateComponent(_ id: EntityID, draft: ComponentDraft) async throws {
        guard let existing = snapshot?.components.first(where: { $0.id == id }) else { throw StoreError.notFound }
        let component = try component(
            id: id,
            draft: draft,
            createdAt: existing.createdAt,
            status: existing.status,
            replacedBy: existing.replacedByID
        )
        try await write { try $0.updateComponent(component) }
    }

    func retire(_ id: EntityID) async throws {
        let now = clock.now()
        try await write { try $0.retireComponent(id, now: now) }
    }

    func replace(_ id: EntityID, with draft: ComponentDraft) async throws -> EntityID {
        guard let existing = snapshot?.components.first(where: { $0.id == id }) else { throw StoreError.notFound }
        let now = clock.now()
        let replacementID = identifiers.next()
        let replacement = try component(
            id: replacementID,
            draft: draft,
            createdAt: now,
            status: .ComponentStatus.active,
            replacedBy: nil
        )
        var carried = replacement
        if carried.spaceIDs.isEmpty { carried.spaceIDs = existing.spaceIDs }
        if carried.systemIDs.isEmpty { carried.systemIDs = existing.systemIDs }
        let saved = carried
        try await write { try $0.replaceComponent(id, with: saved, now: now) }
        return replacementID
    }

    func deleteComponent(_ id: EntityID, includingHistory: Bool) async throws {
        try await write { try $0.deleteComponent(id, includingHistory: includingHistory) }
    }

    func addContact(_ draft: ContactDraft) async throws {
        let now = clock.now()
        let contact = try contact(id: identifiers.next(), draft: draft, createdAt: now)
        try await write { try $0.addContact(contact) }
    }

    func updateContact(_ id: EntityID, draft: ContactDraft) async throws {
        guard let existing = snapshot?.contacts.first(where: { $0.id == id }) else { throw StoreError.notFound }
        let contact = try contact(id: id, draft: draft, createdAt: existing.createdAt)
        try await write { try $0.updateContact(contact) }
    }

    func deleteContact(_ id: EntityID) async throws {
        try await write { try $0.deleteContact(id) }
    }

    func spaceDeletion(_ id: EntityID) -> DeletionPreview {
        guard let snapshot else { return DeletionPreview(childCount: 0, eventCount: 0, ruleCount: 0, warrantyCount: 0) }
        return DeletionPreview(
            childCount: snapshot.spaces.filter { $0.parentID == id }.count,
            eventCount: snapshot.events.filter { $0.subject == .space(id) }.count,
            ruleCount: snapshot.maintenanceRules.filter { $0.subject == .space(id) }.count,
            warrantyCount: 0
        )
    }

    func systemDeletion(_ id: EntityID) -> DeletionPreview {
        guard let snapshot else { return DeletionPreview(childCount: 0, eventCount: 0, ruleCount: 0, warrantyCount: 0) }
        return DeletionPreview(
            childCount: snapshot.systems.filter { $0.parentID == id }.count,
            eventCount: snapshot.events.filter { $0.subject == .system(id) }.count,
            ruleCount: snapshot.maintenanceRules.filter { $0.subject == .system(id) }.count,
            warrantyCount: 0
        )
    }

    func componentDeletion(_ id: EntityID) -> DeletionPreview {
        guard let snapshot else { return DeletionPreview(childCount: 0, eventCount: 0, ruleCount: 0, warrantyCount: 0) }
        return DeletionPreview(
            childCount: snapshot.components.filter { $0.parentID == id }.count,
            eventCount: snapshot.events.filter { $0.subject == .component(id) }.count,
            ruleCount: snapshot.maintenanceRules.filter { $0.subject == .component(id) }.count,
            warrantyCount: snapshot.warranties.filter { $0.componentID == id }.count
        )
    }

    func contactEventCount(_ id: EntityID) -> Int {
        snapshot?.events.filter { $0.contactID == id }.count ?? 0
    }

    func today() -> CivilDate? {
        guard let zone = snapshot?.property.timeZone else { return nil }
        return clock.now().civilDate(inTimeZone: zone)
    }

    func summaryForToday() async -> NowSummary? {
        guard let today = today() else { return nil }
        let store = store
        return try? await Task.detached { try store.nowSummary(today: today) }.value
    }

    private func reload() async {
        let store = store
        do {
            snapshot = try await Task.detached { try store.snapshot() }.value
        } catch {
            errorMessage = Phrasing.message(for: error)
        }
    }

    private func write(_ body: @escaping @Sendable (RecordStore) throws -> Void) async throws {
        let store = store
        do {
            let updated = try await Task.detached {
                try body(store)
                return try store.snapshot()
            }.value
            snapshot = updated
            errorMessage = nil
        } catch {
            errorMessage = Phrasing.message(for: error)
            throw error
        }
    }

    private func requiredName(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FormError.emptyName }
        return trimmed
    }

    private func component(
        id: EntityID,
        draft: ComponentDraft,
        createdAt: Instant,
        status: Vocabulary,
        replacedBy: EntityID?
    ) throws -> Component {
        guard let kind = Vocabulary(draft.kind) else { throw FormError.emptyName }
        let now = clock.now()
        let specs = try draft.specs.map { spec in
            let label = try requiredName(spec.label)
            let value = try requiredName(spec.value)
            return ComponentSpec(id: spec.id, label: label, value: value)
        }
        return Component(
            id: id,
            name: try requiredName(draft.name),
            createdAt: createdAt,
            updatedAt: now,
            kind: kind,
            status: status,
            parentID: draft.parentID,
            manufacturer: PropertyDraft.blank(draft.manufacturer),
            model: PropertyDraft.blank(draft.model),
            serialNumber: PropertyDraft.blank(draft.serialNumber),
            replacedByID: replacedBy,
            notes: PropertyDraft.blank(draft.notes),
            spaceIDs: draft.spaceIDs,
            systemIDs: draft.systemIDs,
            specs: specs
        )
    }

    private func contact(id: EntityID, draft: ContactDraft, createdAt: Instant) throws -> Contact {
        let now = clock.now()
        return Contact(
            id: id,
            name: try requiredName(draft.name),
            createdAt: createdAt,
            updatedAt: now,
            organization: PropertyDraft.blank(draft.organization),
            role: PropertyDraft.blank(draft.role),
            phone: PropertyDraft.blank(draft.phone),
            email: PropertyDraft.blank(draft.email),
            notes: PropertyDraft.blank(draft.notes)
        )
    }
}
