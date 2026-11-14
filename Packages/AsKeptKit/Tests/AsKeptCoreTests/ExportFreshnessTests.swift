import AsKeptCore
import Testing

@Test func aCopyReminderWaitsNinetyDays() throws {
    let created = try #require(CivilDate(isoText: "2026-01-01"))
    let before = try #require(created.adding(days: ExportFreshness.quietDays - 1))
    let onTheDay = try #require(created.adding(days: ExportFreshness.quietDays))
    #expect(ExportFreshness.needsACopyReminder(lastExport: nil, recordCreated: created, today: before) == false)
    #expect(ExportFreshness.needsACopyReminder(lastExport: nil, recordCreated: created, today: onTheDay))
    #expect(ExportFreshness.needsACopyReminder(lastExport: onTheDay, recordCreated: created, today: onTheDay) == false)
    let afterAFreshCopy = try #require(onTheDay.adding(days: ExportFreshness.quietDays))
    #expect(ExportFreshness.needsACopyReminder(lastExport: onTheDay, recordCreated: created, today: afterAFreshCopy))
}
