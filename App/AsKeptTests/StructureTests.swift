import AsKeptCore
import AsKeptFixtures
import AsKeptStore
@testable import AsKept
import Foundation
import Testing

@MainActor
@Test func aPropertySurvivesReopeningTheLibrary() async throws {
    let root = try temporaryRoot("reopen")
    let environment = try makeEnvironment(root: root)
    let library = LibraryScreenModel(environment: environment)
    var draft = PropertyDraft()
    draft.name = "Brīvības nams"
    draft.timeZone = "Europe/Riga"
    draft.currencyCode = "eur"
    draft.countryCode = "lv"
    draft.builtYear = "2023"
    let id = try await library.create(draft)

    let store = try environment.library.open(id)
    let property = PropertyScreenModel(store: store, identifiers: environment.identifiers, clock: environment.clock)
    await property.load()
    try await property.addSpace(name: "Kitchen", kind: "room")
    try await property.addSpace(name: "Terrace", kind: "outdoor")
    try await property.addSystem(name: "Water")
    try await property.addSystem(name: "Electrical")
    var component = ComponentDraft(name: "Dishwasher")
    component.spaceIDs = property.spaces.map(\.id)
    component.systemIDs = property.systems.map(\.id)
    component.specs = [SpecDraft(id: property.newID(), label: "Place settings", value: "14")]
    let componentID = try await property.addComponent(component)
    property.stop()

    let reopenedEnvironment = try makeEnvironment(root: root, start: 500)
    let reopenedLibrary = LibraryScreenModel(environment: reopenedEnvironment)
    await reopenedLibrary.reload()
    #expect(reopenedLibrary.records.map(\.name) == ["Brīvības nams"])
    reopenedLibrary.selectedID = id
    let reopenedStore = try #require(try await reopenedLibrary.openSelected())
    let reopened = PropertyScreenModel(
        store: reopenedStore,
        identifiers: reopenedEnvironment.identifiers,
        clock: reopenedEnvironment.clock
    )
    await reopened.load()
    let saved = try #require(reopened.components.first { $0.id == componentID })
    #expect(saved.spaceIDs.count == 2)
    #expect(saved.systemIDs.count == 2)
    #expect(saved.specs.map(\.label) == ["Place settings"])
    #expect(reopened.snapshot?.property.currencyCode == "EUR")
    #expect(reopened.snapshot?.property.countryCode == "LV")
    reopened.stop()
}

@MainActor
@Test func deletionPreviewCountsHistoryAndChildren() async throws {
    let opened = try await openSample("deletion-preview")
    let hrv = try #require(opened.property.components.first { $0.name == "HRV unit" })
    let filters = try #require(opened.property.components.first { $0.name == "HRV filters" })
    #expect(opened.property.componentDeletion(hrv.id).childCount == 1)
    #expect(opened.property.componentDeletion(filters.id).eventCount == 3)
    #expect(opened.property.componentDeletion(filters.id).isBlockedByChildren == false)
    let bathroom = try #require(opened.property.spaces.first { $0.name == "Upper bathroom" })
    #expect(opened.property.spaceDeletion(bathroom.id) == DeletionPreview(childCount: 0, eventCount: 0, ruleCount: 0, warrantyCount: 0))
    opened.property.stop()
}

@MainActor
@Test func retiringKeepsHistory() async throws {
    let opened = try await openSample("retire")
    let windows = try #require(opened.property.components.first { $0.name == "Windows" })
    let before = opened.property.snapshot?.events.count
    try await opened.property.retire(windows.id)
    let after = try #require(opened.property.components.first { $0.id == windows.id })
    #expect(after.status.rawValue == "retired")
    #expect(opened.property.snapshot?.events.count == (before ?? 0) + 1)
    let removed = opened.property.snapshot?.events.filter { $0.kind.rawValue == "removed" && $0.subject == .component(windows.id) }
    #expect(removed?.count == 1)
    opened.property.stop()
}

