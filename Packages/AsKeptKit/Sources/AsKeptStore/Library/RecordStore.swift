import AsKeptCore
import Foundation
import GRDB

public final class RecordLibrary: Sendable {
    public let root: URL

    public init(root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        self.root = root
    }

    public func records() throws -> [RecordSummary] {
        let urls = try FileManager.default.contentsOfDirectory(
            at: root,
            includingPropertiesForKeys: [.isDirectoryKey]
        )
        var summaries: [RecordSummary] = []
        for url in urls {
            let isDirectory = (try? url.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) ?? false
            guard isDirectory else { continue }
            guard let id = EntityID(url.lastPathComponent) else { continue }
            let database = url.appendingPathComponent("record.sqlite")
            guard FileManager.default.fileExists(atPath: database.path) else { continue }
            do {
                let store = try open(id)
                let property = try store.snapshot().property
                summaries.append(RecordSummary(id: property.id, name: property.name, updatedAt: property.updatedAt))
            } catch StoreError.newerSchema {
                summaries.append(readOnlySummary(at: database, id: id))
            }
        }
        summaries.sort { $0.id < $1.id }
        return summaries
    }

    public func create(_ property: Property) throws -> RecordStore {
        let directory = directory(for: property.id)
        if FileManager.default.fileExists(atPath: directory.path) {
            throw StoreError.recordExists
        }
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("blobs", isDirectory: true),
            withIntermediateDirectories: true
        )
        try FileManager.default.createDirectory(
            at: directory.appendingPathComponent("backups", isDirectory: true),
            withIntermediateDirectories: true
        )
        let store: RecordStore
        do {
            store = try RecordStore(directory: directory)
            try store.importSnapshot(RecordSnapshot(property: property))
        } catch {
            try? FileManager.default.removeItem(at: directory)
            throw error
        }
        return store
    }

    public func open(_ id: EntityID) throws -> RecordStore {
        let directory = directory(for: id)
        let database = directory.appendingPathComponent("record.sqlite")
        guard FileManager.default.fileExists(atPath: database.path) else {
            throw StoreError.notFound
        }
        return try RecordStore(directory: directory)
    }

    public func delete(_ id: EntityID) throws {
        let directory = directory(for: id)
        guard FileManager.default.fileExists(atPath: directory.path) else {
            throw StoreError.notFound
        }
        try FileManager.default.removeItem(at: directory)
    }

    private func directory(for id: EntityID) -> URL {
        root.appendingPathComponent(id.rawValue, isDirectory: true)
    }

    /// Reads the display name without migrating or writing. Used when the schema is newer than this version.
    private func readOnlySummary(at database: URL, id: EntityID) -> RecordSummary {
        let fallback = Instant(isoText: "1970-01-01T00:00:00.000Z")!
        var configuration = Configuration()
        configuration.readonly = true
        guard let queue = try? DatabaseQueue(path: database.path, configuration: configuration),
              let row = try? queue.read({ db in
                  try Row.fetchOne(db, sql: "SELECT name, updated_at FROM property")
              }),
              let name: String = row["name"],
              let updated: String = row["updated_at"],
              let instant = Instant(isoText: updated) else {
            return RecordSummary(id: id, name: "Record", updatedAt: fallback, needsNewerApp: true)
        }
        return RecordSummary(id: id, name: name, updatedAt: instant, needsNewerApp: true)
    }
}

public final class RecordStore: Sendable {
    let queue: DatabaseQueue
    public let directory: URL

    init(directory: URL) throws {
        self.directory = directory
        queue = try DatabaseOpener.open(path: directory.appendingPathComponent("record.sqlite").path)
    }

    public func snapshot() throws -> RecordSnapshot {
        try queue.read(SnapshotReader.read)
    }

    public func importSnapshot(_ snapshot: RecordSnapshot) throws {
        try importSnapshot(snapshot, checkpoint: nil)
    }

    func importSnapshot(_ snapshot: RecordSnapshot, checkpoint: WriteCheckpoint?) throws {
        do {
            try snapshot.validate()
        } catch let error as RecordValidationError {
            throw StoreError.validation(error)
        }
        try RuleLinking.check(snapshot)
        try queue.write { database in
            try SnapshotWriter.replace(database, with: snapshot, checkpoint: checkpoint)
        }
    }

    public func updateProperty(_ property: Property) throws {
        try mutate { snapshot in
            guard snapshot.property.id == property.id else { throw StoreError.notFound }
            snapshot.property = property
        }
    }

