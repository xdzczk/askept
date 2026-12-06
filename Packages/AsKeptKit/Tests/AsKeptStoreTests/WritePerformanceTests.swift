import AsKeptArchive
import AsKeptCore
@testable import AsKeptStore
import Foundation
import GRDB
import Testing

@Test func longLivedRecordWritePerformance() throws {
    var ids = SequentialIDGenerator(start: 10_000)
    let property = sampleProperty(&ids, name: "Long-lived property")
    let wing = sampleSpace(&ids, name: "Main wing")
    let plant = sampleSystem(&ids, name: "Plant")
    let spaces = (0..<25).map { sampleSpace(&ids, name: "Room \($0)", parent: wing.id) }
    let systems = (0..<12).map { sampleSystem(&ids, name: "Circuit \($0)", parent: plant.id) }
    let components = (0..<300).map {
        sampleComponent(&ids, name: "Unit \($0)", spaces: [spaces[$0 % spaces.count].id],
                        systems: [systems[$0 % systems.count].id])
    }
    let today = try #require(CivilDate(isoText: "2026-11-01"))
    let now = fixedNow()
    let schedule = Schedule.completion(every: .init(count: 1, unit: .year), start: today).jsonText
    let rules = components.enumerated().map { i, component in
        sampleRule(&ids, title: "Inspect unit \(i)", subject: .component(component.id), schedule: schedule)
    }
    let events = (0..<5_000).map { i in
        sampleEvent(&ids, title: "Service report \(i)", subject: .component(components[i % components.count].id),
                    on: String(2000 + i % 26))
    }
    let payload = Data("Representative PDF test bytes".utf8)
    let digest = SHA256.hex(payload)
    let documents = (0..<2_000).map { i in
        let id = ids.next()
        let link = AttachmentLink(id: ids.next(), target: .event(events[i].id))
        return AsKeptCore.Attachment(id: id, sha256: digest, byteSize: Int64(payload.count),
                                     mediaType: "application/pdf", filename: "invoice-\(i).pdf",
                                     createdAt: now, updatedAt: now, title: "Service invoice \(i)",
                                     notes: "Installation, labour, inspection and parts", links: [link])
    }
    let snapshot = RecordSnapshot(property: property, spaces: [wing] + spaces, systems: [plant] + systems,
                                  components: components, maintenanceRules: rules, events: events, attachments: documents)
    let library = try TestLibrary.make("long-lived-writes")
    let store = try library.create(property)
    try store.importSnapshot(snapshot)
    _ = try BlobStore.ingest(recordDirectory: store.directory, bytes: payload, now: now)

    let clock = ContinuousClock()
    let database = store.directory.appendingPathComponent("record.sqlite").path
    let incremental: Set<String> = [
        "add event", "edit event", "log maintenance", "skip occurrence", "update component",
        "add attachment", "link attachment", "update rule", "delete event",
    ]
    func size(_ path: String) -> Int64 {
        (try? FileManager.default.attributesOfItem(atPath: path)[.size] as? NSNumber)?.int64Value ?? 0
    }
    func measure(_ label: String, _ action: () throws -> Void) throws {
        try store.queue.inDatabase { try $0.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)") }
        let before = size(database)
        let duration = try clock.measure(action)
        let wal = size(database + "-wal")
        print("Write benchmark | \(label) | \(duration) | DB +\(size(database) - before) B | WAL \(wal) B")
        #expect(duration < .seconds(8), "Regression bound for \(label)")
        if incremental.contains(label) { #expect(wal < 512 * 1024, "WAL bound for \(label)") }
    }

    let event = sampleEvent(&ids, title: "Water meter reading", subject: .property)
    try measure("add event") { try store.logEvent(event) }
    var edited = event
    edited.title = "Water meter reading corrected"
    try measure("edit event") { try store.updateEvent(edited) }
    let maintenanceID = ids.next()
    try measure("log maintenance") {
        try store.logMaintenance(ruleID: rules[0].id, draft: .init(occurredOn: .day(today)), id: maintenanceID, now: now)
    }
    let skipID = ids.next()
    try measure("skip occurrence") {
        try store.skipOccurrence(ruleID: rules[1].id, on: today, note: nil, id: skipID, now: now)
    }
    var component = components[0]
    component.notes = "Serial and filter checked"
    try measure("update component") { try store.updateComponent(component) }
    let attachment = AsKeptCore.Attachment(id: ids.next(), sha256: digest, byteSize: Int64(payload.count),
                                           mediaType: "application/pdf", filename: "new-invoice.pdf",
                                           createdAt: now, updatedAt: now)
    try measure("add attachment") { _ = try store.attachFile(bytes: payload, attachment: attachment, now: now) }
    let link = AttachmentLink(id: ids.next(), target: .component(component.id))
    try measure("link attachment") { try store.linkAttachment(attachment.id, link: link, now: now) }
    var rule = rules[0]
    rule.instructions = "Check both supply filters."
    try measure("update rule") { try store.updateRule(rule) }
    try measure("delete event") { try store.deleteEvent(event.id) }
    try measure("rebuild search") { try store.rebuildSearchIndex() }
    let final = try store.snapshot()
    #expect(final.events.contains { $0.id == skipID && $0.kind == .EventKind.skipped })
    #expect(final.attachments.contains { $0.id == attachment.id && $0.links == [link] })
    try measure("import snapshot") { try store.importSnapshot(snapshot) }
    #expect(try store.snapshot() == SnapshotReader.canonical(snapshot))

    // The transfer timings include a separate 8 MiB blob and real validation, extraction, and installation.
    _ = try store.attachFile(bytes: Data(repeating: 42, count: 8 * 1024 * 1024), attachment: attachment, now: now)
    let expected = try store.snapshot()
    let workspace = try ArchiveWorkspace()
    let copy = workspace.url.appendingPathComponent("large.askept")
    let restored = try TestLibrary.make("long-lived-restored")
    let exportTime = try clock.measure {
        try store.withCopySource { snapshot, _, blob in
            try AsKeptArchive.export(snapshot: snapshot, exportedAt: now, to: copy, blob: blob)
        }
    }
    let restoreTime = try clock.measure {
        let incoming = try AsKeptArchive.read(from: copy)
        #expect(incoming.fullyUnderstood)
        try restored.install(incoming.snapshot, destination: .newRecord) { staged in
            for file in incoming.blobs.values {
                _ = try BlobStore.ingest(recordDirectory: staged, source: file, now: now)
            }
        }
    }
    let openTime = try clock.measure {
        let reopened = try restored.open(property.id).snapshot()
        #expect(reopened == expected)
    }
    print("Transfer benchmark | \(size(copy.path)) B | export \(exportTime) | restore \(restoreTime) | cold open and read \(openTime)")
}
