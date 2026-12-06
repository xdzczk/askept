import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation
import GRDB
import Testing

@Test func libraryCreatesListsOpensAndDeletesARecord() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("library")
    let property = sampleProperty(&ids, name: "Brīvības nams")
    let store = try library.create(property)
    #expect(FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("blobs").path))
    #expect(FileManager.default.fileExists(atPath: store.directory.appendingPathComponent("backups").path))
    let listed = try library.records()
    #expect(listed.map(\.name) == ["Brīvības nams"])
    let opened = try library.open(property.id)
    #expect(try opened.snapshot().property == property)
    try library.delete(property.id)
    #expect(try library.records().isEmpty)
    #expect(throws: StoreError.notFound) {
        try library.open(property.id)
    }
}

@Test func creatingTheSameRecordTwiceIsRefused() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("library-exists")
    let property = sampleProperty(&ids)
    _ = try library.create(property)
    #expect(throws: StoreError.recordExists) {
        try library.create(property)
    }
}

@Test func aFailedCreateRemovesTheDirectory() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("library-rollback")
    var property = sampleProperty(&ids)
    property.currencyCode = "eur"
    #expect(throws: StoreError.validation(RecordValidationError(code: .invalidCurrency("eur")))) {
        try library.create(property)
    }
    #expect(FileManager.default.fileExists(atPath: library.root.appendingPathComponent(property.id.rawValue).path) == false)
}

@Test func anInjectedFailureRollsTheWriteBack() throws {
    let opened = try openDemo(named: "atomic")
    let before = try opened.store.snapshot()
    let filters = try #require(before.components.first { $0.name == "HRV filters" })
    #expect(throws: Halt()) {
        try opened.store.deleteComponent(filters.id, includingHistory: true, checkpoint: HaltAt(name: "cleared"))
    }
    #expect(try opened.store.snapshot() == before)
    #expect(throws: Halt()) {
        try opened.store.deleteComponent(filters.id, includingHistory: true, checkpoint: HaltAt(name: "inserted"))
    }
    #expect(try opened.store.snapshot() == before)
}

@Test func foreignKeysRejectARawDeleteThatTheSchemaRestricts() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("foreign-keys")
    let property = sampleProperty(&ids)
    let store = try library.create(property)
    let parent = sampleSpace(&ids, name: "House")
    let child = sampleSpace(&ids, name: "Kitchen", parent: parent.id)
    try store.addSpace(parent)
    try store.addSpace(child)
    let component = sampleComponent(&ids, name: "Hob", spaces: [child.id])
    try store.addComponent(component)
    let event = sampleEvent(&ids, title: "Installed", subject: .component(component.id), kind: .EventKind.installed)
    try store.logEvent(event)

    try #require(throws: DatabaseError.self) {
        try store.queue.write { database in
            try database.execute(sql: "DELETE FROM space WHERE id = ?", arguments: [parent.id.rawValue])
        }
    }
    try #require(throws: DatabaseError.self) {
        try store.queue.write { database in
            try database.execute(sql: "DELETE FROM component WHERE id = ?", arguments: [component.id.rawValue])
        }
    }
    let remaining = try store.snapshot()
    #expect(remaining.spaces.count == 2)
    #expect(remaining.components.count == 1)
    #expect(remaining.events.count == 1)
}

