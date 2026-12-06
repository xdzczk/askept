import AsKeptCore
import Foundation
import GRDB
import Synchronization

public final class RecordStore: Sendable {
    private struct Connection {
        var queue: DatabaseQueue?
        var observers: [UUID: (AnyDatabaseCancellable, AsyncThrowingStream<RecordSnapshot, Error>.Continuation)] = [:]
    }

    private let connection: Mutex<Connection>
    private let clock: any Clock
    public let directory: URL
    public let mode: RecordMode
    private var database: URL { directory.appendingPathComponent("record.sqlite") }

    init(directory: URL, clock: any Clock = StoreDeviceClock()) throws {
        self.directory = directory
        self.clock = clock
        mode = FileManager.default.fileExists(atPath: directory.appendingPathComponent("held").path) ? .held : .editable
        connection = Mutex(Connection(queue: try DatabaseOpener.open(
            path: directory.appendingPathComponent("record.sqlite").path, readOnly: mode == .held
        )))
    }

    // Tests inspect SQLite directly. Production callers hold the connection for each operation.
    var queue: DatabaseQueue { connection.withLock { $0.queue! } }

    var isOpen: Bool { connection.withLock { $0.queue != nil } }

    func withConnection<T>(_ operation: (DatabaseQueue) throws -> T) throws -> T {
        try connection.withLock { state in
            guard let queue = state.queue else { throw StoreError.recordChanged }
            return try operation(queue)
        }
    }

    func retire(expected: RecordSummary? = nil, _ publish: () throws -> Void) throws {
        var observers: [AsyncThrowingStream<RecordSnapshot, Error>.Continuation] = []
        defer { for observer in observers { observer.finish() } }
        try connection.withLock { state in
            guard let queue = state.queue else { throw StoreError.recordChanged }
            if let expected {
                guard expected.mode == mode, let revision = expected.revision,
                      try queue.read({ try self.revision($0) }) == revision else {
                    throw StoreError.recordChanged
                }
            }
            for (cancellable, observer) in state.observers.values {
                cancellable.cancel()
                observers.append(observer)
            }
            state.observers.removeAll()
            try queue.close()
            state.queue = nil
            do {
                try publish()
            } catch {
                // An exchange that fails leaves both paths unchanged. Restore the old handle.
                do { state.queue = try DatabaseOpener.open(path: database.path, readOnly: mode == .held) }
                catch { /* A later open can retry. */ }
                throw error
            }
        }
    }

    public func snapshot() throws -> RecordSnapshot {
        try withConnection { try $0.read(SnapshotReader.read) }
    }

    func checkSchema() throws {
        let version = try withConnection { try $0.read(DatabaseOpener.userVersion) }
        if version > Schema.currentVersion {
            throw StoreError.newerSchema(found: version, supported: Schema.currentVersion)
        }
    }

    func checkIdentity(_ id: EntityID) throws {
        let storedID = try withConnection { queue in
            try queue.read { try String.fetchOne($0, sql: "SELECT id FROM property") }
        }
        guard storedID == id.rawValue else {
            throw StoreError.unavailable(.identityMismatch)
        }
    }

    func summary() throws -> RecordSummary {
        try withConnection { try summary(queue: $0) }
    }

    private func summary(queue: DatabaseQueue) throws -> RecordSummary {
        try queue.read { database in
            let property = try SnapshotReader.readProperty(database)
            return RecordSummary(
                id: property.id, name: property.name, updatedAt: try Schema.logicalModification(database),
                mode: mode, revision: try self.revision(database)
            )
        }
    }

    private func revision(_ connection: Database) throws -> RecordRevision {
        if try Schema.revisionVersion <= DatabaseOpener.userVersion(connection) {
            guard let token = try String.fetchOne(connection, sql: "SELECT token FROM record_revision WHERE singleton = 1"),
                  token.utf8.count == 32 else { throw StoreError.corruptRecord("record revision") }
            return .database(token)
        }
        // A legacy held database is immutable and must not be migrated in place.
        guard isHeld else { throw StoreError.corruptRecord("record revision") }
        let attributes = try FileManager.default.attributesOfItem(atPath: database.path)
        guard let device = attributes[.systemNumber] as? NSNumber,
              let inode = attributes[.systemFileNumber] as? NSNumber else {
            throw StoreError.corruptRecord("record file identity")
        }
        let input = try FileHandle(forReadingFrom: database)
        defer { input.closeFile() }
        var hash = SHA256()
        while let chunk = try input.read(upToCount: 64 * 1024), !chunk.isEmpty { hash.update(chunk) }
        return .legacyHeld(device: device.uint64Value, inode: inode.uint64Value, digest: hash.hexDigest())
    }

