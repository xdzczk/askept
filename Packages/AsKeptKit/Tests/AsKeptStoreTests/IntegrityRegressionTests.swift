import AsKeptCore
@testable import AsKeptStore
import Foundation
import Testing

@Test func journalAndDocumentWritesMatchTheSnapshotPathAndKeepLinks() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("incremental-equivalence")
    let reference = try TestLibrary.make("snapshot-equivalence")
    let property = sampleProperty(&ids)
    let event = sampleEvent(&ids, title: "Old title", subject: .property)
    let data = Data("invoice".utf8)
    let now = fixedNow()
    let eventLink = AttachmentLink(id: ids.next(), target: .event(event.id))
    let document = AsKeptCore.Attachment(id: ids.next(), sha256: SHA256.hex(data), byteSize: Int64(data.count),
                                         mediaType: "application/pdf", filename: "invoice.pdf",
                                         createdAt: now, updatedAt: now, title: "Original document", links: [eventLink])
    let store = try library.create(property)
    try store.logEvent(event)
    _ = try store.attachFile(bytes: data, attachment: document, now: now)
    var edited = event
    edited.title = "Updated service"
    edited.notes = "Replacement filter"
    edited.occurredOn = .year(2021)
    try store.updateEvent(edited)
    let attachmentLink = AttachmentLink(id: ids.next(), target: .event(event.id))
    var other = document
    other.id = ids.next()
    other.title = "Second document"
    other.links = []
    _ = try store.attachFile(bytes: data, attachment: other, now: now)
    try store.linkAttachment(other.id, link: attachmentLink, now: now)
    other.links = [attachmentLink]
    let expected = RecordSnapshot(property: property, events: [edited], attachments: [document, other])
    let full = try reference.create(property)
    try full.importSnapshot(expected)
    #expect(try store.snapshot() == full.snapshot())
    for query in ["Updated", "Replacement", "Old", "Original", "Second"] {
        #expect(try store.search(query) == full.search(query))
    }
    #expect(throws: StoreError.self) { try store.logEvent(edited) }
    #expect(try store.snapshot() == full.snapshot())
}

@Test(arguments: [false, true])
func replacingEquipmentKeepsEvidenceAndPausesEveryOldRule(carry: Bool) throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("retired-rules-\(carry)")
    let store = try library.create(sampleProperty(&ids))
    let original = sampleComponent(&ids, name: "Original")
    let replacement = sampleComponent(&ids, name: "Replacement")
    try store.addComponent(original)
    let today = try #require(CivilDate(isoText: "2026-11-01"))
    let schedule = Schedule.completion(every: .init(count: 1, unit: .year), start: today).jsonText
    let rule = sampleRule(&ids, title: "Filter", subject: .component(original.id), schedule: schedule)
    let other = sampleRule(&ids, title: "Clean", subject: .component(original.id), schedule: schedule)
    try store.addRule(rule)
    try store.addRule(other)
    let evidence = sampleEvent(&ids, title: "Old work", subject: .component(original.id), rule: rule.id)
    try store.logEvent(evidence)
    let nextRule = ids.next()
    try store.replaceComponent(original.id, with: replacement, now: fixedNow(),
                               carriedRuleIDs: carry ? [rule.id: nextRule] : [:])
    let snapshot = try store.snapshot()
    #expect(snapshot.events == [evidence])
    #expect(snapshot.components.first { $0.id == original.id }?.replacedByID == replacement.id)
    #expect(snapshot.maintenanceRules.filter { $0.subject == .component(original.id) }.allSatisfy { !$0.isActive })
    #expect(try store.ruleStatus(rule.id, today: today).lastDone == evidence.occurredOn)
    #expect(try store.ruleStatus(rule.id, today: today).pending == nil)
    #expect(try store.notificationSources(at: fixedNow()).map(\.ruleID) == (carry ? [nextRule] : []))
    if carry { #expect(try store.ruleStatus(nextRule, today: today).lastDone == nil) }
    #expect(throws: StoreError.componentAlreadyRetired) {
        try store.replaceComponent(original.id, with: sampleComponent(&ids, name: "Second replacement"), now: fixedNow())
    }
    #expect(try store.snapshot() == snapshot)
}
