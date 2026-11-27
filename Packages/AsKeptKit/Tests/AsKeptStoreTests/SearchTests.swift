import AsKeptArchive
import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation
import Testing

@Test func searchFoldsDiacriticsAndIgnoresOperators() throws {
    let opened = try openDemo(named: "search")
    let pinki = try opened.store.search("pinki")
    #expect(pinki.contains { $0.title == "Brīvības nams" })
    let model = try opened.store.search("Comfo")
    #expect(model.contains { $0.kind == "component" && $0.title == "HRV unit" })
    _ = try opened.store.search("OR \" AND * ( )")
    try opened.store.rebuildSearchIndex()
    let rebuilt = try opened.store.search("pinki")
    #expect(rebuilt == pinki)
}

@Test func aHeldRecordRefusesWritesAndGivesNoMaintenanceStatus() throws {
    let library = try TestLibrary.make("held")
    let file = repositoryRoot().appendingPathComponent("spec/examples/forward-compat/newer-minor-held.askept")
    let archive = try AsKeptArchive.read(Data(contentsOf: file))
    let held = HeldDocuments(record: archive.recordJSON, manifest: archive.manifestJSON)
    try library.install(archive.snapshot, destination: .newRecord, held: held) { directory in
        for bytes in archive.blobs.values {
            _ = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: fixedNow())
        }
    }
    let store = try library.open(archive.recordID)
    let summary = try store.nowSummary(today: DemoProperty.referenceToday)
    #expect(summary.isHeld)
    #expect(summary.isAllClear == false)
    #expect(summary.needsAttention.isEmpty)
    let rule = try #require(try store.snapshot().maintenanceRules.first)
    #expect(throws: StoreError.held) { try store.ruleStatus(rule.id, today: DemoProperty.referenceToday) }
    #expect(throws: StoreError.held) { try store.deleteEvent(try #require(store.snapshot().events.first).id) }
    let snapshot = try store.snapshot()
    let attachment = try #require(snapshot.attachments.first)
    #expect(throws: StoreError.held) { try store.importSnapshot(snapshot) }
    #expect(throws: StoreError.held) { try store.rebuildSearchIndex() }
    #expect(throws: StoreError.held) {
        try store.attachFile(bytes: Data("must not be stored".utf8), attachment: attachment, now: fixedNow())
    }
    #expect(try store.search("pinki").contains { $0.title == "Brīvības nams" })
    #expect(try store.garbageCollect(now: fixedNow()) == [])
}

@Test func eachSearchableDemoFieldFindsItsOwnRecord() throws {
    let opened = try openDemo(named: "all-search-fields")
    let snapshot = try opened.store.snapshot()
    func check(_ values: [String?], id: EntityID, kind: String) throws {
        for value in values.compactMap({ $0 }) where SearchIndex.matchExpression(value) != nil {
            let hits = try opened.store.search(value)
            #expect(hits.contains { $0.kind == kind && $0.id == id && !$0.title.isEmpty },
                    "Could not find \(kind) by \(value)")
        }
    }
    let property = snapshot.property
    try check([property.name, property.address, property.notes], id: property.id, kind: "property")
    for space in snapshot.spaces {
        try check([space.name, space.notes], id: space.id, kind: "space")
    }
    for system in snapshot.systems {
        try check([system.name, system.notes], id: system.id, kind: "system")
    }
    for component in snapshot.components {
        try check([component.name, component.manufacturer, component.model, component.serialNumber, component.notes]
                  + component.specs.flatMap { [$0.label, $0.value] }, id: component.id, kind: "component")
    }
    for contact in snapshot.contacts {
        try check([contact.name, contact.organization, contact.role, contact.phone, contact.email,
                   contact.website, contact.address, contact.notes], id: contact.id, kind: "contact")
    }
    for event in snapshot.events {
        try check([event.title, event.notes], id: event.id, kind: "event")
    }
    for attachment in snapshot.attachments {
        try check([attachment.title, attachment.filename, attachment.notes], id: attachment.id, kind: "attachment")
    }
}

@Test func searchIncludesAddressWebsiteAndUntitledFiles() throws {
    let opened = try openDemo(named: "search-contact-fields")
    let snapshot = try opened.store.snapshot()
    var contact = try #require(snapshot.contacts.first)
    contact.address = "19 Timber Way"
    contact.website = "https://redcedar.example.test"
    try opened.store.updateContact(contact)
    #expect(try opened.store.search("timber").contains { $0.id == contact.id })
    #expect(try opened.store.search("redced").contains { $0.id == contact.id })
    var file = try #require(snapshot.attachments.first)
    file.title = nil
    try opened.store.updateAttachment(file)
    #expect(try opened.store.search(file.filename).contains { $0.id == file.id && $0.title == file.filename })
}
