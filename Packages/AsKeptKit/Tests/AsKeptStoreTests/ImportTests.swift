import AsKeptArchive
import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation
import GRDB
import Testing

private enum InjectedImportFailure: Error {
    case checkpoint
}

private struct FailImportAt: WriteCheckpoint {
    let name: String

    func checkpoint(_ name: String) throws {
        if self.name == name { throw InjectedImportFailure.checkpoint }
    }
}

@Test(arguments: ["database", "snapshot", "blobs", "held", "replace"])
func failedReplacementPreservesEveryOldFile(stage: String) throws {
    let library = try TestLibrary.make("replace-failure-\(stage)")
    let source = DemoProperty.make()
    try library.install(source, destination: .newRecord, ingestBlobs: demoBlobs)
    let old = try library.open(source.property.id)
    let oldSnapshot = try old.snapshot()
    let before = try contents(of: old.directory)
    let summary = try #require(try library.summary(source.property.id))
    var replacement = source
    replacement.property.name = "Replacement"
    let held = HeldDocuments(record: Data("record".utf8), manifest: Data("manifest".utf8))

    #expect(throws: InjectedImportFailure.checkpoint) {
        try library.install(replacement, destination: .replace(summary), held: held,
                            checkpoint: FailImportAt(name: stage), ingestBlobs: demoBlobs)
    }
    #expect(try contents(of: old.directory) == before)
    #expect(try old.snapshot() == oldSnapshot)
    #expect(try library.open(source.property.id).snapshot() == oldSnapshot)
    #expect(try library.records() == [summary])
    #expect(try FileManager.default.contentsOfDirectory(atPath: library.root.path) == [source.property.id.rawValue])
}

@Test func stagedReplacementPublishesOnlyVerifiedDataAndRetiresOpenHandles() async throws {
    let library = try TestLibrary.make("replace-commit")
    let source = DemoProperty.make()
    try library.install(source, destination: .newRecord, ingestBlobs: demoBlobs)
    let original = try library.open(source.property.id)
    var stream = original.snapshots().makeAsyncIterator()
    #expect(try await stream.next()?.property.name == source.property.name)
    let summary = try #require(try library.summary(source.property.id))
    var replacement = source
    replacement.property.name = "Replacement"

    #expect(throws: StoreError.self) {
        try library.install(replacement, destination: .replace(summary)) { _ in }
    }
    #expect(try original.snapshot().property.name == source.property.name)
    try library.install(replacement, destination: .replace(summary)) { staged in
        #expect(try original.snapshot().property.name == source.property.name)
        #expect(staged != original.directory)
        try demoBlobs(staged)
    }

    #expect(try await stream.next() == nil)
    #expect(throws: StoreError.recordChanged) { try original.snapshot() }
    let saved = try library.open(source.property.id)
    #expect(try saved.snapshot().property.name == replacement.property.name)
    #expect(try saved.verify().damagedTitles.isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: library.root.path) == [source.property.id.rawValue])
}

@Test func aNewImportCannotOverwriteAnExistingRecord() throws {
    let library = try TestLibrary.make("replace-requires-consent")
    var ids = SequentialIDGenerator(start: 1)
    let property = sampleProperty(&ids)
    let existing = try library.create(property)
    var replacement = property
    replacement.name = "Replacement"
    #expect(throws: StoreError.recordExists) {
        try library.install(RecordSnapshot(property: replacement), destination: .newRecord) { _ in }
    }
    #expect(try existing.snapshot().property == property)
}

