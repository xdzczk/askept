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
    #expect(throws: StoreError.held) { try library.delete(archive.recordID) }
    #expect(throws: StoreError.held) {
        try store.attachFile(bytes: Data("must not be stored".utf8), attachment: attachment, now: fixedNow())
    }
    #expect(try store.search("pinki").contains { $0.title == "Brīvības nams" })
    #expect(try store.garbageCollect(now: fixedNow()) == [])
}
