import AsKeptArchive
import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation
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