@Test func deletionFollowsTheMatrix() throws {
    var ids = SequentialIDGenerator(start: 20)
    let library = try TestLibrary.make("deletion")
    let property = sampleProperty(&ids)
    let store = try library.create(property)
    let parentSpace = sampleSpace(&ids, name: "House")
    let childSpace = sampleSpace(&ids, name: "Kitchen", parent: parentSpace.id)
    let looseSpace = sampleSpace(&ids, name: "Garden")
    try store.addSpace(parentSpace)
    try store.addSpace(childSpace)
    try store.addSpace(looseSpace)
    let parentSystem = sampleSystem(&ids, name: "Water")
    let childSystem = sampleSystem(&ids, name: "Hot water", parent: parentSystem.id)
    try store.addSystem(parentSystem)
    try store.addSystem(childSystem)
    let parentComponent = sampleComponent(&ids, name: "HRV", spaces: [childSpace.id], systems: [parentSystem.id])
    try store.addComponent(parentComponent)
    var childComponent = sampleComponent(&ids, name: "Filter", parent: parentComponent.id, spaces: [childSpace.id])
    childComponent.specs = [ComponentSpec(id: ids.next(), label: "Grade", value: "F7")]
    try store.addComponent(childComponent)
    let contact = sampleContact(&ids)
    try store.addContact(contact)
    let rule = sampleRule(&ids, title: "Replace the filter", subject: .component(childComponent.id))
    var ruled = rule
    ruled.contactID = contact.id
    try store.addRule(ruled)
    let history = sampleEvent(
        &ids, title: "Filter replaced", subject: .component(childComponent.id), rule: ruled.id, contact: contact.id
    )
    try store.logEvent(history)
    let spaceEvent = sampleEvent(&ids, title: "Kitchen noted", subject: .space(looseSpace.id))
    try store.logEvent(spaceEvent)
    let now = fixedNow()
    let warranty = Warranty(
        id: ids.next(), componentID: childComponent.id, createdAt: now, updatedAt: now, contactID: contact.id
    )
    try store.addWarranty(warranty)
    let hash = "8710d1adbf682a9da2461d70b8b7bf6d9b6455d09b755cdf63bb2ee7690e0135"
    let eventLink = AttachmentLink(id: ids.next(), target: .event(history.id))
    let componentLink = AttachmentLink(id: ids.next(), target: .component(childComponent.id))
    let attachment = Attachment(
        id: ids.next(), sha256: hash, byteSize: 4, mediaType: "application/pdf", filename: "note.pdf",
        createdAt: now, updatedAt: now, links: [eventLink, componentLink]
    )
    try store.addAttachment(attachment)

    #expect(throws: StoreError.childrenBlockDeletion(count: 1)) {
        try store.deleteSpace(parentSpace.id, includingHistory: false)
    }
    #expect(throws: StoreError.childrenBlockDeletion(count: 1)) {
        try store.deleteSystem(parentSystem.id, includingHistory: false)
    }
    #expect(throws: StoreError.childrenBlockDeletion(count: 1)) {
        try store.deleteComponent(parentComponent.id, includingHistory: false)
    }
    #expect(throws: StoreError.historyBlocksDeletion(eventCount: 1)) {
        try store.deleteComponent(childComponent.id, includingHistory: false)
    }
    #expect(throws: StoreError.historyBlocksDeletion(eventCount: 1)) {
        try store.deleteSpace(looseSpace.id, includingHistory: false)
    }
    #expect(throws: StoreError.contactBlocksDeletion) {
        try store.deleteContact(contact.id)
    }

    try store.deleteRule(ruled.id)
    let afterRule = try store.snapshot()
    #expect(afterRule.maintenanceRules.isEmpty)
    #expect(afterRule.events.contains { $0.id == history.id && $0.ruleID == nil })

    try store.deleteEvent(history.id)
    let afterEvent = try store.snapshot()
    #expect(afterEvent.events.map(\.id) == [spaceEvent.id])
    let kept = try #require(afterEvent.attachments.first)
    #expect(kept.links.map(\.id) == [componentLink.id])

    try store.deleteAttachmentLink(componentLink.id)
    let unlinked = try store.snapshot()
    #expect(unlinked.attachments.count == 1)
    #expect(unlinked.attachments[0].links.isEmpty)

    try store.deleteContact(contact.id)
    let afterContact = try store.snapshot()
    #expect(afterContact.contacts.isEmpty)
    #expect(afterContact.warranties[0].contactID == nil)

    try store.deleteComponent(childComponent.id, includingHistory: true)
    let afterComponent = try store.snapshot()
    #expect(afterComponent.components.map(\.name) == ["HRV"])
    #expect(afterComponent.warranties.isEmpty)
    #expect(afterComponent.events.map(\.id) == [spaceEvent.id])

    try store.deleteSpace(looseSpace.id, includingHistory: true)
    let afterSpace = try store.snapshot()
    #expect(afterSpace.events.isEmpty)
    #expect(afterSpace.spaces.map(\.name).sorted() == ["House", "Kitchen"])

    try store.deleteAttachment(attachment.id)
    #expect(try store.snapshot().attachments.isEmpty)
}