    public func addSpace(_ space: Space) throws { try mutate { $0.spaces.append(space) } }
    public func updateSpace(_ space: Space) throws {
        try mutate { snapshot in
            guard let index = snapshot.spaces.firstIndex(where: { $0.id == space.id }) else { throw StoreError.notFound }
            snapshot.spaces[index] = space
        }
    }

    public func deleteSpace(_ id: EntityID, includingHistory: Bool) throws {
        try deleteContainer(id, kind: .space, includingHistory: includingHistory)
    }

    public func addSystem(_ system: System) throws { try mutate { $0.systems.append(system) } }
    public func updateSystem(_ system: System) throws {
        try mutate { snapshot in
            guard let index = snapshot.systems.firstIndex(where: { $0.id == system.id }) else { throw StoreError.notFound }
            snapshot.systems[index] = system
        }
    }

    public func deleteSystem(_ id: EntityID, includingHistory: Bool) throws {
        try deleteContainer(id, kind: .system, includingHistory: includingHistory)
    }

    public func addComponent(_ component: Component) throws { try mutate { $0.components.append(component) } }
    public func updateComponent(_ component: Component) throws {
        try mutate { snapshot in
            guard let index = snapshot.components.firstIndex(where: { $0.id == component.id }) else {
                throw StoreError.notFound
            }
            snapshot.components[index] = component
        }
    }

    public func retireComponent(_ id: EntityID, on date: PartialDate, eventID: EntityID, now: Instant) throws {
        try mutate { snapshot in
            guard let index = snapshot.components.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
            let name = snapshot.components[index].name
            snapshot.components[index].status = .ComponentStatus.retired
            snapshot.components[index].updatedAt = now
            snapshot.events.append(
                Event(
                    id: eventID,
                    kind: .EventKind.removed,
                    title: "\(name) retired",
                    occurredOn: date,
                    subject: .component(id),
                    createdAt: now,
                    updatedAt: now
                )
            )
        }
    }

    public func replaceComponent(_ id: EntityID, with replacement: Component, now: Instant) throws {
        try mutate { snapshot in
            guard let index = snapshot.components.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
            snapshot.components[index].status = .ComponentStatus.retired
            snapshot.components[index].replacedByID = replacement.id
            snapshot.components[index].updatedAt = now
            snapshot.components.append(replacement)
        }
    }

    public func deleteComponent(_ id: EntityID, includingHistory: Bool) throws {
        try deleteComponent(id, includingHistory: includingHistory, checkpoint: nil)
    }

    func deleteComponent(_ id: EntityID, includingHistory: Bool, checkpoint: WriteCheckpoint?) throws {
        try mutate(checkpoint: checkpoint) { snapshot in
            guard snapshot.components.contains(where: { $0.id == id }) else { throw StoreError.notFound }
            let children = snapshot.components.filter { $0.parentID == id }
            if !children.isEmpty { throw StoreError.childrenBlockDeletion(count: children.count) }
            let events = snapshot.events.filter { $0.subject == .component(id) }
            if !events.isEmpty && !includingHistory {
                throw StoreError.historyBlocksDeletion(eventCount: events.count)
            }
            if includingHistory {
                removeEvents(events.map(\.id), from: &snapshot)
            }
            let ruleIDs = Set(snapshot.maintenanceRules.filter { $0.subject == .component(id) }.map(\.id))
            for index in snapshot.events.indices where snapshot.events[index].ruleID.map(ruleIDs.contains) == true {
                snapshot.events[index].ruleID = nil
            }
            snapshot.maintenanceRules.removeAll { ruleIDs.contains($0.id) }
            snapshot.warranties.removeAll { $0.componentID == id }
            removeLinks(toComponent: id, from: &snapshot)
            snapshot.components.removeAll { $0.id == id }
        }
    }

    public func addContact(_ contact: Contact) throws { try mutate { $0.contacts.append(contact) } }
    public func updateContact(_ contact: Contact) throws {
        try mutate { snapshot in
            guard let index = snapshot.contacts.firstIndex(where: { $0.id == contact.id }) else {
                throw StoreError.notFound
            }
            snapshot.contacts[index] = contact
        }
    }

    public func deleteContact(_ id: EntityID) throws {
        try mutate { snapshot in
            guard snapshot.contacts.contains(where: { $0.id == id }) else { throw StoreError.notFound }
            if snapshot.events.contains(where: { $0.contactID == id }) {
                throw StoreError.contactBlocksDeletion
            }
            for index in snapshot.maintenanceRules.indices where snapshot.maintenanceRules[index].contactID == id {
                snapshot.maintenanceRules[index].contactID = nil
            }
            for index in snapshot.warranties.indices where snapshot.warranties[index].contactID == id {
                snapshot.warranties[index].contactID = nil
            }
            snapshot.contacts.removeAll { $0.id == id }
        }
    }