@Test(arguments: [true, false])
func linkedPathsCannotBeOpenedReplacedOrDeletedAsLocalRecords(linkDirectory: Bool) throws {
    let library = try TestLibrary.make("linked-record-\(linkDirectory)")
    let other = try TestLibrary.make("linked-source-\(linkDirectory)")
    var ids = SequentialIDGenerator(start: 1)
    let property = sampleProperty(&ids)
    let source = try other.create(property)
    let summary = try #require(try other.summary(property.id))
    let files = FileManager.default
    let directory = library.root.appendingPathComponent(property.id.rawValue, isDirectory: true)
    let link: URL
    let target: URL
    if linkDirectory {
        link = directory
        target = source.directory
    } else {
        try files.createDirectory(at: directory, withIntermediateDirectories: false)
        link = directory.appendingPathComponent("record.sqlite")
        target = source.directory.appendingPathComponent("record.sqlite")
    }
    try files.createSymbolicLink(at: link, withDestinationURL: target)
    let before = try contents(of: source.directory)

    #expect(try library.summary(property.id)?.issue == .invalidLocation)
    #expect(throws: StoreError.unavailable(.invalidLocation)) { try library.open(property.id) }
    #expect(throws: StoreError.unavailable(.invalidLocation)) { try library.delete(property.id) }
    #expect(throws: StoreError.recordChanged) {
        try library.install(RecordSnapshot(property: property), destination: .replace(summary)) { _ in }
    }
    #expect(try files.destinationOfSymbolicLink(atPath: link.path) == target.path)
    #expect(try contents(of: source.directory) == before)
    #expect(try source.snapshot().property == property)
}

@Test(arguments: ["completion", "calendar", "seasonal"], ["2027-01-15", "2027-07-01", "2029-07-01"])
func skipPreviewMatchesTheSavedEventAndPreservesEvidence(form: String, date: String) throws {
    var ids = SequentialIDGenerator(start: 100)
    let library = try TestLibrary.make("preview-\(form)-\(date)")
    let store = try library.create(sampleProperty(&ids))
    let start = CivilDate(isoText: "2026-01-15")!
    let every = Schedule.Interval(count: 12, unit: .month)
    let schedule: Schedule
    switch form {
    case "completion": schedule = .completion(every: every, start: start)
    case "calendar": schedule = .calendar(every: every, start: start, earlyDays: 36)
    default:
        schedule = .seasonal(window: .init(from: MonthDay(isoText: "01-15")!, to: MonthDay(isoText: "02-15")!), start: start, earlyDays: 36)
    }
    let rule = sampleRule(&ids, title: "Inspect equipment", subject: .property, schedule: schedule.jsonText)
    try store.addRule(rule)
    let done = PartialDate.day(start)
    try store.logMaintenance(ruleID: rule.id, draft: MaintenanceDraft(occurredOn: done), id: ids.next(), now: fixedNow())
    let actionDate = try #require(CivilDate(isoText: date))
    let view = try #require(store.maintenance(for: try store.snapshot()))
    let preview = try view.previewSkipping(rule.id, on: actionDate)

    try store.skipOccurrence(ruleID: rule.id, on: preview.actionDate, note: nil, id: ids.next(), now: fixedNow(), expected: preview)
    let status = try store.ruleStatus(rule.id, today: actionDate)
    #expect(status == preview.statusAfterSave)
    #expect(status.lastDone == done)
    #expect(status.lastResolved?.outcome == .skipped)
    let saved = try #require(try store.snapshot().events.first { $0.kind == .EventKind.skipped })
    #expect(saved.occurredOn == .day(actionDate))
    #expect(Outcome.forLinkedEvent(kind: saved.kind.rawValue) == .skipped)
}

private func demoBlobs(_ directory: URL) throws {
    for bytes in DemoProperty.blobs.values {
        _ = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: fixedNow())
    }
}

private func contents(of directory: URL) throws -> [String: Data] {
    let files = FileManager.default
    return try files.subpathsOfDirectory(atPath: directory.path).reduce(into: [:]) { result, name in
        let url = directory.appendingPathComponent(name)
        if try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true {
            result[name] = try Data(contentsOf: url)
        }
    }
}

