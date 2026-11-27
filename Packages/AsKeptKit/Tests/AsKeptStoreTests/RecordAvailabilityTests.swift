import AsKeptCore
@testable import AsKeptStore
import Foundation
import GRDB
import Testing

@Test func anUnavailablePropertyDoesNotHideHealthyAndHeldRecords() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("isolated-library")
    let files = FileManager.default
    let first = sampleProperty(&ids, name: "House")
    let second = sampleProperty(&ids, name: "Workshop")
    let held = sampleProperty(&ids, name: "Held")
    let missing = ids.next()
    let damaged = ids.next()
    let blocked = ids.next()
    let wrong = ids.next()
    for property in [first, second] { _ = try library.create(property) }
    try library.install(RecordSnapshot(property: held), destination: .newRecord,
                        held: HeldDocuments(record: Data(), manifest: Data())) { _ in }
    func folder(_ id: EntityID) -> URL { library.root.appendingPathComponent(id.rawValue, isDirectory: true) }
    for id in [missing, damaged, blocked, wrong] {
        try files.createDirectory(at: folder(id), withIntermediateDirectories: false)
    }
    let invalid = Data("This is not SQLite".utf8)
    let invalidPath = folder(damaged).appendingPathComponent("record.sqlite")
    try invalid.write(to: invalidPath)
    let heldDatabase = folder(held.id).appendingPathComponent("record.sqlite")
    let mismatchedPath = folder(wrong).appendingPathComponent("record.sqlite")
    try files.copyItem(at: heldDatabase, to: mismatchedPath)
    let mismatchedBytes = try Data(contentsOf: mismatchedPath)
    try files.setAttributes([.posixPermissions: 0], ofItemAtPath: folder(blocked).path)
    defer { try? files.setAttributes([.posixPermissions: 0o700], ofItemAtPath: folder(blocked).path) }

    let list = Dictionary(uniqueKeysWithValues: try library.records().map { ($0.id, $0) })
    #expect(list[first.id]?.mode == .editable)
    #expect(list[second.id]?.mode == .editable)
    #expect(list[held.id]?.mode == .held)
    #expect(list[missing]?.issue == .missingDatabase)
    #expect(list[damaged]?.issue == .unreadable)
    if access(folder(blocked).path, X_OK) != 0 {
        #expect(list[blocked]?.issue == .unreadable)
    } else {
        // Some Linux CI runs as root and can traverse mode-000 directories.
        #expect(list[blocked]?.issue == .missingDatabase)
    }
    #expect(list[wrong]?.issue == .identityMismatch)
    #expect(try Data(contentsOf: invalidPath) == invalid)
    #expect(try Data(contentsOf: mismatchedPath) == mismatchedBytes)
    #expect(try library.open(second.id).snapshot().property == second)

    try library.delete(missing)
    #expect(try library.summary(missing) == nil)
    try library.delete(damaged)
    #expect(try library.summary(damaged) == nil)
    #expect(try library.open(first.id).snapshot().property == first)
}

@Test func retryReadsARecoveredRecordButMissingLibraryRootIsAnError() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("recovered-record")
    let fixture = try TestLibrary.make("recovered-record-source")
    let property = sampleProperty(&ids)
    let directory = library.root.appendingPathComponent(property.id.rawValue)
    let database = directory.appendingPathComponent("record.sqlite")
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    #expect(try library.records().first?.issue == .missingDatabase)
    try fixture.install(RecordSnapshot(property: property), destination: .newRecord,
                        held: HeldDocuments(record: Data(), manifest: Data())) { _ in }
    let source = try fixture.open(property.id).directory.appendingPathComponent("record.sqlite")
    try FileManager.default.copyItem(at: source, to: database)
    #expect(try library.records().first?.mode == .editable)
    #expect(try library.open(property.id).snapshot().property == property)

    let removed = library.root.appendingPathExtension("moved")
    try FileManager.default.moveItem(at: library.root, to: removed)
    defer { try? FileManager.default.moveItem(at: removed, to: library.root) }
    #expect(throws: (any Error).self) { try library.records() }
}

@Test func replaceRejectsFastWritesEvenWhenTimestampsAndNameMatch() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("stale-fast-writes")
    let property = sampleProperty(&ids)
    let store = try library.create(property)
    let confirmed = try #require(try library.summary(property.id))
    let first = sampleEvent(&ids, title: "First intervening edit", subject: .property)
    let second = sampleEvent(&ids, title: "Second intervening edit", subject: .property)
    try store.logEvent(first)
    try store.logEvent(second)
    let stamp = Date(timeIntervalSince1970: Double(confirmed.updatedAt.millisecondsSinceUnixEpoch) / 1000)
    for name in ["record.sqlite", "record.sqlite-wal"] {
        let file = store.directory.appendingPathComponent(name)
        if FileManager.default.fileExists(atPath: file.path) {
            try FileManager.default.setAttributes([.modificationDate: stamp], ofItemAtPath: file.path)
        }
    }
    #expect(throws: StoreError.recordChanged) {
        try library.install(RecordSnapshot(property: property), destination: .replace(confirmed)) { _ in }
    }
    #expect(try store.snapshot().events == [first, second])
}

@Test func replacementUsesTheRecordIncarnationAndSurvivesCheckpointAndReopen() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("replacement-incarnation")
    let property = sampleProperty(&ids)
    var store: RecordStore? = try library.create(property)
    let old = try #require(try library.summary(property.id))
    try library.delete(property.id)
    store = try library.create(property)
    #expect(throws: StoreError.recordChanged) {
        try library.install(RecordSnapshot(property: property), destination: .replace(old)) { _ in }
    }
    let confirmed = try #require(try library.summary(property.id))
    try store?.queue.inDatabase { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
    try store?.rebuildSearchIndex()
    store = nil
    let peer = try RecordLibrary(root: library.root)
    var replacement = property
    replacement.name = "Reviewed replacement"
    try peer.install(RecordSnapshot(property: replacement), destination: .replace(confirmed)) { _ in }
    #expect(try library.open(property.id).snapshot().property == replacement)
}

@Test func replacementAndAConcurrentWindowEditCannotBothCommitAgainstTheOldState() async throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("replacement-window")
    let peer = try RecordLibrary(root: library.root)
    let property = sampleProperty(&ids)
    let store = try peer.create(property)
    let expected = try #require(try library.summary(property.id))
    let event = sampleEvent(&ids, title: "Other window", subject: .property)
    let writing = Task.detached {
        do { try store.logEvent(event); return true }
        catch StoreError.recordChanged { return false }
    }
    let replacing = Task.detached {
        do {
            try library.install(RecordSnapshot(property: property), destination: .replace(expected)) { _ in }
            return true
        } catch StoreError.recordChanged { return false }
    }
    let wrote = try await writing.value
    let replaced = try await replacing.value
    #expect(wrote != replaced)
    #expect(try library.open(property.id).snapshot().events.contains(event) == wrote)
}