    public func importSnapshot(_ snapshot: RecordSnapshot) throws {
        try requireEditable()
        try validateSnapshot(snapshot, fromArchive: false)
        try withConnection { queue in
            try queue.write { database in
                guard try String.fetchOne(database, sql: "SELECT id FROM property") == snapshot.property.id.rawValue else {
                    throw StoreError.snapshotIdentityMismatch
                }
                guard try SnapshotReader.read(database) != SnapshotReader.canonical(snapshot) else { return }
                try SnapshotWriter.replace(database, with: snapshot, modifiedAt: clock.now(), checkpoint: nil)
            }
        }
    }

    func initializeSnapshot(
        _ snapshot: RecordSnapshot, preserving modifiedAt: Instant?, checkpoint: WriteCheckpoint?
    ) throws {
        try requireEditable()
        try validateSnapshot(snapshot, fromArchive: true)
        try withConnection { queue in
            try queue.write { database in
                try SnapshotWriter.initialize(database, with: snapshot, preserving: modifiedAt, checkpoint: checkpoint)
            }
        }
    }

    private func validateSnapshot(_ snapshot: RecordSnapshot, fromArchive: Bool) throws {
        do {
            try snapshot.validate()
        } catch let error as RecordValidationError {
            throw StoreError.validation(error)
        }
        try RuleLinking.check(snapshot, previous: fromArchive ? snapshot : nil)
    }

