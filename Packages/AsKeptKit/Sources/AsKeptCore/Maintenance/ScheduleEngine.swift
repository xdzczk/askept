/// One scheduled instance of a rule.
///
/// A completion-anchored or calendar-anchored occurrence is a single day, so
/// `opens` and `closes` are equal. A seasonal occurrence is the window.
public struct Occurrence: Hashable, Sendable {
    public var opens: CivilDate
    public var closes: CivilDate

    public init(opens: CivilDate, closes: CivilDate) {
        self.opens = opens
        self.closes = closes
    }
}

/// The latest occurrence that a resolution has closed, and the outcome that closed it.
public struct ResolvedOccurrence: Hashable, Sendable {
    public var occurrence: Occurrence
    public var outcome: Outcome

    public init(occurrence: Occurrence, outcome: Outcome) {
        self.occurrence = occurrence
        self.outcome = outcome
    }
}

/// A future day on which a rule changes phase.
public struct PhaseTransition: Hashable, Sendable {
    public enum Kind: String, Hashable, Sendable {
        case dueSoon
        case due
    }

    public var date: CivilDate
    public var kind: Kind

    public init(date: CivilDate, kind: Kind) {
        self.date = date
        self.kind = kind
    }
}

/// The whole result of one evaluation. Nothing here is stored on the rule.
public struct RuleStatus: Hashable, Sendable {
    public enum Phase: String, Hashable, Sendable {
        case upcoming
        case dueSoon
        case due
        case overdue
        case notScheduled
        case unsupported
    }

    public var phase: Phase
    public var pending: Occurrence?
    /// The latest occurrence that no longer asks for attention, with the outcome that decided it.
    /// For a completion-anchored schedule this is the last grid date resolved after the anchor,
    /// or the anchoring completion itself when nothing after the anchor has resolved a date.
    public var lastResolved: ResolvedOccurrence?
    /// The recorded date of the latest `done`. Precision is kept. Skips never change it.
    public var lastDone: PartialDate?
    /// True only when the occurrence whose acceptance period contains `today` was resolved with outcome `done`.
    /// A skip never makes this true. Completion-anchored occurrences contain only their own day.
    public var currentOccurrenceIsDone: Bool
    /// Phase changes strictly after the `today` that was evaluated: entering due soon, then becoming due.
    public var transitions: [PhaseTransition]

    public init(
        phase: Phase,
        pending: Occurrence?,
        lastResolved: ResolvedOccurrence?,
        lastDone: PartialDate?,
        currentOccurrenceIsDone: Bool,
        transitions: [PhaseTransition]
    ) {
        self.phase = phase
        self.pending = pending
        self.lastResolved = lastResolved
        self.lastDone = lastDone
        self.currentOccurrenceIsDone = currentOccurrenceIsDone
        self.transitions = transitions
    }
}

/// Pure schedule evaluation. It keeps no state between calls.
public enum ScheduleEngine {
    public static func status(
        schedule: Schedule,
        leadDays: Int,
        resolutions: [Resolution],
        today: CivilDate
    ) -> RuleStatus {
        switch schedule {
        case .unsupported:
            return unevaluated(.unsupported)
        case .completion(let every, let start):
            return completionStatus(every: every, start: start, leadDays: leadDays, resolutions: resolutions, today: today)
        case .calendar(let every, let start, let earlyDays):
            return fixedStatus(
                leadDays: cappedLead(leadDays, earlyDays: earlyDays),
                resolutions: resolutions,
                today: today,
                earlyDays: earlyDays,
                pointOccurrence: true,
                occurrence: { index in
                    guard let opens = advance(start, by: every, times: index) else { return nil }
                    return Occurrence(opens: opens, closes: opens)
                }
            )
        case .seasonal(let window, let start, let earlyDays):
            guard let firstYear = firstClosingYear(start: start, from: window.from, to: window.to) else {
                return unevaluated(.unsupported)
            }
            return fixedStatus(
                leadDays: cappedLead(leadDays, earlyDays: earlyDays),
                resolutions: resolutions,
                today: today,
                earlyDays: earlyDays,
                pointOccurrence: false,
                occurrence: { index in
                    windowOccurrence(closingIn: firstYear + index, from: window.from, to: window.to)
                }
            )
        }
    }