@Test func aRuleAndALinkedEventMustUseAResolvingKind() throws {
    var ids = SequentialIDGenerator(start: 40)
    let library = try TestLibrary.make("rule-kind")
    let store = try library.create(sampleProperty(&ids))
    let component = sampleComponent(&ids, name: "Oven")
    try store.addComponent(component)
    let installed = sampleRule(
        &ids, title: "Installed", subject: .component(component.id), kind: .EventKind.installed
    )
    #expect(throws: StoreError.ruleKindMustBeWork) {
        try store.addRule(installed)
    }
    let rule = sampleRule(&ids, title: "Inspect", subject: .component(component.id), kind: .EventKind.inspected)
    try store.addRule(rule)
    let linkedInstall = sampleEvent(
        &ids, title: "Installed", subject: .component(component.id), kind: .EventKind.installed, rule: rule.id
    )
    #expect(throws: StoreError.eventKindCannotResolve) {
        try store.logEvent(linkedInstall)
    }
    let skipped = sampleEvent(
        &ids, title: "Skipped", subject: .component(component.id), kind: .EventKind.skipped, rule: rule.id
    )
    try store.logEvent(skipped)
    let unknown = sampleEvent(
        &ids,
        title: "Mystery",
        subject: .component(component.id),
        kind: Vocabulary("painted")!,
        rule: rule.id
    )
    #expect(throws: StoreError.eventKindCannotResolve) {
        try store.logEvent(unknown)
    }

    let unsupported = sampleRule(
        &ids,
        title: "Unknown",
        subject: .component(component.id),
        schedule: "{\"type\":\"lunar\"}"
    )
    try store.addRule(unsupported)
    #expect(throws: StoreError.skipNotAvailable) {
        try store.skipOccurrence(
            ruleID: unsupported.id,
            on: CivilDate(isoText: "2026-02-01")!,
            note: nil,
            id: ids.next(),
            now: fixedNow()
        )
    }
}

@Test func writesOtherThanEventDeletionKeepHistory() throws {
    let names = [
        "update-property", "add-space", "update-space", "delete-space",
        "add-system", "update-system", "delete-system",
        "add-component", "update-component", "retire", "replace",
        "delete-component-blocked", "delete-parent-blocked",
        "add-contact", "update-contact", "delete-contact", "delete-contact-blocked",
        "add-rule", "update-rule", "delete-rule",
        "log-event", "update-event", "log-maintenance", "skip",
        "add-warranty", "update-warranty", "delete-warranty",
        "add-attachment", "update-attachment", "delete-link", "delete-attachment",
        "import-again",
    ]
    for name in names {
        let opened = try openDemo(named: "history-\(name)")
        let before = try opened.store.snapshot().events.count
        try exercise(name, on: opened.store)
        let after = try opened.store.snapshot().events.count
        #expect(after >= before, "\(name) reduced the event count from \(before) to \(after)")
    }
}

