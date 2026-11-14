import AsKeptCore
import Testing

/// Deterministic histories. Expected dates come from comparing two evaluations, not from literals.
struct ScheduleInvariantTests {
    @Test func generatedHistories() {
        var random = LCG(0xA5CE_2026)
        for iteration in 0..<40 {
            checkCompletion(iteration: iteration, random: &random)
            checkFixed(iteration: iteration, random: &random, seasonal: false)
            checkFixed(iteration: iteration, random: &random, seasonal: true)
        }
    }

    private func checkCompletion(iteration: Int, random: inout LCG) {
        let count = 1 + random.next(12)
        let unit: Schedule.Interval.Unit = random.next(2) == 0 ? .month : .year
        let every = Schedule.Interval(count: count, unit: unit)
        let start = random.next(2) == 0 ? CivilDate(year: 2019, month: 3, day: 1) : nil
        let schedule = Schedule.completion(every: every, start: start)
        let resolutions = randomResolutions(count: random.next(7), random: &random)
        let today = randomDate(from: 2020, span: 8, random: &random)
        let lead = random.next(40) - 5
        let label = "completion \(iteration)"

        let status = evaluate(schedule, lead, resolutions, today)
        #expect(evaluate(schedule, lead, resolutions, today) == status, "\(label) stable")
        for _ in 0..<4 {
            let shuffled = shuffled(resolutions, random: &random)
            #expect(evaluate(schedule, lead, shuffled, today) == status, "\(label) order")
        }

        if let pending = status.pending?.opens {
            if let done = status.lastDone {
                #expect(onGrid(pending, origin: done.earliest, every: every, minimum: 1), "\(label) grid")
            } else if let start {
                #expect(onGrid(pending, origin: start, every: every, minimum: 0), "\(label) start grid")
            }
        }

        let withoutSkips = resolutions.filter { $0.outcome == .done }
        let stripped = evaluate(schedule, lead, withoutSkips, today)
        if let old = status.pending?.opens {
            let new = stripped.pending?.opens
            #expect(new != nil, "\(label) still scheduled")
            if let new {
                #expect(new <= old, "\(label) skips only postpone")
            }
        }

        if let latest = resolutions.map(\.computationalDate).max(),
           let later = latest.adding(days: 400) {
            let withDone = resolutions + [Resolution(date: .day(later), outcome: .done)]
            let after = evaluate(schedule, lead, withDone, today)
            #expect(after.pending?.opens == advanced(later, every: every, times: 1), "\(label) later done")
            #expect(after.lastDone == PartialDate.day(later), "\(label) later lastDone")
        }

        if status.lastDone != nil {
            let anchor = status.lastDone!.earliest
            let noLaterSkip = resolutions.filter { resolution in
                resolution.outcome == .done || resolution.computationalDate <= anchor
            }
            let quiet = evaluate(schedule, lead, noLaterSkip, today)
            #expect(
                quiet.pending?.opens == advanced(anchor, every: every, times: 1),
                "\(label) one interval"
            )
        }

