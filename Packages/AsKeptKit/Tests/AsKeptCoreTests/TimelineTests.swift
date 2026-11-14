import AsKeptCore
import Testing

@Test func timelineLabelsKeepTheRecordedPrecision() {
    #expect(Timeline.label(.year(2023)) == "2023")
    #expect(Timeline.label(.month(year: 2023, month: 5)) == "May 2023")
    #expect(Timeline.label(.day(CivilDate(year: 2023, month: 5, day: 17)!)) == "17 May 2023")
    #expect(Timeline.label(.year(2023)).contains("January") == false)
}

@Test func timelineGroupsMixedPrecisionNewestFirst() {
    let events = [
        sample("2023", created: "2024-01-01T00:00:00.000Z", id: 1, title: "year"),
        sample("2023-05", created: "2024-01-02T00:00:00.000Z", id: 2, title: "month"),
        sample("2023-05-17", created: "2024-01-03T00:00:00.000Z", id: 3, title: "seventeenth"),
        sample("2023-05-02", created: "2024-01-04T00:00:00.000Z", id: 4, title: "second"),
        sample("2024-01-01", created: "2024-02-01T00:00:00.000Z", id: 5, title: "next year"),
    ]
    let years = Timeline.group(events)
    #expect(years.map(\.year) == [2024, 2023])
    let year = years[1]
    #expect(year.months.map(\.heading) == ["May 2023", Timeline.undatedWithinYear])
    #expect(year.months[0].entries.map(\.event.title) == ["seventeenth", "second", "month"])
    #expect(year.months[0].entries.map(\.label) == ["17 May 2023", "2 May 2023", "May 2023"])
    #expect(year.months[1].undatedWithinYear)
    #expect(year.months[1].entries.map(\.label) == ["2023"])
}

@Test func equalDatesBreakTiesByCreationThenIdentifier() {
    let earlier = sample("2024-06-01", created: "2024-06-02T00:00:00.000Z", id: 9, title: "earlier")
    let laterLow = sample("2024-06-01", created: "2024-06-03T00:00:00.000Z", id: 2, title: "later-low")
    let laterHigh = sample("2024-06-01", created: "2024-06-03T00:00:00.000Z", id: 8, title: "later-high")
    let titles = Timeline.group([earlier, laterLow, laterHigh])[0].months[0].entries.map(\.event.title)
    #expect(titles == ["later-high", "later-low", "earlier"])
}

private func sample(_ date: String, created: String, id: UInt64, title: String) -> Event {
    let now = Instant(isoText: created)!
    var generator = SequentialIDGenerator(start: id)
    return Event(
        id: generator.next(),
        kind: .EventKind.observation,
        title: title,
        occurredOn: PartialDate(isoText: date)!,
        subject: .property,
        createdAt: now,
        updatedAt: now
    )
}