@Test func anEditWritesTheChangedRowsAndLeavesTheOthers() throws {
    let opened = try openDemo(named: "row-diff")
    let store = opened.store
    let before = try store.snapshot()
    let keptEvent = try #require(before.events.first)
    func stamp(_ id: EntityID) throws -> String? {
        try store.queue.read { database in
            try String.fetchOne(database, sql: "SELECT updated_at FROM event WHERE id = ?", arguments: [id.rawValue])
        }
    }
    let keptStamp = try stamp(keptEvent.id)
    var component = try #require(before.components.first { $0.name == "Windows" })
    component.notes = "Seals checked"
    try store.updateComponent(component)
    #expect(try stamp(keptEvent.id) == keptStamp)
    let noted = try store.snapshot()
    #expect(noted.components.first { $0.id == component.id }?.notes == "Seals checked")
    #expect(noted.events == before.events)
    #expect(try store.search("Seals").contains { $0.id == component.id })

    let rooms = noted.spaces
    var child = try #require(rooms.first)
    let parent = try #require(rooms.dropFirst().first)
    child.parentID = parent.id
    try store.updateSpace(child)
    #expect(try store.snapshot().spaces.first { $0.id == child.id }?.parentID == parent.id)

    let survivor = try #require(before.events.dropFirst().first)
    let survivorStamp = try stamp(survivor.id)
    try store.deleteEvent(keptEvent.id)
    #expect(try store.snapshot().events.contains { $0.id == keptEvent.id } == false)
    #expect(try store.search(keptEvent.title).contains { $0.id == keptEvent.id } == false)
    #expect(try stamp(survivor.id) == survivorStamp)
}

@Test func theStorePublishesASnapshotAfterAWrite() async throws {
    var ids = SequentialIDGenerator(start: 80)
    let library = try TestLibrary.make("observation")
    let store = try library.create(sampleProperty(&ids))
    let stream = store.snapshots()
    var iterator = stream.makeAsyncIterator()
    let first = try await iterator.next()
    #expect(try #require(first).spaces.isEmpty)
    let space = sampleSpace(&ids, name: "Hall")
    try store.addSpace(space)
    let second = try await iterator.next()
    #expect(try #require(second).spaces.map(\.name) == ["Hall"])
}