@MainActor
@Test func aYearOnlyEventIsLabelledAsAYear() async throws {
    let opened = try await openSample("timeline")
    var draft = EventDraft(kind: "observation", title: "Painted the hall", precision: .year, year: "2023", currency: "EUR")
    try await opened.property.logEvent(draft)
    let years = opened.property.timeline()
    let year = try #require(years.first { $0.year == 2023 })
    let undated = try #require(year.months.first { $0.undatedWithinYear })
    let painted = try #require(undated.entries.first { $0.event.title == "Painted the hall" })
    #expect(painted.label == "2023")
    #expect(painted.label.contains("January") == false)
    let windows = opened.property.snapshot?.events.first { $0.title == "Windows installed" }
    let windowsEntry = year.months.flatMap(\.entries).first { $0.event.id == windows?.id }
    #expect(windowsEntry?.label == "2023")

    draft.title = "Painted the hall again"
    draft.precision = .month
    draft.month = "5"
    try await opened.property.updateEvent(painted.event.id, draft: draft)
    let updated = opened.property.timeline().flatMap(\.months).flatMap(\.entries).first { $0.event.id == painted.event.id }
    #expect(updated?.label == "May 2023")

    #expect(throws: FormError.cost) { try EventEntry.cost(EventDraft(costMinor: "12.5", currency: "EUR")) }
    #expect(try EventEntry.cost(EventDraft(costMinor: "18600", currency: "eur"))?.minorUnits == 18600)
    #expect(try EventEntry.cost(EventDraft(costMinor: "", currency: "EUR")) == nil)

    try await opened.property.deleteEvent(painted.event.id)
    let gone = opened.property.snapshot?.events.contains { $0.id == painted.event.id }
    #expect(gone == false)
    opened.property.stop()
}

@Test func phrasingCoversEveryPhaseAndEachDatePrecision() {
    for phase in [RuleStatus.Phase.upcoming, .dueSoon, .due, .overdue, .notScheduled, .unsupported] {
        let one = MaintenancePhrasing.phase(phase, count: 1)
        let many = MaintenancePhrasing.phase(phase, count: 3)
        #expect(one != many)
        #expect(one.contains("1"))
    }
    #expect(MaintenancePhrasing.skipped("Winterize outdoor water") == "Winterize outdoor water was skipped. It was not done.")
    #expect(MaintenancePhrasing.lastDone(.year(2023)) == "Last recorded in 2023.")
    #expect(MaintenancePhrasing.lastDone(.month(year: 2024, month: 3)) == "Last done March 2024.")
    #expect(MaintenancePhrasing.lastDone(.day(CivilDate(year: 2024, month: 10, day: 20)!)) == "Last done 20 October 2024.")
}

@Test func aLateSkipAdvancesFromTheScheduledDate() throws {
    let schedule = Schedule.completion(every: Schedule.Interval(count: 12, unit: .month), start: nil)
    let done = PartialDate.day(CivilDate(year: 2026, month: 1, day: 15)!)
    let today = CivilDate(year: 2027, month: 7, day: 1)!
    let status = ScheduleEngine.status(schedule: schedule, leadDays: 14, resolutions: [Resolution(date: done, outcome: .done)], today: today)
    let scheduled = try #require(status.pending).opens
    let after = ScheduleEngine.status(
        schedule: schedule,
        leadDays: 14,
        resolutions: [Resolution(date: done, outcome: .done), Resolution(date: .day(scheduled), outcome: .skipped)],
        today: today
    )
    #expect(after.lastDone == done)
    #expect(after.pending?.opens == scheduled.adding(months: 12))
}