    public func addRule(_ rule: MaintenanceRule) throws { try mutate { $0.maintenanceRules.append(rule) } }
    public func updateRule(_ rule: MaintenanceRule) throws {
        try mutate { snapshot in
            guard let index = snapshot.maintenanceRules.firstIndex(where: { $0.id == rule.id }) else {
                throw StoreError.notFound
            }
            snapshot.maintenanceRules[index] = rule
        }
    }

    public func deleteRule(_ id: EntityID) throws {
        try mutate { snapshot in
            guard snapshot.maintenanceRules.contains(where: { $0.id == id }) else { throw StoreError.notFound }
            for index in snapshot.events.indices where snapshot.events[index].ruleID == id {
                snapshot.events[index].ruleID = nil
            }
            snapshot.maintenanceRules.removeAll { $0.id == id }
        }
    }

    public func logEvent(_ event: Event) throws { try mutate { $0.events.append(event) } }

    public func updateEvent(_ event: Event) throws {
        try mutate { snapshot in
            guard let index = snapshot.events.firstIndex(where: { $0.id == event.id }) else { throw StoreError.notFound }
            snapshot.events[index] = event
        }
    }

    public func deleteEvent(_ id: EntityID) throws {
        try mutate { snapshot in
            guard snapshot.events.contains(where: { $0.id == id }) else { throw StoreError.notFound }
            removeEvents([id], from: &snapshot)
        }
    }

    public func logMaintenance(ruleID: EntityID, draft: MaintenanceDraft, id: EntityID, now: Instant) throws {
        try mutate { snapshot in
            guard let rule = snapshot.maintenanceRules.first(where: { $0.id == ruleID }) else {
                throw StoreError.notFound
            }
            snapshot.events.append(
                Event(
                    id: id,
                    kind: rule.eventKind,
                    title: draft.title ?? rule.title,
                    occurredOn: draft.occurredOn,
                    subject: rule.subject,
                    createdAt: now,
                    updatedAt: now,
                    ruleID: rule.id,
                    contactID: draft.contactID ?? rule.contactID,
                    cost: draft.cost,
                    notes: draft.notes
                )
            )
        }
    }

    public func skipOccurrence(ruleID: EntityID, on date: CivilDate, note: String?, id: EntityID, now: Instant) throws {
        try mutate { snapshot in
            guard let rule = snapshot.maintenanceRules.first(where: { $0.id == ruleID }) else {
                throw StoreError.notFound
            }
            let status = RuleEvaluation.status(of: rule, in: snapshot, today: date)
            if status.phase == .notScheduled || status.phase == .unsupported {
                throw StoreError.skipNotAvailable
            }
            snapshot.events.append(
                Event(
                    id: id,
                    kind: .EventKind.skipped,
                    title: rule.title,
                    occurredOn: .day(date),
                    subject: rule.subject,
                    createdAt: now,
                    updatedAt: now,
                    ruleID: rule.id,
                    notes: note
                )
            )
        }
    }

    public func addWarranty(_ warranty: Warranty) throws { try mutate { $0.warranties.append(warranty) } }
    public func updateWarranty(_ warranty: Warranty) throws {
        try mutate { snapshot in
            guard let index = snapshot.warranties.firstIndex(where: { $0.id == warranty.id }) else {
                throw StoreError.notFound
            }
            snapshot.warranties[index] = warranty
        }
    }

    public func deleteWarranty(_ id: EntityID) throws {
        try mutate { snapshot in
            guard snapshot.warranties.contains(where: { $0.id == id }) else { throw StoreError.notFound }
            snapshot.warranties.removeAll { $0.id == id }
        }
    }

    public func addAttachment(_ attachment: Attachment) throws { try mutate { $0.attachments.append(attachment) } }
    public func updateAttachment(_ attachment: Attachment) throws {
        try mutate { snapshot in
            guard let index = snapshot.attachments.firstIndex(where: { $0.id == attachment.id }) else {
                throw StoreError.notFound
            }
            snapshot.attachments[index] = attachment
        }
    }

    public func deleteAttachment(_ id: EntityID) throws {
        try mutate { snapshot in
            guard snapshot.attachments.contains(where: { $0.id == id }) else { throw StoreError.notFound }
            snapshot.attachments.removeAll { $0.id == id }
        }
    }

