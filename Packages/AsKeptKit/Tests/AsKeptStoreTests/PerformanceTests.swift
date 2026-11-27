import AsKeptCore
@testable import AsKeptStore
import Foundation
import Testing

@Test func aLargeRecordKeepsFiveCommonOperationsWithinTheirRegressionBounds() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("large")
    let property = sampleProperty(&ids, name: "Large house")
    let store = try library.create(property)
    let component = sampleComponent(&ids, name: "Boiler")
    let rule = sampleRule(&ids, title: "Service the boiler", subject: .component(component.id))
    let now = fixedNow()
    var events: [Event] = []
    events.reserveCapacity(5_000)
    for index in 0..<5_000 {
        events.append(
            Event(
                id: ids.next(),
                kind: .EventKind.serviced,
                title: "Service \(index)",
                occurredOn: PartialDate.year(2020 + (index % 7)),
                subject: .component(component.id),
                createdAt: now,
                updatedAt: now,
                ruleID: index == 0 ? rule.id : nil
            )
        )
    }
    let payload = Data("manual".utf8)
    let hash = SHA256.hex(payload)
    var attachments: [AsKeptCore.Attachment] = []
    attachments.reserveCapacity(2_000)
    for index in 0..<2_000 {
        attachments.append(
            AsKeptCore.Attachment(
                id: ids.next(),
                sha256: hash,
                byteSize: Int64(payload.count),
                mediaType: "text/plain",
                filename: "manual-\(index).txt",
                createdAt: now,
                updatedAt: now,
                title: "Manual \(index)"
            )
        )
    }
    let snapshot = RecordSnapshot(
        property: property,
        components: [component],
        maintenanceRules: [rule],
        events: events,
        attachments: attachments
    )
    try store.importSnapshot(snapshot)
    _ = try BlobStore.ingest(recordDirectory: store.directory, bytes: payload, now: now)

    let today = try #require(CivilDate(isoText: "2026-11-01"))
    let clock = ContinuousClock()
    let openedStart = clock.now
    let reopened = try RecordStore(directory: store.directory)
    let read = try reopened.snapshot()
    let opened = openedStart.duration(to: clock.now)
    #expect(read.events.count == 5_000)
    #expect(read.attachments.count == 2_000)

    let summarised = try clock.measure {
        let summary = try reopened.nowSummary(today: today)
        #expect(!summary.isHeld)
        #expect(summary.needsAttention.count + summary.comingUp.count == 1)
    }
    let timeline = clock.measure {
        let page = Timeline.group(read.events, limit: 100)
        #expect(page.flatMap(\.months).flatMap(\.entries).count == 100)
    }
    let search = try clock.measure {
        let hits = try reopened.search("Service 499")
        #expect(hits.contains { $0.title == "Service 4999" })
    }
    let documents = clock.measure {
        // Metadata-only preparation equivalent to choosing a document kind in the library.
        let kinds = Set(read.attachments.map(\.kind))
        let rows = read.attachments.filter { $0.kind == .AttachmentKind.other }
        #expect(rows.count == 2_000)
        #expect(kinds.count == 1)
        #expect(rows.contains { $0.filename == "manual-0.txt" })
    }
    print("Large record: open \(opened), Now \(summarised), Timeline \(timeline), Search \(search), Documents \(documents)")
    #expect(opened < .seconds(10))
    #expect(summarised < .seconds(10))
    #expect(timeline < .seconds(3))
    #expect(search < .seconds(3))
    #expect(documents < .seconds(3))
}