    public func updateProperty(_ property: Property) throws {
        try mutate { snapshot in
            guard snapshot.property.id == property.id else { throw StoreError.snapshotIdentityMismatch }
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

    public func addComponent(_ component: Component, installation: Event? = nil) throws {
        try mutate { snapshot in
            snapshot.components.append(component)
            try addInstallation(installation, for: component.id, to: &snapshot)
        }
    }
    public func updateComponent(_ component: Component) throws {
        try mutate { snapshot in
            guard let index = snapshot.components.firstIndex(where: { $0.id == component.id }) else {
                throw StoreError.notFound
            }
            snapshot.components[index] = component
        }
    }

    public func retireComponent(
        _ id: EntityID, on date: PartialDate, eventID: EntityID, now: Instant, title: String
    ) throws {
        try mutate { snapshot in
            guard let index = snapshot.components.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
            guard snapshot.components[index].status != .ComponentStatus.retired,
                  snapshot.components[index].replacedByID == nil else { throw StoreError.componentAlreadyRetired }
            snapshot.components[index].status = .ComponentStatus.retired
            snapshot.components[index].updatedAt = now
            for rule in snapshot.maintenanceRules.indices
            where snapshot.maintenanceRules[rule].subject == .component(id) && snapshot.maintenanceRules[rule].isActive {
                snapshot.maintenanceRules[rule].isActive = false
                snapshot.maintenanceRules[rule].updatedAt = now
            }
            snapshot.events.append(
                Event(
                    id: eventID,
                    kind: .EventKind.removed,
                    title: title,
                    occurredOn: date,
                    subject: .component(id),
                    createdAt: now,
                    updatedAt: now
                )
            )
        }
    }

    public func replaceComponent(
        _ id: EntityID, with replacement: Component, now: Instant, installation: Event? = nil,
        carriedRuleIDs: [EntityID: EntityID] = [:]
    ) throws {
        try mutate { snapshot in
            guard let index = snapshot.components.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound }
            guard snapshot.components[index].status != .ComponentStatus.retired,
                  snapshot.components[index].replacedByID == nil else { throw StoreError.componentAlreadyRetired }
            snapshot.components[index].status = .ComponentStatus.retired
            snapshot.components[index].replacedByID = replacement.id
            snapshot.components[index].updatedAt = now
            snapshot.components.append(replacement)
            try addInstallation(installation, for: replacement.id, to: &snapshot)
            var copies: [MaintenanceRule] = []
            for index in snapshot.maintenanceRules.indices {
                var rule = snapshot.maintenanceRules[index]
                guard rule.subject == .component(id), rule.isActive else { continue }
                snapshot.maintenanceRules[index].isActive = false
                snapshot.maintenanceRules[index].updatedAt = now
                guard let newID = carriedRuleIDs[rule.id] else { continue }
                rule.id = newID
                rule.subject = .component(replacement.id)
                rule.createdAt = now
                rule.updatedAt = now
                copies.append(rule)
            }
            guard copies.count == carriedRuleIDs.count else { throw StoreError.notFound }
            snapshot.maintenanceRules.append(contentsOf: copies)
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

    public func addRule(_ rule: MaintenanceRule, initialEvent: Event? = nil) throws {
        try mutate { snapshot in
            snapshot.maintenanceRules.append(rule)
            if let initialEvent {
                guard initialEvent.ruleID == rule.id, initialEvent.subject == rule.subject else {
                    throw StoreError.eventKindCannotResolve
                }
                snapshot.events.append(initialEvent)
            }
        }
    }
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

    public func logEvent(_ event: Event) throws { try mutate(target: .event(event.id)) { $0.events.append(event) } }

    public func updateEvent(_ event: Event) throws {
        try mutate(target: .event(event.id)) { snapshot in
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
        try mutate(target: .event(id)) { snapshot in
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

    public func skipOccurrence(
        ruleID: EntityID, on date: CivilDate, note: String?, id: EntityID, now: Instant,
        expected: SkipPreview? = nil
    ) throws {
        try mutate(target: .event(id)) { snapshot in
            let preview = try RecordMaintenance(snapshot: snapshot).previewSkipping(ruleID, on: date)
            if let expected, expected != preview { throw StoreError.skipChanged }
            guard let rule = snapshot.maintenanceRules.first(where: { $0.id == ruleID }) else {
                throw StoreError.notFound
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

    /// Changes descriptive fields without replacing bytes or relationships.
    public func updateAttachmentDetails(
        _ id: EntityID, title: String?, kind: Vocabulary, date: PartialDate?, notes: String?, now: Instant
    ) throws {
        try mutate { snapshot in
            guard let index = snapshot.attachments.firstIndex(where: { $0.id == id }) else {
                throw StoreError.notFound
            }
            snapshot.attachments[index].title = title
            snapshot.attachments[index].kind = kind
            snapshot.attachments[index].documentDate = date
            snapshot.attachments[index].notes = notes
            snapshot.attachments[index].updatedAt = now
        }
    }

    /// Copies a current attachment to an app-owned preview file while the record is open.
    public func copyAttachment(_ attachment: Attachment, to destination: URL, verifying: Bool = true) throws {
        try withConnection { queue in
            let exists = try queue.read {
                try Bool.fetchOne(
                    $0, sql: "SELECT EXISTS (SELECT 1 FROM attachment WHERE id = ? AND sha256 = ? AND byte_size = ?)",
                    arguments: [attachment.id.rawValue, attachment.sha256, attachment.byteSize]
                ) ?? false
            }
            guard exists else { throw StoreError.notFound }
            let source = BlobStore.location(recordDirectory: directory, sha256: attachment.sha256)
            guard try source.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                throw StoreError.notFound
            }
            try FileManager.default.copyItem(at: source, to: destination)
            if verifying {
                let blob = try BlobStore.digest(destination)
                guard blob.sha256 == attachment.sha256, blob.byteSize == attachment.byteSize else {
                    throw StoreError.corruptRecord("The attachment did not verify.")
                }
            }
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
        try attachFile(attachment) { try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: now) }
    }

    public func attachFile(source: URL, attachment: Attachment, now: Instant) throws -> Attachment {
        try attachFile(attachment) { try BlobStore.ingest(recordDirectory: directory, source: source, now: now) }
    }

    private func attachFile(_ attachment: Attachment, ingest: () throws -> StoredBlob) throws -> Attachment {
        try requireEditable()
        return try withConnection { queue in
            let stored = try ingest()
            var row = attachment
            row.sha256 = stored.sha256
            row.byteSize = stored.byteSize
            let saved = row
            try mutate(queue: queue, target: .attachment(saved.id)) { $0.attachments.append(saved) }
            return row
        }
    }

    public func linkAttachment(_ attachmentID: EntityID, link: AttachmentLink, now: Instant) throws {
        try mutate(target: .link(attachmentID, link)) { snapshot in
            guard let index = snapshot.attachments.firstIndex(where: { $0.id == attachmentID }) else {
                throw StoreError.notFound
            }
            snapshot.attachments[index].links.append(link)
            snapshot.attachments[index].updatedAt = now
        }
    }

    public var isHeld: Bool { mode == .held }

    func requireEditable() throws {
        if isHeld { throw StoreError.held }
    }

    public func heldDocuments() throws -> HeldDocuments? {
        try withConnection { _ in try readHeldDocuments() }
    }

    public func withCopySource<T>(
        _ use: (RecordSnapshot, HeldDocuments?, (String) throws -> URL) throws -> T
    ) throws -> T {
        try withConnection { queue in
            let snapshot = try queue.read(SnapshotReader.read)
            let known = Set(snapshot.attachments.map(\.sha256))
            return try use(snapshot, readHeldDocuments()) { hash in
                guard known.contains(hash) else { throw StoreError.notFound }
                return BlobStore.location(recordDirectory: directory, sha256: hash)
            }
        }
    }

    private func readHeldDocuments() throws -> HeldDocuments? {
        guard isHeld else { return nil }
        let held = directory.appendingPathComponent("held", isDirectory: true)
        func read(_ name: String) throws -> Data {
            let file = held.appendingPathComponent(name)
            let values = try file.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey, .fileSizeKey])
            guard values.isRegularFile == true, values.isSymbolicLink == false,
                  let size = values.fileSize, (0...64 * 1024 * 1024).contains(size) else {
                throw StoreError.corruptRecord("Held copy metadata could not be safely read.")
            }
            let input = try FileHandle(forReadingFrom: file)
            defer { input.closeFile() }
            let bytes = try input.read(upToCount: size + 1) ?? Data()
            guard bytes.count == size else { throw StoreError.corruptRecord("Held copy metadata changed.") }
            return bytes
        }
        return HeldDocuments(record: try read("record.json"), manifest: try read("manifest.json"))
    }

    func finalizeHeldDatabase() throws {
        try withConnection { queue in
            let mode = try queue.inDatabase { try String.fetchOne($0, sql: "PRAGMA journal_mode = DELETE") }
            guard mode == "delete" else { throw StoreError.corruptRecord("Could not finalize the held database.") }
        }
    }

    public func garbageCollect(now: Instant, graceDays: Int = BlobStore.graceDays) throws -> [String] {
        if isHeld { return [] }
        return try withConnection { queue in
            let referenced = Set(try queue.read(SnapshotReader.read).attachments.map(\.sha256))
            return try BlobStore.garbageCollect(recordDirectory: directory, referenced: referenced, now: now, graceDays: graceDays)
        }
    }

    public func verify() throws -> RecordVerification {
        try withConnection { queue in
            let snapshot = try queue.read(SnapshotReader.read)
            let damaged = BlobStore.damagedTitles(recordDirectory: directory, attachments: snapshot.attachments)
            let checks = try queue.inDatabase { database -> (String, Int) in
                let integrity = try String.fetchOne(database, sql: "PRAGMA integrity_check") ?? ""
                let foreign = try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM pragma_foreign_key_check") ?? 0
                return (integrity, foreign)
            }
            return RecordVerification(damagedTitles: damaged, integrityOK: checks.0 == "ok", foreignKeysOK: checks.1 == 0)
        }
    }

    public func maintenance(for snapshot: RecordSnapshot) -> RecordMaintenance? {
        guard mode == .editable, isOpen else { return nil }
        return RecordMaintenance(snapshot: snapshot)
    }

    public func ruleStatus(_ id: EntityID, today: CivilDate) throws -> RuleStatus {
        try requireEditable()
        return try withConnection { queue in
            try RecordMaintenance(snapshot: queue.read(SnapshotReader.read)).status(id, today: today)
        }
    }

    public func nowSummary(today: CivilDate) throws -> NowSummary {
        if isHeld { return .held() }
        return try withConnection { queue in
            try RecordMaintenance(snapshot: queue.read(SnapshotReader.read)).summary(today: today)
        }
    }

    public func notificationSources(at instant: Instant) throws -> [NotificationPlan.Source] {
        try notificationInput(at: instant)?.sources ?? []
    }

    public func notificationInput(at instant: Instant) throws -> (timeZone: String, sources: [NotificationPlan.Source])? {
        if isHeld { return nil }
        return try withConnection { queue in
            let snapshot = try queue.read(SnapshotReader.read)
            let timeZone = snapshot.property.timeZone
            guard let today = instant.civilDate(inTimeZone: timeZone) else { return nil }
            return (timeZone, RecordMaintenance(snapshot: snapshot).notificationSources(today: today))
        }
    }

    public func snapshots() -> AsyncThrowingStream<RecordSnapshot, Error> {
        AsyncThrowingStream { continuation in
            let id = UUID()
            continuation.onTermination = { [weak self] _ in
                // GRDB may call a continuation from its own queue.
                Task { self?.removeObservation(id) }
            }
            connection.withLock { state in
                guard let queue = state.queue else {
                    continuation.finish(throwing: StoreError.recordChanged)
                    return
                }
                let observation = ValueObservation.tracking(SnapshotReader.read)
                let cancellable = observation.start(
                    in: queue,
                    scheduling: .task,
                    onError: { continuation.finish(throwing: $0) },
                    onChange: { continuation.yield($0) }
                )
                state.observers[id] = (cancellable, continuation)
            }
        }
    }

    private func removeObservation(_ id: UUID) {
        connection.withLock { $0.observers.removeValue(forKey: id)?.0.cancel() }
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
        target: WriteTarget? = nil,
        _ body: (inout RecordSnapshot) throws -> Void
    ) throws {
        try requireEditable()
        try withConnection { try mutate(queue: $0, checkpoint: checkpoint, target: target, body) }
    }

    private func mutate(
        queue: DatabaseQueue,
        checkpoint: WriteCheckpoint? = nil,
        target: WriteTarget? = nil,
        _ body: (inout RecordSnapshot) throws -> Void
    ) throws {
        try queue.write { database in
            let previous = try SnapshotReader.read(database)
            var snapshot = previous
            try body(&snapshot)
            do {
                try snapshot.validate()
            } catch let error as RecordValidationError {
                throw StoreError.validation(error)
            }
            try RuleLinking.check(snapshot, previous: previous)
            guard snapshot != previous else { return }
            let modifiedAt = clock.now()
            switch target {
            case .event(let id):
                guard let event = snapshot.events.first(where: { $0.id == id }) else { throw StoreError.notFound }
                try SnapshotWriter.saveEvent(database, event)
                try SearchIndex.addEvent(database, event, replacing: previous.events.contains { $0.id == id })
                try Schema.advanceRevision(database, modifiedAt: modifiedAt)
            case .attachment(let id):
                guard let attachment = snapshot.attachments.first(where: { $0.id == id }) else { throw StoreError.notFound }
                try SnapshotWriter.insertAttachment(database, attachment)
                try SearchIndex.addAttachment(database, attachment)
                try Schema.advanceRevision(database, modifiedAt: modifiedAt)
            case .link(let id, let link):
                guard let attachment = snapshot.attachments.first(where: { $0.id == id }) else { throw StoreError.notFound }
                try SnapshotWriter.insertAttachmentLink(database, link, attachmentID: id)
                try database.execute(sql: "UPDATE attachment SET updated_at = ? WHERE id = ?",
                                     arguments: [attachment.updatedAt.isoText, id.rawValue])
                try Schema.advanceRevision(database, modifiedAt: modifiedAt)
            case nil:
                try checkpoint?.checkpoint("cleared")
                try SnapshotDiff.apply(database, from: previous, to: snapshot)
                try Schema.advanceRevision(database, modifiedAt: modifiedAt)
                try checkpoint?.checkpoint("inserted")
            }
        }
    }
}

private enum WriteTarget {
    case event(EntityID)
    case attachment(EntityID)
    case link(EntityID, AttachmentLink)
}

private enum ContainerKind {
    case space
    case system
}

private enum RuleLinking {
    static func check(_ snapshot: RecordSnapshot, previous: RecordSnapshot?) throws {
        let oldRules = Dictionary(uniqueKeysWithValues: (previous?.maintenanceRules ?? []).map { ($0.id, $0.eventKind) })
        let oldEvents = Dictionary(uniqueKeysWithValues: (previous?.events ?? []).map { ($0.id, $0) })
        for rule in snapshot.maintenanceRules where !Outcome.isWorkKind(rule.eventKind.rawValue) {
            if Outcome.forLinkedEvent(kind: rule.eventKind.rawValue) == .unrecognised,
               oldRules[rule.id] == rule.eventKind { continue }
            throw StoreError.ruleKindMustBeWork
        }
        for event in snapshot.events where event.ruleID != nil {
            let kind = event.kind.rawValue
            if Outcome.isWorkKind(kind) || kind == Vocabulary.EventKind.skipped.rawValue {
                continue
            }
            if Outcome.forLinkedEvent(kind: kind) == .unrecognised,
               let old = oldEvents[event.id], old.kind == event.kind, old.ruleID == event.ruleID { continue }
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

private func addInstallation(_ event: Event?, for component: EntityID, to snapshot: inout RecordSnapshot) throws {
    guard let event else { return }
    guard event.kind == .EventKind.installed, event.subject == .component(component), event.ruleID == nil else {
        throw StoreError.notFound
    }
    snapshot.events.append(event)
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
