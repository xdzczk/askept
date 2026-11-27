import AsKeptArchive
import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation
import GRDB
import Synchronization
import Testing

@Test func importingAnotherPropertyCannotChangeLocalHistoryOrIdentity() throws {
    let library = try TestLibrary.make("snapshot-identity")
    let original = DemoProperty.make()
    try library.install(original, destination: .newRecord, ingestBlobs: ingestDemoBlobs)
    let store = try library.open(original.property.id)
    let before = try store.summary()
    let beforeSnapshot = try store.snapshot()
    var ids = SequentialIDGenerator(start: 100_000)
    let other = try IdentifierRemap.clone(original, generator: &ids)

    #expect(throws: StoreError.snapshotIdentityMismatch) { try store.importSnapshot(other) }
    #expect(throws: StoreError.snapshotIdentityMismatch) { try store.updateProperty(other.property) }
    #expect(throws: StoreError.snapshotIdentityMismatch) {
        try library.install(other, destination: .replace(before)) { _ in
            Issue.record("Replacement with the wrong identity reached blob intake")
        }
    }
    #expect(try store.summary() == before)
    #expect(try store.snapshot() == beforeSnapshot)
    for (hash, bytes) in DemoProperty.blobs {
        #expect(try BlobStore.read(recordDirectory: store.directory, sha256: hash) == bytes)
    }

    var sameProperty = beforeSnapshot
    sameProperty.property.name = "Same local property"
    try store.importSnapshot(sameProperty)
    #expect(try store.snapshot() == sameProperty)
    #expect(try store.summary().revision != before.revision)
}

@Test func logicalEditsAdvanceTimeAndSameClockWritesHaveDistinctRevisions() throws {
    var ids = SequentialIDGenerator(start: 1)
    let clock = TestModificationClock(fixedNow())
    let library = try TestLibrary.make("logical-modification", clock: clock)
    let property = sampleProperty(&ids)
    let created = try library.create(property)
    let initial = try created.summary()
    #expect(initial.updatedAt == property.updatedAt)

    let later = try #require(Instant(isoText: "2026-11-25T14:00:00.000Z"))
    clock.set(later)
    let equipment = sampleComponent(&ids, name: "Pump")
    try created.addComponent(equipment)
    let firstEdit = try created.summary()
    #expect(firstEdit.updatedAt == later)
    let event = sampleEvent(&ids, title: "Checked pump", subject: .component(equipment.id))
    try created.logEvent(event)
    let secondEdit = try created.summary()
    #expect(secondEdit.updatedAt == firstEdit.updatedAt)
    #expect(secondEdit.revision != firstEdit.revision)

    clock.set(try #require(Instant(isoText: "2026-11-26T14:00:00.000Z")))
    #expect(throws: FailedAfterRevision.self) {
        try created.deleteComponent(equipment.id, includingHistory: true, checkpoint: FailedAfterRevision())
    }
    #expect(try created.summary() == secondEdit)
    #expect(try created.snapshot().events == [event])
    try created.updateComponent(equipment)
    try created.importSnapshot(created.snapshot())
    try created.rebuildSearchIndex()
    try created.queue.inDatabase { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
    let path = created.directory.appendingPathComponent("record.sqlite").path
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: path)
    let reopened = try RecordStore(directory: created.directory, clock: clock)
    #expect(try reopened.summary() == secondEdit)
    try created.deleteEvent(event.id)
    #expect(try created.summary().updatedAt == clock.now())
}

@Test func stageInitializationCannotReplaceAnInitializedSnapshot() throws {
    let library = try TestLibrary.make("stage-initialization")
    let directory = library.root.appendingPathComponent("stage")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let stage = try RecordStore(directory: directory)
    var ids = SequentialIDGenerator(start: 1)
    let property = sampleProperty(&ids)
    let incoming = RecordSnapshot(property: property)
    #expect(throws: StoreError.snapshotIdentityMismatch) { try stage.importSnapshot(incoming) }
    try stage.initializeSnapshot(incoming, preserving: nil, checkpoint: nil)
    let before = try stage.summary()
    #expect(throws: StoreError.recordExists) {
        try stage.initializeSnapshot(RecordSnapshot(property: sampleProperty(&ids)), preserving: nil, checkpoint: nil)
    }
    #expect(try stage.summary() == before)
    #expect(try stage.snapshot() == incoming)
}

