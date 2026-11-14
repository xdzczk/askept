import AsKeptCore
import Testing

struct ScheduleExamples: Decodable {
    var cases: [ScheduleCase]
}

struct ScheduleCase: Decodable {
    var id: String
    var scheduleText: String
    var jsonText: String
    var leadDays: Int
    var resolutions: [ResolutionCase]
    var today: String
    var phase: String
    var pending: OccurrenceCase?
    var lastResolved: ResolvedCase?
    var lastDone: String?
    var currentOccurrenceIsDone: Bool
    var transitions: [TransitionCase]
}

struct ResolutionCase: Decodable {
    var date: String
    var outcome: String
}

struct OccurrenceCase: Decodable {
    var opens: String
    var closes: String
}

struct ResolvedCase: Decodable {
    var opens: String
    var closes: String
    var outcome: String
}

struct TransitionCase: Decodable {
    var date: String
    var kind: String
}

struct PresetFile: Decodable {
    struct Interval: Decodable {
        var count: Int
        var unit: String
        var earlyDays: Int
    }

    struct Seasonal: Decodable {
        var from: String
        var to: String
        var gapDays: Int
        var earlyDays: Int
    }

    var intervals: [Interval]
    var seasonal: [Seasonal]
}

struct OutcomeFile: Decodable {
    struct Mapping: Decodable {
        var kind: String
        var outcome: String?
    }

    var mappings: [Mapping]
}

struct ScheduleEngineTests {
    @Test func examplesMatchVectors() throws {
        let file = try SpecVectors.load("examples.json", from: "schedules", as: ScheduleExamples.self)
        for row in file.cases {
            let schedule = Schedule(jsonText: row.scheduleText)
            #expect(schedule.jsonText == row.jsonText, "\(row.id) json")
            #expect(Schedule(jsonText: schedule.jsonText).jsonText == row.jsonText, "\(row.id) idempotent")

            let resolutions = try row.resolutions.map { item in
                let date = try #require(PartialDate(isoText: item.date), "\(row.id) date")
                let outcome = try #require(Outcome(rawValue: item.outcome), "\(row.id) outcome")
                return Resolution(date: date, outcome: outcome)
            }
            let today = try #require(CivilDate(isoText: row.today), "\(row.id) today")
            let status = ScheduleEngine.status(
                schedule: schedule,
                leadDays: row.leadDays,
                resolutions: resolutions,
                today: today
            )
            #expect(status.phase.rawValue == row.phase, "\(row.id) phase")
            if let pending = row.pending {
                #expect(status.pending?.opens.isoText == pending.opens, "\(row.id) opens")
                #expect(status.pending?.closes.isoText == pending.closes, "\(row.id) closes")
            } else {
                #expect(status.pending == nil, "\(row.id) pending")
            }
            if let last = row.lastResolved {
                #expect(status.lastResolved?.occurrence.opens.isoText == last.opens, "\(row.id) resolved opens")
                #expect(status.lastResolved?.occurrence.closes.isoText == last.closes, "\(row.id) resolved closes")
                #expect(status.lastResolved?.outcome.rawValue == last.outcome, "\(row.id) resolved outcome")
            } else {
                #expect(status.lastResolved == nil, "\(row.id) lastResolved")
            }
            #expect(status.lastDone?.isoText == row.lastDone, "\(row.id) lastDone")
            #expect(status.currentOccurrenceIsDone == row.currentOccurrenceIsDone, "\(row.id) current")
            #expect(status.transitions.count == row.transitions.count, "\(row.id) transitions")
            for (index, transition) in row.transitions.enumerated() where index < status.transitions.count {
                #expect(status.transitions[index].date.isoText == transition.date, "\(row.id) transition \(index)")
                #expect(status.transitions[index].kind.rawValue == transition.kind, "\(row.id) kind \(index)")
            }
        }
    }

    @Test func earlyDayPresets() throws {
        let file = try SpecVectors.load("presets.json", from: "schedules", as: PresetFile.self)
        for row in file.intervals {
            let unit = try #require(Schedule.Interval.Unit(rawValue: row.unit))
            let suggested = Schedule.suggestedEarlyDays(every: Schedule.Interval(count: row.count, unit: unit))
            #expect(suggested == row.earlyDays, "\(row.count) \(row.unit)")
        }
        for row in file.seasonal {
            let from = try #require(MonthDay(isoText: row.from))
            let to = try #require(MonthDay(isoText: row.to))
            let window = Schedule.SeasonalWindow(from: from, to: to)
            #expect(Schedule.seasonalGapDays(from: from, to: to) == row.gapDays, "\(row.from)")
            #expect(Schedule.suggestedEarlyDays(window: window) == row.earlyDays, "\(row.from)")
        }
    }

    @Test func linkedEventOutcomes() throws {
        let file = try SpecVectors.load("outcomes.json", from: "schedules", as: OutcomeFile.self)
        for row in file.mappings {
            let outcome = Outcome.forLinkedEvent(kind: row.kind)
            #expect(outcome?.rawValue == row.outcome, "\(row.kind)")
            if row.outcome == "done" {
                #expect(Outcome.isWorkKind(row.kind), "\(row.kind)")
            } else {
                #expect(!Outcome.isWorkKind(row.kind), "\(row.kind)")
            }
        }
    }
}
