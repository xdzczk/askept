import AsKeptCore
import AsKeptStore
import Foundation
import Observation

@MainActor
@Observable
final class PropertyScreenModel {
    private let store: RecordStore
    private let identifiers: IdentifierSource
    private let clock: any Clock
    private let didWrite: @MainActor () async -> Void
    var canEdit: Bool { store.mode == .editable }
    var isHeld: Bool { store.mode == .held }
    private var maintenance: RecordMaintenance?
    private(set) var snapshot: RecordSnapshot? {
        didSet { maintenance = snapshot.flatMap(store.maintenance(for:)) }
    }
    private(set) var errorMessage: String?
    private var observation: Task<Void, Never>?

    init(store: RecordStore, identifiers: IdentifierSource, clock: any Clock,
         didWrite: @escaping @MainActor () async -> Void = {}) {
        self.store = store
        self.identifiers = identifiers
        self.clock = clock
        self.didWrite = didWrite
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
                if !Task.isCancelled {
                    snapshot = nil
                    errorMessage = Phrasing.report(for: StoreError.recordChanged)
                }
            } catch {
                guard !Task.isCancelled else { return }
                snapshot = nil
                errorMessage = Phrasing.report(for: error)
            }
        }
    }

    func stop() {
        observation?.cancel()
    }

    var spaces: [Space] {
        (snapshot?.spaces ?? []).sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return RecordOrder.ascending(lhs.name, rhs.name)
        }
    }

    var systems: [System] {
        (snapshot?.systems ?? []).sorted { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return RecordOrder.ascending(lhs.name, rhs.name)
        }
    }

    var components: [Component] {
        (snapshot?.components ?? []).sorted { RecordOrder.ascending($0.name, $1.name) }
    }

    var contacts: [Contact] {
        (snapshot?.contacts ?? []).sorted { RecordOrder.ascending($0.name, $1.name) }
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
        try await saveSpace(StructureDraft(name: name, kind: kind ?? ""))
    }

    func saveSpace(_ draft: StructureDraft, editing current: Space? = nil) async throws {
        let now = clock.now()
        let row = Space(
            id: current?.id ?? identifiers.next(), name: try requiredName(draft.name),
            createdAt: current?.createdAt ?? now, updatedAt: now, parentID: draft.parentID,
            kind: PropertyDraft.blank(draft.kind), sortOrder: current?.sortOrder ?? spaces.count,
            notes: PropertyDraft.blank(draft.notes)
        )
        try await write {
            if current == nil { try $0.addSpace(row) } else { try $0.updateSpace(row) }
        }
    }

    func deleteSpace(_ id: EntityID, includingHistory: Bool) async throws {
        try await write { try $0.deleteSpace(id, includingHistory: includingHistory) }
    }

    func addSystem(name: String) async throws {
        try await saveSystem(StructureDraft(name: name))
    }

    func saveSystem(_ draft: StructureDraft, editing current: System? = nil) async throws {
        let now = clock.now()
        let row = System(
            id: current?.id ?? identifiers.next(), name: try requiredName(draft.name),
            createdAt: current?.createdAt ?? now, updatedAt: now, parentID: draft.parentID,
            kind: PropertyDraft.blank(draft.kind), sortOrder: current?.sortOrder ?? systems.count,
            notes: PropertyDraft.blank(draft.notes)
        )
        try await write {
            if current == nil { try $0.addSystem(row) } else { try $0.updateSystem(row) }
        }
    }

    func deleteSystem(_ id: EntityID, includingHistory: Bool) async throws {
        try await write { try $0.deleteSystem(id, includingHistory: includingHistory) }
    }

    func addComponent(_ draft: ComponentDraft) async throws -> EntityID {
        let id = identifiers.next()
        let component = try component(id: id, draft: draft, createdAt: clock.now(), status: .ComponentStatus.active, replacedBy: nil)
        let installation = try installationEvent(for: component, draft: draft)
        try await write { try $0.addComponent(component, installation: installation) }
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
        let eventID = identifiers.next()
        guard let today = today() else { throw FormError.timeZone }
        let name = snapshot?.components.first { $0.id == id }?.name ?? ""
        let title = String(localized: "\(name) retired")
        try await write { try $0.retireComponent(id, on: .day(today), eventID: eventID, now: now, title: title) }
    }

    func replace(_ id: EntityID, with draft: ComponentDraft) async throws -> EntityID {
        guard snapshot?.components.contains(where: { $0.id == id }) == true else { throw StoreError.notFound }
        let now = clock.now()
        let replacementID = identifiers.next()
        let replacement = try component(
            id: replacementID,
            draft: draft,
            createdAt: now,
            status: .ComponentStatus.active,
            replacedBy: nil
        )
        let installation = try installationEvent(for: replacement, draft: draft)
        let ruleIDs = draft.carryRules ? transferableRules(for: id).map { ($0.id, identifiers.next()) } : []
        let carried = Dictionary(uniqueKeysWithValues: ruleIDs)
        try await write {
            try $0.replaceComponent(id, with: replacement, now: now, installation: installation, carriedRuleIDs: carried)
        }
        return replacementID
    }

    func transferableRules(for id: EntityID) -> [MaintenanceRule] {
        (snapshot?.maintenanceRules ?? []).filter {
            $0.subject == .component(id) && $0.isActive && RuleDraft($0) != nil && Outcome.isWorkKind($0.eventKind.rawValue)
        }
    }

    private func installationEvent(for component: Component, draft: ComponentDraft) throws -> Event? {
        guard let date = try draft.installation.optionalDate() else { return nil }
        return Event(
            id: identifiers.next(), kind: .EventKind.installed, title: String(localized: "\(component.name) installed"),
            occurredOn: date, subject: .component(component.id),
            createdAt: component.createdAt, updatedAt: component.updatedAt
        )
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

    func saveWarranty(_ draft: WarrantyDraft, for componentID: EntityID, id: EntityID? = nil) async throws {
        let now = clock.now()
        let existing = snapshot?.warranties.first { $0.id == id }
        if id != nil && existing == nil { throw StoreError.notFound }
        let warranty = try draft.make(id: id ?? identifiers.next(), componentID: componentID,
                                      createdAt: existing?.createdAt ?? now, updatedAt: now)
        try await write {
            if id == nil { try $0.addWarranty(warranty) } else { try $0.updateWarranty(warranty) }
        }
    }

    func deleteWarranty(_ id: EntityID) async throws {
        try await write { try $0.deleteWarranty(id) }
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

    func timeline(kinds: Set<String> = [], subject: SubjectRef? = nil, limit: Int? = nil) -> [Timeline.Year] {
        guard let events = snapshot?.events else { return [] }
        let filtered = events.filter { event in
            (kinds.isEmpty || kinds.contains(event.kind.rawValue)) && (subject == nil || event.subject == subject)
        }
        return Timeline.group(filtered, limit: limit)
    }

    @discardableResult
    func logEvent(_ draft: EventDraft) async throws -> EntityID {
        let now = clock.now()
        let event = try makeEvent(id: identifiers.next(), draft: draft, createdAt: now, updatedAt: now)
        try await write { try $0.logEvent(event) }
        return event.id
    }

    func updateEvent(_ id: EntityID, draft: EventDraft) async throws {
        guard let existing = snapshot?.events.first(where: { $0.id == id }) else { throw StoreError.notFound }
        let event = try makeEvent(id: id, draft: draft, createdAt: existing.createdAt, updatedAt: clock.now())
        try await write { try $0.updateEvent(event) }
    }

    func deleteEvent(_ id: EntityID) async throws {
        try await write { try $0.deleteEvent(id) }
    }

    func addRule(_ draft: RuleDraft) async throws {
        let now = clock.now()
        let rule = try makeRule(draft, id: identifiers.next(), createdAt: now, updatedAt: now)
        let lastDone = try draft.lastDone.optionalDate()
        let event = lastDone.map { date in
            Event(id: identifiers.next(), kind: rule.eventKind, title: rule.title, occurredOn: date,
                  subject: rule.subject, createdAt: now, updatedAt: now, ruleID: rule.id, contactID: rule.contactID)
        }
        try await write { try $0.addRule(rule, initialEvent: event) }
    }

    func updateRule(_ id: EntityID, draft: RuleDraft) async throws {
        guard let previous = snapshot?.maintenanceRules.first(where: { $0.id == id }) else { throw StoreError.notFound }
        let rule = try makeRule(draft, id: id, createdAt: previous.createdAt, updatedAt: clock.now())
        try await write { try $0.updateRule(rule) }
    }

    func deleteRule(_ id: EntityID) async throws {
        try await write { try $0.deleteRule(id) }
    }

    private func makeRule(_ draft: RuleDraft, id: EntityID, createdAt: Instant, updatedAt: Instant) throws -> MaintenanceRule {
        guard let kind = Vocabulary(draft.kind), Outcome.isWorkKind(kind.rawValue) else { throw StoreError.ruleKindMustBeWork }
        return MaintenanceRule(
            id: id, subject: draft.subject, title: try requiredName(draft.title), schedule: try draft.schedule().jsonText,
            createdAt: createdAt, updatedAt: updatedAt, eventKind: kind, leadDays: try draft.lead(),
            instructions: PropertyDraft.blank(draft.instructions), contactID: draft.contactID, isActive: draft.isActive
        )
    }

    @discardableResult
    func logMaintenance(ruleID: EntityID, on date: PartialDate, title: String?) async throws -> EntityID {
        try await saveMaintenance(ruleID: ruleID, draft: MaintenanceDraft(occurredOn: date, title: title))
    }

    func logMaintenance(ruleID: EntityID, event draft: EventDraft) async throws -> EntityID {
        try await saveMaintenance(ruleID: ruleID, draft: MaintenanceDraft(
            occurredOn: try EventEntry.partialDate(draft), title: PropertyDraft.blank(draft.title),
            notes: PropertyDraft.blank(draft.notes), contactID: draft.contactID, cost: try EventEntry.cost(draft)
        ))
    }

    private func saveMaintenance(ruleID: EntityID, draft: MaintenanceDraft) async throws -> EntityID {
        let now = clock.now()
        let id = identifiers.next()
        try await write { try $0.logMaintenance(ruleID: ruleID, draft: draft, id: id, now: now) }
        return id
    }

    func skip(ruleID: EntityID, today: CivilDate, expected: SkipPreview? = nil) async throws {
        let now = clock.now()
        let id = identifiers.next()
        try await write { try $0.skipOccurrence(ruleID: ruleID, on: today, note: nil, id: id, now: now, expected: expected) }
    }

    func ruleStatus(_ rule: MaintenanceRule) -> RuleStatus? {
        guard let today = today() else { return nil }
        return maintenance?.status(rule, today: today)
    }

    func skipPreview(ruleID: EntityID, on date: CivilDate) -> SkipPreview? {
        guard let rule = snapshot?.maintenanceRules.first(where: { $0.id == ruleID }) else { return nil }
        return maintenance?.skipPreview(rule, on: date)
    }

    func logPreview(ruleID: EntityID, on date: PartialDate, today: CivilDate) -> CivilDate? {
        guard let rule = snapshot?.maintenanceRules.first(where: { $0.id == ruleID }) else { return nil }
        return maintenance?.logPreview(rule, on: date, today: today)
    }

    func search(_ text: String) async throws -> [SearchHit] {
        let store = store
        return try await Task.detached { try store.search(text) }.value
    }

    func attach(from source: URL, filename: String, title: String? = nil,
                mediaType: String = "application/octet-stream", kind: Vocabulary = .AttachmentKind.other,
                target: AttachmentLinkTarget? = nil) async throws {
        let now = clock.now()
        let row = Attachment(
            id: identifiers.next(),
            sha256: "pending",
            byteSize: 0,
            mediaType: mediaType,
            filename: filename,
            createdAt: now,
            updatedAt: now,
            kind: kind,
            title: title ?? (filename as NSString).deletingPathExtension,
            links: target.map { [AttachmentLink(id: identifiers.next(), target: $0)] } ?? []
        )
        try await write { _ = try $0.attachFile(source: source, attachment: row, now: now) }
    }

    func updateDocument(_ id: EntityID, draft: DocumentDraft) async throws {
        let date = try draft.date.optionalDate()
        guard let kind = Vocabulary(draft.kind) else { throw FormError.emptyName }
        let title = PropertyDraft.blank(draft.title)
        let notes = PropertyDraft.blank(draft.notes)
        let now = clock.now()
        try await write { try $0.updateAttachmentDetails(id, title: title, kind: kind, date: date, notes: notes, now: now) }
    }

    func linkDocument(_ id: EntityID, to target: AttachmentLinkTarget) async throws {
        let link = AttachmentLink(id: identifiers.next(), target: target)
        let now = clock.now()
        try await write { try $0.linkAttachment(id, link: link, now: now) }
    }

    func unlinkDocument(_ link: EntityID) async throws {
        try await write { try $0.deleteAttachmentLink(link) }
    }

    func deleteDocument(_ id: EntityID) async throws {
        try await write { try $0.deleteAttachment(id) }
    }

    func documentFile(_ attachment: Attachment, verifying: Bool = true) async throws -> DocumentFile {
        let store = store
        return try await Task.detached {
            try DocumentFile(attachment: attachment, store: store, verifying: verifying)
        }.value
    }

    func today() -> CivilDate? {
        guard let zone = snapshot?.property.timeZone else { return nil }
        return clock.now().civilDate(inTimeZone: zone)
    }

    func summaryForToday() -> NowSummary? {
        if isHeld { return .held() }
        guard let today = today() else { return nil }
        return maintenance?.summary(today: today)
    }

    private func reload() async {
        let store = store
        do {
            snapshot = try await Task.detached { try store.snapshot() }.value
            errorMessage = nil
        } catch {
            errorMessage = Phrasing.report(for: error, fallback: String(localized: "AsKept could not read this property."))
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
            await didWrite()
        } catch {
            errorMessage = Phrasing.report(for: error)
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
        guard let kind = PropertyDraft.blank(draft.kind).flatMap(Vocabulary.init) else { throw FormError.emptyName }
        let now = clock.now()
        let specs = try draft.specs.enumerated().map { index, spec in
            let label = try requiredName(spec.label)
            let value = try requiredName(spec.value)
            return ComponentSpec(id: spec.id, label: label, value: value, sortOrder: index)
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

    private func makeEvent(id: EntityID, draft: EventDraft, createdAt: Instant, updatedAt: Instant) throws -> Event {
        guard let kind = Vocabulary(draft.kind.trimmingCharacters(in: .whitespacesAndNewlines)) else {
            throw FormError.emptyName
        }
        return Event(
            id: id,
            kind: kind,
            title: try requiredName(draft.title),
            occurredOn: try EventEntry.partialDate(draft),
            subject: draft.subject,
            createdAt: createdAt,
            updatedAt: updatedAt,
            ruleID: draft.ruleID,
            contactID: draft.contactID,
            cost: try EventEntry.cost(draft),
            notes: PropertyDraft.blank(draft.notes)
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
            website: PropertyDraft.blank(draft.website),
            address: PropertyDraft.blank(draft.address),
            notes: PropertyDraft.blank(draft.notes)
        )
    }
}