    public func deleteAttachmentLink(_ id: EntityID) throws {
        try mutate { snapshot in
            var removed = false
            for index in snapshot.attachments.indices {
                let before = snapshot.attachments[index].links.count
                snapshot.attachments[index].links.removeAll { $0.id == id }
                if snapshot.attachments[index].links.count != before { removed = true }
            }
            if !removed { throw StoreError.notFound }
        }
    }

    /// Stores the bytes first, then the row. A failed row leaves an unreferenced file, never a row without bytes.
    public func attachFile(
        bytes: Data,
        attachment: Attachment,
        now: Instant
    ) throws -> Attachment {
        let stored = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: now)
        var row = attachment
        row.sha256 = stored.sha256
        row.byteSize = stored.byteSize
        try addAttachment(row)
        return row
    }

    public func linkAttachment(_ attachmentID: EntityID, link: AttachmentLink, now: Instant) throws {
        try mutate { snapshot in
            guard let index = snapshot.attachments.firstIndex(where: { $0.id == attachmentID }) else {
                throw StoreError.notFound
            }
            snapshot.attachments[index].links.append(link)
            snapshot.attachments[index].updatedAt = now
        }
    }

    public var isHeld: Bool {
        FileManager.default.fileExists(atPath: directory.appendingPathComponent("held/record.json").path)
    }

    public func garbageCollect(now: Instant, graceDays: Int = BlobStore.graceDays) throws -> [String] {
        if isHeld { return [] }
        let referenced = Set(try snapshot().attachments.map(\.sha256))
        return try BlobStore.garbageCollect(recordDirectory: directory, referenced: referenced, now: now, graceDays: graceDays)
    }

    public func verify() throws -> RecordVerification {
        let snapshot = try snapshot()
        let damaged = BlobStore.damagedTitles(recordDirectory: directory, attachments: snapshot.attachments)
        let checks = try queue.inDatabase { database -> (String, Int) in
            let integrity = try String.fetchOne(database, sql: "PRAGMA integrity_check") ?? ""
            let foreign = try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM pragma_foreign_key_check") ?? 0
            return (integrity, foreign)
        }
        return RecordVerification(damagedTitles: damaged, integrityOK: checks.0 == "ok", foreignKeysOK: checks.1 == 0)
    }

    public func ruleStatus(_ id: EntityID, today: CivilDate) throws -> RuleStatus {
        if isHeld { throw StoreError.held }
        let snapshot = try snapshot()
        guard let rule = snapshot.maintenanceRules.first(where: { $0.id == id }) else { throw StoreError.notFound }
        return RuleEvaluation.status(of: rule, in: snapshot, today: today)
    }

    public func nowSummary(today: CivilDate) throws -> NowSummary {
        if isHeld { return .held() }
        let snapshot = try snapshot()
        let rules = snapshot.maintenanceRules.filter(\.isActive).map { rule in
            NowSummary.RuleInput(
                id: rule.id,
                title: rule.title,
                status: RuleEvaluation.status(of: rule, in: snapshot, today: today)
            )
        }
        let warranties = snapshot.warranties.compactMap { warranty -> NowSummary.WarrantyInput? in
            guard let ends = warranty.endsOn else { return nil }
            return NowSummary.WarrantyInput(
                id: warranty.id,
                title: warranty.provider ?? "Warranty",
                endsOn: ends.earliest
            )
        }
        return NowSummary.evaluated(rules: rules, warranties: warranties, today: today)
    }

    public func snapshots() -> AsyncThrowingStream<RecordSnapshot, Error> {
        AsyncThrowingStream { continuation in
            let observation = ValueObservation.tracking { database in
                try SnapshotReader.read(database)
            }
            let scheduler: some ValueObservationScheduler = .task
            let cancellable = observation.start(
                in: queue,
                scheduling: scheduler,
                onError: { continuation.finish(throwing: $0) },
                onChange: { continuation.yield($0) }
            )
            continuation.onTermination = { _ in
                cancellable.cancel()
            }
        }
    }

    private func deleteContainer(_ id: EntityID, kind: ContainerKind, includingHistory: Bool) throws {
        try mutate { snapshot in
            let children: Int
            let exists: Bool
            switch kind {
            case .space:
                exists = snapshot.spaces.contains { $0.id == id }
                children = snapshot.spaces.filter { $0.parentID == id }.count
            case .system:
                exists = snapshot.systems.contains { $0.id == id }
                children = snapshot.systems.filter { $0.parentID == id }.count
            }
            if !exists { throw StoreError.notFound }
            if children > 0 { throw StoreError.childrenBlockDeletion(count: children) }
            let subject: SubjectRef = kind == .space ? .space(id) : .system(id)
            let events = snapshot.events.filter { $0.subject == subject }
            if !events.isEmpty && !includingHistory {
                throw StoreError.historyBlocksDeletion(eventCount: events.count)
            }
            if includingHistory {
                removeEvents(events.map(\.id), from: &snapshot)
            }
            let ruleIDs = Set(snapshot.maintenanceRules.filter { $0.subject == subject }.map(\.id))
            for index in snapshot.events.indices where snapshot.events[index].ruleID.map(ruleIDs.contains) == true {
                snapshot.events[index].ruleID = nil
            }
            snapshot.maintenanceRules.removeAll { ruleIDs.contains($0.id) }
            for index in snapshot.components.indices {
                switch kind {
                case .space:
                    snapshot.components[index].spaceIDs.removeAll { $0 == id }
                case .system:
                    snapshot.components[index].systemIDs.removeAll { $0 == id }
                }
            }
            removeLinks(to: kind, id: id, from: &snapshot)
            switch kind {
            case .space:
                snapshot.spaces.removeAll { $0.id == id }
            case .system:
                snapshot.systems.removeAll { $0.id == id }
            }
        }
    }

    private func mutate(
        checkpoint: WriteCheckpoint? = nil,
        _ body: (inout RecordSnapshot) throws -> Void
    ) throws {
        if isHeld { throw StoreError.held }
        try queue.write { database in
            var snapshot = try SnapshotReader.read(database)
            try body(&snapshot)
            do {
                try snapshot.validate()
            } catch let error as RecordValidationError {
                throw StoreError.validation(error)
            }
            try RuleLinking.check(snapshot)
            try SnapshotWriter.replace(database, with: snapshot, checkpoint: checkpoint)
        }
    }
}