@Test func remindersMatchThePlannerAndStayOffWhenDisabled() {
    var ids = SequentialIDGenerator(start: 4)
    let record = ids.next()
    let rule = ids.next()
    let date = CivilDate(year: 2027, month: 1, day: 15)!
    let planned = [
        PlannedNotification(
            identifier: "\(record.rawValue)/\(rule.rawValue)/due/\(date.isoText)",
            recordID: record,
            ruleID: rule,
            date: date,
            kind: .due,
            sentence: "Filters are due on \(date.isoText)."
        )
    ]
    let on = ReminderSync.requests(from: planned, enabled: true, hour: 9, minute: 0)
    #expect(on.count == planned.count)
    #expect(on[0].identifier.hasPrefix(record.rawValue + "/"))
    #expect(on[0].year == 2027 && on[0].month == 1 && on[0].day == 15 && on[0].hour == 9)
    #expect(ReminderSync.requests(from: planned, enabled: false, hour: 9, minute: 0).isEmpty)
}

@MainActor
@Test func loggingAndSkippingMoveTheDemoWithoutARestart() async throws {
    let opened = try await openSample("maintenance")
    let snapshot = try #require(opened.property.snapshot)
    let today = try #require(opened.property.today())
    let smoke = try #require(snapshot.maintenanceRules.first { $0.title == "Test smoke detectors" })
    let winter = try #require(snapshot.maintenanceRules.first { $0.title == "Winterize outdoor water" })
    let before = try #require(await opened.property.summaryForToday())
    #expect(before.needsAttention.contains { $0.ruleID == smoke.id })
    let lastDone = MaintenancePreview.status(rule: winter, snapshot: snapshot, today: today).lastDone
    let next = MaintenancePreview.afterSkipping(rule: winter, snapshot: snapshot, today: today)
    #expect(next != nil)
    try await opened.property.logMaintenance(ruleID: smoke.id, on: .day(today), title: nil)
    try await opened.property.skip(ruleID: winter.id, today: today)
    let after = try #require(await opened.property.summaryForToday())
    #expect(after.needsAttention.contains { $0.ruleID == smoke.id } == false)
    #expect(after.needsAttention.contains { $0.ruleID == winter.id } == false)
    let winterStatus = MaintenancePreview.status(rule: winter, snapshot: try #require(opened.property.snapshot), today: today)
    #expect(winterStatus.lastDone == lastDone)
    let logged = opened.property.snapshot?.events.contains { $0.ruleID == smoke.id && $0.occurredOn == .day(today) }
    #expect(logged == true)
    let skipped = opened.property.timeline().flatMap(\.months).flatMap(\.entries).contains { $0.event.kind.rawValue == "skipped" && $0.event.ruleID == winter.id }
    #expect(skipped)
    opened.property.stop()
}

@MainActor
@Test func aRejectedPropertyIsNotCreated() async throws {
    let environment = try makeEnvironment(root: try temporaryRoot("reject"))
    let library = LibraryScreenModel(environment: environment)
    var draft = PropertyDraft()
    draft.name = "House"
    draft.currencyCode = "euros"
    await #expect(throws: FormError.currency) {
        try await library.create(draft)
    }
    await library.reload()
    #expect(library.records.isEmpty)
}

private struct Opened {
    var property: PropertyScreenModel
}

@MainActor
private func openSample(_ name: String) async throws -> Opened {
    let environment = try makeEnvironment(root: try temporaryRoot(name))
    let library = LibraryScreenModel(environment: environment)
    let id = try await library.loadSample()
    let store = try #require(try await library.openSelected())
    #expect(store.directory.lastPathComponent == id.rawValue)
    let property = PropertyScreenModel(store: store, identifiers: environment.identifiers, clock: environment.clock)
    await property.load()
    return Opened(property: property)
}

@MainActor
private func makeEnvironment(root: URL, start: UInt64 = 1_000_000) throws -> AppEnvironment {
    AppEnvironment(
        library: try RecordLibrary(root: root),
        clock: FixedClock(Instant(isoText: "2026-11-01T10:00:00.000Z")!),
        identifiers: SequentialIDGenerator(start: start),
        allowsSampleInSettings: true
    )
}

private func temporaryRoot(_ name: String) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("askept-app-\(name)", isDirectory: true)
    if FileManager.default.fileExists(atPath: root.path) {
        try FileManager.default.removeItem(at: root)
    }
    return root
}