@Test(arguments: [RecordMode.editable, .held, .newerDatabaseSchema])
func wholeRecordDeletionWorksInEveryMode(_ mode: RecordMode) throws {
    let library = try TestLibrary.make("whole-delete-\(mode)")
    let snapshot = DemoProperty.make()
    let id = snapshot.property.id
    let directory = library.root.appendingPathComponent(id.rawValue)
    let held = mode == .held ? HeldDocuments(record: Data("record".utf8), manifest: Data("manifest".utf8)) : nil
    try library.install(snapshot, destination: .newRecord, held: held, ingestBlobs: demoBlobs)

    // A hard link lets the test inspect exactly the inode that was deleted.
    let database = directory.appendingPathComponent("record.sqlite")
    if mode == .newerDatabaseSchema {
        let writer = try DatabaseQueue(path: database.path)
        try writer.writeWithoutTransaction {
            try $0.execute(sql: "PRAGMA journal_mode = DELETE")
            try $0.execute(sql: "PRAGMA user_version = \(Schema.currentVersion + 1)")
        }
        try writer.close()
        #expect(try library.summary(id)?.mode == .newerDatabaseSchema)
    }
    let witness = library.root.appendingPathComponent("database-before-delete")
    try FileManager.default.linkItem(at: database, to: witness)
    let before = try Data(contentsOf: witness)
    let openHandle = mode == .newerDatabaseSchema ? nil : try library.open(id)
    if mode == .held {
        #expect(try openHandle?.heldDocuments() == held)
    }
    try library.delete(id)
    #expect(!FileManager.default.fileExists(atPath: directory.path))
    #expect(try library.records().isEmpty)
    #expect(try FileManager.default.contentsOfDirectory(atPath: library.root.path) == [witness.lastPathComponent])
    if mode != .editable {
        #expect(try Data(contentsOf: witness) == before)
    }
    if let openHandle {
        #expect(throws: StoreError.recordChanged) { try openHandle.snapshot() }
    }
}

@Test func startupReclaimsOnlyAbandonedOwnedDirectories() throws {
    let library = try TestLibrary.make("stale-stage-cleanup")
    let now = Date(timeIntervalSince1970: 1_800_000_000)
    var ids = SequentialIDGenerator(start: 0)
    let property = sampleProperty(&ids)
    let store = try library.create(property)
    let files = FileManager.default

    func make(_ name: String, age: TimeInterval) throws -> URL {
        let path = library.root.appendingPathComponent(name, isDirectory: true)
        try files.createDirectory(at: path, withIntermediateDirectories: false)
        try files.setAttributes([.modificationDate: now.addingTimeInterval(-age)], ofItemAtPath: path.path)
        return path
    }

    let old = 25.0 * 60 * 60
    let preSwap = try make(".import-\(UUID().uuidString)", age: old)
    // After an exchange this same reserved path owns an old record directory.
    let postSwap = try make(".import-\(UUID().uuidString)", age: old)
    try Data("old SQLite file".utf8).write(to: postSwap.appendingPathComponent("record.sqlite"))
    try files.setAttributes([.modificationDate: now.addingTimeInterval(-old)], ofItemAtPath: postSwap.path)
    let deleted = try make(".deleted-\(UUID().uuidString)", age: old)
    let recent = try make(".import-\(UUID().uuidString)", age: 60)
    let unrelated = try make(".unrelated", age: old)
    let lookalike = try make(".import-manual-backup", age: old)
    let symlink = library.root.appendingPathComponent(".import-\(UUID().uuidString)")
    try files.createSymbolicLink(at: symlink, withDestinationURL: store.directory)
    try files.setAttributes([.modificationDate: now.addingTimeInterval(-old)], ofItemAtPath: store.directory.path)

    #expect(try library.removeAbandonedStaging(now: now) == 3)
    for path in [preSwap, postSwap, deleted] { #expect(!files.fileExists(atPath: path.path)) }
    for path in [recent, unrelated, lookalike, symlink, store.directory] { #expect(files.fileExists(atPath: path.path)) }
    #expect(try store.snapshot().property == property)
}

@Test func staleCleanupSkipsAnInstallHoldingTheLibraryLock() throws {
    let library = try TestLibrary.make("active-stage-cleanup")
    let peer = try RecordLibrary(root: library.root)
    let snapshot = DemoProperty.make()
    let time = Date(timeIntervalSince1970: 1_800_000_000)
    try library.install(snapshot, destination: .newRecord) { directory in
        try demoBlobs(directory)
        try FileManager.default.setAttributes([.modificationDate: time.addingTimeInterval(-100_000)],
                                              ofItemAtPath: directory.path)
        #expect(try peer.removeAbandonedStaging(now: time) == 0)
        #expect(FileManager.default.fileExists(atPath: directory.path))
    }
    #expect(try library.open(snapshot.property.id).snapshot().property == snapshot.property)
    #expect(try FileManager.default.contentsOfDirectory(atPath: library.root.path) == [snapshot.property.id.rawValue])
}