private func exercise(_ name: String, on store: RecordStore) throws {
    var ids = SequentialIDGenerator(start: 50_000)
    let now = fixedNow()
    let snapshot = try store.snapshot()
    switch name {
    case "update-property":
        var property = snapshot.property
        property.notes = "Noted"
        property.updatedAt = now
        try store.updateProperty(property)
    case "add-space":
        try store.addSpace(sampleSpace(&ids, name: "Attic"))
    case "update-space":
        var space = try #require(snapshot.spaces.first { $0.name == "Hall" })
        space.notes = "Entrance"
        try store.updateSpace(space)
    case "delete-space":
        let bathroom = try #require(snapshot.spaces.first { $0.name == "Upper bathroom" })
        try store.deleteSpace(bathroom.id, includingHistory: false)
    case "add-system":
        try store.addSystem(sampleSystem(&ids, name: "Lighting"))
    case "update-system":
        var system = try #require(snapshot.systems.first { $0.name == "Safety" })
        system.notes = "Detectors"
        try store.updateSystem(system)
    case "delete-system":
        let garden = try #require(snapshot.systems.first { $0.name == "Garden" })
        try store.deleteSystem(garden.id, includingHistory: false)
    case "add-component":
        let hall = try #require(snapshot.spaces.first { $0.name == "Hall" })
        try store.addComponent(sampleComponent(&ids, name: "Bell", spaces: [hall.id]))
    case "update-component":
        var component = try #require(snapshot.components.first { $0.name == "Windows" })
        component.notes = "Triple glazed"
        try store.updateComponent(component)
    case "retire":
        let windows = try #require(snapshot.components.first { $0.name == "Windows" })
        try store.retireComponent(
            windows.id,
            on: .day(CivilDate(year: 2026, month: 11, day: 1)!),
            eventID: ids.next(),
            now: now,
            title: "\(windows.name) retired"
        )
    case "replace":
        let windows = try #require(snapshot.components.first { $0.name == "Windows" })
        let replacement = sampleComponent(&ids, name: "New windows", spaces: windows.spaceIDs, systems: windows.systemIDs)
        try store.replaceComponent(windows.id, with: replacement, now: now)
    case "delete-component-blocked":
        let filters = try #require(snapshot.components.first { $0.name == "HRV filters" })
        #expect(throws: StoreError.historyBlocksDeletion(eventCount: 3)) {
            try store.deleteComponent(filters.id, includingHistory: false)
        }
    case "delete-parent-blocked":
        let hrv = try #require(snapshot.components.first { $0.name == "HRV unit" })
        #expect(throws: StoreError.childrenBlockDeletion(count: 1)) {
            try store.deleteComponent(hrv.id, includingHistory: false)
        }
    case "add-contact":
        try store.addContact(sampleContact(&ids, name: "Bea"))
    case "update-contact":
        var contact = try #require(snapshot.contacts.first)
        contact.notes = "Example only"
        try store.updateContact(contact)
    case "delete-contact":
        try store.addContact(sampleContact(&ids, name: "Bea"))
        let added = try #require(store.snapshot().contacts.first { $0.name == "Bea" })
        try store.deleteContact(added.id)
    case "delete-contact-blocked":
        let contact = try #require(snapshot.contacts.first)
        #expect(throws: StoreError.contactBlocksDeletion) {
            try store.deleteContact(contact.id)
        }
    case "add-rule":
        let oven = try #require(snapshot.components.first { $0.name == "Oven" })
        try store.addRule(sampleRule(&ids, title: "Descale", subject: .component(oven.id)))
    case "update-rule":
        var rule = try #require(snapshot.maintenanceRules.first { $0.title == "Inspect the oven" })
        rule.instructions = "Look at the seal."
        try store.updateRule(rule)
    case "delete-rule":
        let rule = try #require(snapshot.maintenanceRules.first { $0.title == "Inspect the oven" })
        try store.deleteRule(rule.id)
    case "log-event":
        let oven = try #require(snapshot.components.first { $0.name == "Oven" })
        try store.logEvent(sampleEvent(&ids, title: "Observed", subject: .component(oven.id), kind: .EventKind.observation))
    case "update-event":
        var event = try #require(snapshot.events.first)
        event.notes = "Edited"
        try store.updateEvent(event)
    case "log-maintenance":
        let rule = try #require(snapshot.maintenanceRules.first { $0.title == "Inspect the oven" })
        try store.logMaintenance(
            ruleID: rule.id,
            draft: MaintenanceDraft(occurredOn: PartialDate(isoText: "2026-11-01")!),
            id: ids.next(),
            now: now
        )
    case "skip":
        let rule = try #require(snapshot.maintenanceRules.first { $0.title == "Inspect the oven" })
        try store.skipOccurrence(ruleID: rule.id, on: CivilDate(isoText: "2026-11-01")!, note: "Away", id: ids.next(), now: now)
    case "add-warranty":
        let oven = try #require(snapshot.components.first { $0.name == "Oven" })
        try store.addWarranty(Warranty(id: ids.next(), componentID: oven.id, createdAt: now, updatedAt: now, provider: "Extra"))
    case "update-warranty":
        var warranty = try #require(snapshot.warranties.first { $0.provider == "Bosch" })
        warranty.terms = "Extended"
        try store.updateWarranty(warranty)
    case "delete-warranty":
        let warranty = try #require(snapshot.warranties.first { $0.provider == "Zehnder" })
        try store.deleteWarranty(warranty.id)
    case "add-attachment":
        try store.addAttachment(Attachment(
            id: ids.next(),
            sha256: "463a0224cf8664807e2cae04f4552c6fd9c50336892e8cf67159cc91b36bf9b5",
            byteSize: 1, mediaType: "image/jpeg", filename: "extra.jpg",
            createdAt: now, updatedAt: now
        ))
    case "update-attachment":
        var attachment = try #require(snapshot.attachments.first)
        attachment.title = "Retitled"
        try store.updateAttachment(attachment)
    case "delete-link":
        let link = try #require(snapshot.attachments.flatMap(\.links).first)
        try store.deleteAttachmentLink(link.id)
    case "delete-attachment":
        let attachment = try #require(snapshot.attachments.first)
        try store.deleteAttachment(attachment.id)
    case "import-again":
        try store.importSnapshot(snapshot)
    default:
        Issue.record("Missing write \(name)")
    }
}