        let extraDate = randomDate(from: 2018, span: 16, random: &random)
        for outcome in [Outcome.skipped, .unrecognised] {
            let added = resolutions + [Resolution(date: .day(extraDate), outcome: outcome)]
            let after = evaluate(schedule, lead, added, today)
            #expect(after.lastDone == status.lastDone, "\(label) skip lastDone")
            if let old = status.pending?.opens, let new = after.pending?.opens {
                #expect(new >= old, "\(label) skip not earlier")
            } else {
                #expect(status.pending == nil, "\(label) had no pending")
                #expect(after.pending == nil, "\(label) still unscheduled")
            }
        }
    }

    private func checkFixed(iteration: Int, random: inout LCG, seasonal: Bool) {
        let schedule: Schedule
        let early: Int
        if seasonal {
            let from = MonthDay(month: 1 + random.next(12), day: 1 + random.next(28))!
            let to = MonthDay(month: 1 + random.next(12), day: 1 + random.next(28))!
            let gap = Schedule.seasonalGapDays(from: from, to: to)
            early = random.next(gap)
            let start = randomDate(from: 2020, span: 4, random: &random)
            schedule = .seasonal(window: Schedule.SeasonalWindow(from: from, to: to), start: start, earlyDays: early)
        } else {
            let count = 1 + random.next(6)
            let unit: Schedule.Interval.Unit = [.month, .year, .week][random.next(3)]
            let every = Schedule.Interval(count: count, unit: unit)
            early = random.next(Schedule.minimumGapDays(every: every)!)
            let start = CivilDate(year: 2020, month: 1 + random.next(12), day: 1 + random.next(28))!
            schedule = .calendar(every: every, start: start, earlyDays: early)
        }
        let resolutions = randomResolutions(count: random.next(7), random: &random)
        let today = randomDate(from: 2021, span: 8, random: &random)
        let lead = random.next(80) - 5
        let label = "\(seasonal ? "seasonal" : "calendar") \(iteration)"
        let status = evaluate(schedule, lead, resolutions, today)
        #expect(evaluate(schedule, lead, resolutions, today) == status, "\(label) stable")
        for _ in 0..<4 {
            #expect(evaluate(schedule, lead, shuffled(resolutions, random: &random), today) == status, "\(label) order")
        }

        let extra = Resolution(date: .day(randomDate(from: 2019, span: 12, random: &random)), outcome: [.done, .skipped, .unrecognised][random.next(3)])
        let added = evaluate(schedule, lead, resolutions + [extra], today)
        if let old = status.pending?.opens, let new = added.pending?.opens {
            #expect(new >= old, "\(label) not earlier")
        }
        if extra.outcome != .done {
            #expect(added.lastDone == status.lastDone, "\(label) evidence")
        }

        for replacement in [Outcome.skipped, .unrecognised] {
            let replaced = resolutions.map { resolution in
                resolution.outcome == .done
                    ? Resolution(date: resolution.date, outcome: replacement)
                    : resolution
            }
            let after = evaluate(schedule, lead, replaced, today)
            #expect(after.phase == status.phase, "\(label) replaced phase")
            #expect(after.pending == status.pending, "\(label) replaced pending")
            #expect(after.lastDone == nil, "\(label) replaced evidence")
        }

        guard let pending = status.pending else { return }
        guard let nextOpens = nextOpening(after: pending.opens, schedule: schedule) else { return }
        guard let nextAccept = nextOpens.adding(days: -early) else { return }
        #expect(pending.opens < nextAccept, "\(label) early window")
        let onTheDay = resolutions + [Resolution(date: .day(pending.opens), outcome: .done)]
        let resolved = evaluate(schedule, lead, onTheDay, today)
        #expect(resolved.pending?.opens == nextOpens, "\(label) does not skip a cycle")
    }

    private func nextOpening(after pending: CivilDate, schedule: Schedule) -> CivilDate? {
        switch schedule {
        case .calendar(let every, let start, _):
            var times = 1
            while times < 400 {
                guard let date = advanced(start, every: every, times: times) else { return nil }
                if date > pending { return date }
                times += 1
            }
            return nil
        case .seasonal:
            return pending.adding(years: 1)
        default:
            return nil
        }
    }

    private func onGrid(_ date: CivilDate, origin: CivilDate, every: Schedule.Interval, minimum: Int) -> Bool {
        var times = minimum
        while times < 400 {
            guard let grid = advanced(origin, every: every, times: times) else { return false }
            if grid == date { return true }
            if grid > date { return false }
            times += 1
        }
        return false
    }

    private func advanced(_ date: CivilDate, every: Schedule.Interval, times: Int) -> CivilDate? {
        let (steps, overflow) = every.count.multipliedReportingOverflow(by: times)
        guard !overflow else { return nil }
        switch every.unit {
        case .day:
            return date.adding(days: steps)
        case .week:
            let (days, dayOverflow) = steps.multipliedReportingOverflow(by: 7)
            guard !dayOverflow else { return nil }
            return date.adding(days: days)
        case .month:
            return date.adding(months: steps)
        case .year:
            return date.adding(years: steps)
        }
    }

    private func evaluate(
        _ schedule: Schedule,
        _ lead: Int,
        _ resolutions: [Resolution],
        _ today: CivilDate
    ) -> RuleStatus {
        ScheduleEngine.status(schedule: schedule, leadDays: lead, resolutions: resolutions, today: today)
    }

    private func randomResolutions(count: Int, random: inout LCG) -> [Resolution] {
        (0..<count).map { _ in
            let outcomes: [Outcome] = [.done, .skipped, .unrecognised]
            let date = randomDate(from: 2018, span: 14, random: &random)
            return Resolution(date: .day(date), outcome: outcomes[random.next(outcomes.count)])
        }
    }

    private func randomDate(from year: Int, span: Int, random: inout LCG) -> CivilDate {
        CivilDate(year: year + random.next(span), month: 1 + random.next(12), day: 1 + random.next(28))!
    }

    private func shuffled(_ resolutions: [Resolution], random: inout LCG) -> [Resolution] {
        var copy = resolutions
        var index = copy.count - 1
        while index > 0 {
            copy.swapAt(index, random.next(index + 1))
            index -= 1
        }
        return copy
    }
}

private struct LCG {
    var state: UInt64

    init(_ seed: UInt64) {
        state = seed == 0 ? 1 : seed
    }

    mutating func next(_ bound: Int) -> Int {
        state = state &* 6364136223846793005 &+ 1442695040888963407
        return Int(state % UInt64(bound))
    }
}
