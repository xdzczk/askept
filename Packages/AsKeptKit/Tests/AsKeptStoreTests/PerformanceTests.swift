import AsKeptCore
@testable import AsKeptStore
import Foundation
import Testing

@Test func aLargeRecordOpensAndSummarisesWithinTheBound() throws {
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
    let today = try #require(CivilDate(isoText: "2026-11-01"))
    let elapsed = try ContinuousClock().measure {
        try store.importSnapshot(snapshot)
        _ = try store.nowSummary(today: today)
    }
    #expect(try store.snapshot().events.count == 5_000)
    #expect(try store.snapshot().attachments.count == 2_000)
    _ = try BlobStore.ingest(recordDirectory: store.directory, bytes: payload, now: now)
    let summary = try store.nowSummary(today: today)
    #expect(summary.isHeld == false)
    #expect(elapsed < .seconds(30))
}