@Test func copiesAndClonesUseTheirOwnHistoryAndLiftingKeepsTheHeldTime() throws {
    let library = try TestLibrary.make("copy-logical-time")
    var ids = SequentialIDGenerator(start: 1)
    let property = sampleProperty(&ids)
    var event = sampleEvent(&ids, title: "An edit in the source", subject: .property)
    event.updatedAt = try #require(Instant(isoText: "2026-10-01T12:00:00.000Z"))
    let source = RecordSnapshot(property: property, events: [event])
    let held = HeldDocuments(record: Data("retained".utf8), manifest: Data())
    try library.install(source, destination: .newRecord, held: held) { _ in }
    let saved = try #require(try library.summary(property.id))
    let reopened = try RecordStore(directory: library.open(property.id).directory)
    #expect(try reopened.summary() == saved)
    #expect(saved.updatedAt == event.updatedAt)
    #expect(saved.mode == .held)
    #expect(throws: StoreError.held) { try reopened.importSnapshot(source) }

    try library.install(source, destination: .liftHold(saved)) { _ in }
    let lifted = try #require(try library.summary(property.id))
    #expect(lifted.updatedAt == saved.updatedAt)
    #expect(lifted.revision != saved.revision)
    #expect(lifted.mode == .editable)

    let earlier = RecordSnapshot(property: property)
    try library.install(earlier, destination: .replace(lifted)) { _ in }
    let replaced = try #require(try library.summary(property.id))
    #expect(replaced.updatedAt == property.updatedAt)
    #expect(replaced.revision != lifted.revision)
    #expect(try library.open(property.id).snapshot() == earlier)

    let clone = try IdentifierRemap.clone(source, generator: &ids)
    try library.install(clone, destination: .newRecord) { _ in }
    #expect(clone.property.id != property.id)
    #expect(clone.events.first?.id != event.id)
    #expect(try library.summary(clone.property.id)?.updatedAt == event.updatedAt)
    #expect(try library.summary(property.id) == replaced)
}

@Test(arguments: ["v4-live", "v4-held", "v3-held"])
func olderDatabasesUseTheLatestKnownEntityEdit(_ fixture: String) throws {
    let library = try TestLibrary.make("logical-migration-\(fixture)")
    var ids = SequentialIDGenerator(start: 1)
    let property = sampleProperty(&ids)
    let eventID = ids.next()
    let edited = try #require(Instant(isoText: "2026-05-16T12:30:00.000Z"))
    let directory = library.root.appendingPathComponent(property.id.rawValue, isDirectory: true)
    let file = directory.appendingPathComponent("record.sqlite")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    let held = fixture.hasSuffix("-held")
    if held {
        try FileManager.default.createDirectory(at: directory.appendingPathComponent("held"), withIntermediateDirectories: false)
    }
    let migration = fixture.hasPrefix("v4") ? "v4" : "v3"
    let queue = try DatabaseQueue(path: file.path)
    try Schema.migrator().migrate(queue, upTo: migration)
    try queue.write { db in
        try db.execute(
            sql: "INSERT INTO property (id, name, time_zone, currency_code, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)",
            arguments: [property.id.rawValue, property.name, property.timeZone, property.currencyCode,
                        property.createdAt.isoText, property.updatedAt.isoText]
        )
        try db.execute(
            sql: "INSERT INTO event (id, kind, title, occurred_on, created_at, updated_at) VALUES (?, ?, ?, ?, ?, ?)",
            arguments: [eventID.rawValue, "serviced", "Earlier event", "2026-01-02", property.createdAt.isoText, edited.isoText]
        )
    }
    let original = try queue.read(SnapshotReader.read)
    let token = try queue.read { db in
        if migration == "v3" { return nil as String? }
        return try String.fetchOne(db, sql: "SELECT token FROM record_revision WHERE singleton = 1")
    }
    try queue.close()
    try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1)], ofItemAtPath: file.path)
    let before = try Data(contentsOf: file)

    let opened = try library.open(property.id)
    let summary = try opened.summary()
    #expect(summary.updatedAt == edited)
    #expect(try opened.snapshot() == original)
    if let token { #expect(summary.revision == .database(token)) }
    if held {
        #expect(summary.mode == .held)
        #expect(try Data(contentsOf: file) == before)
        #expect(try opened.queue.read(DatabaseOpener.userVersion) == (migration == "v4" ? 4 : 3))
    } else {
        #expect(summary.mode == .editable)
        #expect(try opened.queue.read(DatabaseOpener.userVersion) == 5)
        #expect(FileManager.default.fileExists(atPath: directory.appendingPathComponent("backups/record-before-v5.sqlite").path))
    }
}

private func ingestDemoBlobs(_ directory: URL) throws {
    for bytes in DemoProperty.blobs.values {
        _ = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: fixedNow())
    }
}

private final class TestModificationClock: Clock {
    private let instant: Mutex<Instant>

    init(_ instant: Instant) { self.instant = Mutex(instant) }
    func now() -> Instant { instant.withLock { $0 } }
    func set(_ value: Instant) { instant.withLock { $0 = value } }
}

private struct FailedAfterRevision: WriteCheckpoint, Error {
    func checkpoint(_ name: String) throws {
        if name == "inserted" { throw self }
    }
}