private enum ContainerKind {
    case space
    case system
}

private enum RuleLinking {
    static func check(_ snapshot: RecordSnapshot) throws {
        for rule in snapshot.maintenanceRules where !Outcome.isWorkKind(rule.eventKind.rawValue) {
            throw StoreError.ruleKindMustBeWork
        }
        for event in snapshot.events where event.ruleID != nil {
            let kind = event.kind.rawValue
            if Outcome.isWorkKind(kind) || kind == Vocabulary.EventKind.skipped.rawValue {
                continue
            }
            throw StoreError.eventKindCannotResolve
        }
        var installs: [EntityID: Int] = [:]
        for event in snapshot.events where event.kind.rawValue == Vocabulary.EventKind.installed.rawValue {
            guard case .component(let component) = event.subject else { continue }
            installs[component, default: 0] += 1
            if installs[component, default: 0] > 1 { throw StoreError.duplicateInstall }
        }
    }
}

enum RuleEvaluation {
    static func status(of rule: MaintenanceRule, in snapshot: RecordSnapshot, today: CivilDate) -> RuleStatus {
        let resolutions = snapshot.events.compactMap { event -> Resolution? in
            guard event.ruleID == rule.id, let outcome = Outcome.forLinkedEvent(kind: event.kind.rawValue) else {
                return nil
            }
            return Resolution(date: event.occurredOn, outcome: outcome)
        }
        return ScheduleEngine.status(
            schedule: Schedule(jsonText: rule.schedule),
            leadDays: rule.leadDays,
            resolutions: resolutions,
            today: today
        )
    }
}

private func removeEvents(_ ids: [EntityID], from snapshot: inout RecordSnapshot) {
    let removed = Set(ids)
    snapshot.events.removeAll { removed.contains($0.id) }
    for index in snapshot.attachments.indices {
        snapshot.attachments[index].links.removeAll { link in
            guard case .event(let id) = link.target else { return false }
            return removed.contains(id)
        }
    }
}

private func removeLinks(toComponent id: EntityID, from snapshot: inout RecordSnapshot) {
    for index in snapshot.attachments.indices {
        snapshot.attachments[index].links.removeAll { link in
            guard case .component(let component) = link.target else { return false }
            return component == id
        }
    }
}

private func removeLinks(to kind: ContainerKind, id: EntityID, from snapshot: inout RecordSnapshot) {
    for index in snapshot.attachments.indices {
        snapshot.attachments[index].links.removeAll { link in
            switch (kind, link.target) {
            case (.space, .space(let space)):
                return space == id
            case (.system, .system(let system)):
                return system == id
            default:
                return false
            }
        }
    }
}