    private static func completionStatus(
        every: Schedule.Interval,
        start: CivilDate?,
        leadDays: Int,
        resolutions: [Resolution],
        today: CivilDate
    ) -> RuleStatus {
        let anchor = latestDone(resolutions)
        let origin: CompletionOrigin
        if let anchor {
            origin = .anchor(anchor.computationalDate)
        } else if let start {
            origin = .start(start)
        } else {
            return unevaluated(.notScheduled)
        }

        let skips = ordered(resolutions).filter { resolution in
            guard resolution.outcome != .done else { return false }
            if case .anchor(let date) = origin {
                return resolution.computationalDate > date
            }
            return true
        }

        var pendingIndex = 1
        var lastSkip: (index: Int, outcome: Outcome)?
        for skip in skips {
            let due = latestOnOrBefore(skip.computationalDate, origin: origin, every: every)
            let resolved = max(pendingIndex, due)
            guard origin.date(index: resolved, every: every) != nil else {
                return unevaluated(.unsupported)
            }
            pendingIndex = resolved + 1
            lastSkip = (resolved, skip.outcome)
        }

        guard let pendingDate = origin.date(index: pendingIndex, every: every) else {
            return unevaluated(.unsupported)
        }
        let pending = Occurrence(opens: pendingDate, closes: pendingDate)

        let lastResolved: ResolvedOccurrence?
        if let lastSkip, let date = origin.date(index: lastSkip.index, every: every) {
            lastResolved = ResolvedOccurrence(
                occurrence: Occurrence(opens: date, closes: date),
                outcome: lastSkip.outcome
            )
        } else if let anchor {
            let date = anchor.computationalDate
            lastResolved = ResolvedOccurrence(
                occurrence: Occurrence(opens: date, closes: date),
                outcome: .done
            )
        } else {
            lastResolved = nil
        }

        let lead = max(0, leadDays)
        let current = lastResolved?.outcome == .done
            && lastResolved?.occurrence.opens == today
            && lastResolved?.occurrence.closes == today
        return RuleStatus(
            phase: phase(of: pending, leadDays: lead, today: today),
            pending: pending,
            lastResolved: lastResolved,
            lastDone: anchor?.date,
            currentOccurrenceIsDone: current,
            transitions: transitions(opens: pending.opens, leadDays: lead, today: today)
        )
    }

    private static func fixedStatus(
        leadDays: Int,
        resolutions: [Resolution],
        today: CivilDate,
        earlyDays: Int,
        pointOccurrence: Bool,
        occurrence: (Int) -> Occurrence?
    ) -> RuleStatus {
        guard occurrence(0) != nil else { return unevaluated(.unsupported) }

        var outcomes: [Int: Outcome] = [:]
        for resolution in resolutions {
            guard let index = acceptanceIndex(
                containing: resolution.computationalDate,
                earlyDays: earlyDays,
                occurrence: occurrence
            ) else {
                continue
            }
            outcomes[index] = combine(outcomes[index], resolution.outcome)
        }

        let pendingIndex = (outcomes.keys.max() ?? -1) + 1
        guard let pendingRaw = occurrence(pendingIndex) else { return unevaluated(.unsupported) }
        let pending = pointOccurrence
            ? Occurrence(opens: pendingRaw.opens, closes: pendingRaw.opens)
            : pendingRaw

        let lastResolved: ResolvedOccurrence?
        if let latest = outcomes.keys.max(), let raw = occurrence(latest), let outcome = outcomes[latest] {
            let shown = pointOccurrence ? Occurrence(opens: raw.opens, closes: raw.opens) : raw
            lastResolved = ResolvedOccurrence(occurrence: shown, outcome: outcome)
        } else {
            lastResolved = nil
        }

        let todayIndex = acceptanceIndex(containing: today, earlyDays: earlyDays, occurrence: occurrence)
        let current = todayIndex.flatMap { outcomes[$0] } == .done
        return RuleStatus(
            phase: phase(of: pending, leadDays: leadDays, today: today),
            pending: pending,
            lastResolved: lastResolved,
            lastDone: latestDone(resolutions)?.date,
            currentOccurrenceIsDone: current,
            transitions: transitions(opens: pending.opens, leadDays: leadDays, today: today)
        )
    }

    private enum CompletionOrigin {
        case anchor(CivilDate)
        case start(CivilDate)

        func date(index: Int, every: Schedule.Interval) -> CivilDate? {
            let times: Int
            switch self {
            case .anchor:
                times = index
            case .start:
                times = index - 1
            }
            guard times >= 0 else { return nil }
            let origin: CivilDate
            switch self {
            case .anchor(let date), .start(let date):
                origin = date
            }
            return advance(origin, by: every, times: times)
        }
    }

    private static func latestOnOrBefore(
        _ date: CivilDate,
        origin: CompletionOrigin,
        every: Schedule.Interval
    ) -> Int {
        var index = 1
        var latest = 0
        while let gridDate = origin.date(index: index, every: every) {
            if gridDate <= date {
                latest = index
                index += 1
            } else {
                break
            }
        }
        return latest
    }

    private static func acceptanceIndex(
        containing date: CivilDate,
        earlyDays: Int,
        occurrence: (Int) -> Occurrence?
    ) -> Int? {
        func boundary(_ index: Int) -> CivilDate? {
            guard let opens = occurrence(index)?.opens else { return nil }
            return opens.adding(days: -earlyDays)
        }
        guard occurrence(0) != nil else { return nil }
        if let first = boundary(0), date < first {
            return nil
        }
        var low = 0
        var high = 1
        while let start = boundary(high), start <= date {
            if high > 4_000_000 { break }
            let next = high * 2
            if next <= high { break }
            high = next
        }
        while low + 1 < high {
            let mid = low + (high - low) / 2
            if let start = boundary(mid), start <= date {
                low = mid
            } else {
                high = mid
            }
        }
        return low
    }

    private static func firstClosingYear(start: CivilDate, from: MonthDay, to: MonthDay) -> Int? {
        let year = max(start.year, 1)
        for offset in 0..<4 {
            let candidate = year + offset
            if let window = windowOccurrence(closingIn: candidate, from: from, to: to),
               window.closes >= start {
                return candidate
            }
        }
        return nil
    }

    private static func windowOccurrence(closingIn year: Int, from: MonthDay, to: MonthDay) -> Occurrence? {
        if from <= to {
            guard let opens = CivilDate(year: year, month: from.month, day: from.day),
                  let closes = CivilDate(year: year, month: to.month, day: to.day) else {
                return nil
            }
            return Occurrence(opens: opens, closes: closes)
        }
        guard year > 1,
              let opens = CivilDate(year: year - 1, month: from.month, day: from.day),
              let closes = CivilDate(year: year, month: to.month, day: to.day) else {
            return nil
        }
        return Occurrence(opens: opens, closes: closes)
    }

    private static func advance(_ date: CivilDate, by interval: Schedule.Interval, times: Int) -> CivilDate? {
        if times == 0 { return date }
        guard times > 0 else { return nil }
        let (steps, overflow) = interval.count.multipliedReportingOverflow(by: times)
        guard !overflow else { return nil }
        switch interval.unit {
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

    private static func latestDone(_ resolutions: [Resolution]) -> Resolution? {
        resolutions.filter { $0.outcome == .done }.max { lhs, rhs in
            if lhs.computationalDate != rhs.computationalDate {
                return lhs.computationalDate < rhs.computationalDate
            }
            return lhs.date.timelineKey < rhs.date.timelineKey
        }
    }

    private static func ordered(_ resolutions: [Resolution]) -> [Resolution] {
        resolutions.sorted { lhs, rhs in
            if lhs.computationalDate != rhs.computationalDate {
                return lhs.computationalDate < rhs.computationalDate
            }
            if lhs.outcome != rhs.outcome {
                return rank(lhs.outcome) < rank(rhs.outcome)
            }
            return lhs.date.timelineKey < rhs.date.timelineKey
        }
    }

    private static func rank(_ outcome: Outcome) -> Int {
        switch outcome {
        case .done: return 0
        case .skipped: return 1
        case .unrecognised: return 2
        }
    }

    private static func combine(_ current: Outcome?, _ next: Outcome) -> Outcome {
        if current == .done || next == .done { return .done }
        if current == .skipped || next == .skipped { return .skipped }
        return next
    }

    private static func cappedLead(_ leadDays: Int, earlyDays: Int) -> Int {
        min(max(0, leadDays), earlyDays)
    }

    private static func phase(of pending: Occurrence, leadDays: Int, today: CivilDate) -> RuleStatus.Phase {
        let lead = max(0, leadDays)
        if let leadStart = pending.opens.adding(days: -lead) {
            if today < leadStart { return .upcoming }
            if today < pending.opens { return .dueSoon }
        } else if today < pending.opens {
            return .dueSoon
        }
        if today <= pending.closes { return .due }
        return .overdue
    }

    private static func transitions(opens: CivilDate, leadDays: Int, today: CivilDate) -> [PhaseTransition] {
        let lead = max(0, leadDays)
        var result: [PhaseTransition] = []
        if let soon = opens.adding(days: -lead), soon < opens, soon > today {
            result.append(PhaseTransition(date: soon, kind: .dueSoon))
        }
        if opens > today {
            result.append(PhaseTransition(date: opens, kind: .due))
        }
        return result
    }

    private static func unevaluated(_ phase: RuleStatus.Phase) -> RuleStatus {
        RuleStatus(
            phase: phase,
            pending: nil,
            lastResolved: nil,
            lastDone: nil,
            currentOccurrenceIsDone: false,
            transitions: []
        )
    }
}
