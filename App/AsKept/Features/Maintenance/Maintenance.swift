import AsKeptCore
import Foundation

/// What logging or skipping will do, computed before anything is saved.
enum MaintenancePreview {
    static func resolutions(for ruleID: EntityID, in snapshot: RecordSnapshot) -> [Resolution] {
        snapshot.events.compactMap { event in
            guard event.ruleID == ruleID, let outcome = Outcome.forLinkedEvent(kind: event.kind.rawValue) else {
                return nil
            }
            return Resolution(date: event.occurredOn, outcome: outcome)
        }
    }

    static func status(rule: MaintenanceRule, snapshot: RecordSnapshot, today: CivilDate) -> RuleStatus {
        ScheduleEngine.status(
            schedule: Schedule(jsonText: rule.schedule),
            leadDays: rule.leadDays,
            resolutions: resolutions(for: rule.id, in: snapshot),
            today: today
        )
    }

    /// The pending date after a `done` event on `date` is added. `today` stays the property's today.
    static func afterLogging(
        rule: MaintenanceRule,
        snapshot: RecordSnapshot,
        on date: PartialDate,
        today: CivilDate
    ) -> CivilDate? {
        var resolutions = resolutions(for: rule.id, in: snapshot)
        resolutions.append(Resolution(date: date, outcome: .done))
        return ScheduleEngine.status(
            schedule: Schedule(jsonText: rule.schedule),
            leadDays: rule.leadDays,
            resolutions: resolutions,
            today: today
        ).pending?.opens
    }

    /// The pending date after skipping the current occurrence on its scheduled date.
    /// Nil when there is nothing to skip.
    static func afterSkipping(rule: MaintenanceRule, snapshot: RecordSnapshot, today: CivilDate) -> CivilDate? {
        let current = status(rule: rule, snapshot: snapshot, today: today)
        guard current.phase != .notScheduled, current.phase != .unsupported, let pending = current.pending else {
            return nil
        }
        var resolutions = resolutions(for: rule.id, in: snapshot)
        resolutions.append(Resolution(date: .day(pending.opens), outcome: .skipped))
        return ScheduleEngine.status(
            schedule: Schedule(jsonText: rule.schedule),
            leadDays: rule.leadDays,
            resolutions: resolutions,
            today: today
        ).pending?.opens
    }

    static func canSkip(rule: MaintenanceRule, snapshot: RecordSnapshot, today: CivilDate) -> Bool {
        let current = status(rule: rule, snapshot: snapshot, today: today)
        return current.phase != .notScheduled && current.phase != .unsupported && current.pending != nil
    }
}

enum MaintenancePhrasing {
    static func phase(_ phase: RuleStatus.Phase, count: Int) -> String {
        let count = max(count, 0)
        switch phase {
        case .upcoming:
            return count == 1 ? "1 thing is coming up." : "\(count) things are coming up."
        case .dueSoon:
            return count == 1 ? "1 thing is due soon." : "\(count) things are due soon."
        case .due:
            return count == 1 ? "1 thing is due." : "\(count) things are due."
        case .overdue:
            return count == 1 ? "1 thing is overdue." : "\(count) things are overdue."
        case .notScheduled:
            return count == 1 ? "1 thing is not scheduled." : "\(count) things are not scheduled."
        case .unsupported:
            return count == 1 ? "1 rule cannot be evaluated." : "\(count) rules cannot be evaluated."
        }
    }

    static func skipped(_ title: String) -> String {
        "\(title) was skipped. It was not done."
    }

    static func lastDone(_ date: PartialDate) -> String {
        switch date {
        case .year:
            return "Last recorded in \(Timeline.label(date))."
        case .month, .day:
            return "Last done \(Timeline.label(date))."
        }
    }

    static func nextDue(_ date: CivilDate) -> String {
        "Next due \(Timeline.label(.day(date)))."
    }
}

/// A reminder the adapter will schedule. The identifier is the planner's, which begins with the record identifier.
struct ReminderRequest: Hashable, Sendable {
    var identifier: String
    var body: String
    var year: Int
    var month: Int
    var day: Int
    var hour: Int
    var minute: Int
}

enum ReminderSync {
    /// Exactly the planner's list when reminders are on, and nothing when they are off.
    static func requests(from planned: [PlannedNotification], enabled: Bool, hour: Int, minute: Int) -> [ReminderRequest] {
        guard enabled else { return [] }
        let hour = min(max(hour, 0), 23)
        let minute = min(max(minute, 0), 59)
        return planned.map { item in
            ReminderRequest(
                identifier: item.identifier,
                body: item.sentence,
                year: item.date.year,
                month: item.date.month,
                day: item.date.day,
                hour: hour,
                minute: minute
            )
        }
    }
}

enum ScheduleForm: String, CaseIterable, Hashable, Sendable {
    case completion
    case calendar
    case seasonal
}

struct RuleDraft: Hashable, Sendable {
    var title = ""
    var subject: SubjectRef = .property
    var kind = Vocabulary.EventKind.serviced.rawValue
    var form: ScheduleForm = .completion
    var count = "12"
    var unit: Schedule.Interval.Unit = .month
    var start = ""
    var earlyDays = ""
    var leadDays = "14"
    var lastDone = ""
    var lastDonePrecision: DatePrecision = .day
    var instructions = ""
    var windowFrom = "10-01"
    var windowTo = "11-15"

    static func preset(_ name: String) -> RuleDraft {
        var draft = RuleDraft()
        switch name {
        case "weekly":
            draft.count = "1"
            draft.unit = .week
            draft.form = .calendar
            draft.earlyDays = "0"
            draft.leadDays = "0"
        case "monthly":
            draft.count = "1"
            draft.unit = .month
            draft.form = .calendar
            draft.earlyDays = "3"
            draft.leadDays = "3"
        case "quarterly":
            draft.count = "3"
            draft.unit = .month
            draft.form = .calendar
            draft.earlyDays = "9"
            draft.leadDays = "9"
        case "six-month":
            draft.count = "6"
            draft.unit = .month
            draft.form = .calendar
            draft.earlyDays = "18"
            draft.leadDays = "14"
        case "yearly":
            draft.count = "1"
            draft.unit = .year
            draft.form = .calendar
            draft.earlyDays = "36"
            draft.leadDays = "14"
        case "24-month":
            draft.count = "24"
            draft.unit = .month
            draft.form = .calendar
            draft.earlyDays = "72"
            draft.leadDays = "14"
        case "seasonal":
            draft.form = .seasonal
            draft.earlyDays = "36"
            draft.leadDays = "14"
        default:
            break
        }
        return draft
    }

    func schedule() throws -> Schedule {
        switch form {
        case .completion:
            let every = try interval()
            return .completion(every: every, start: optionalDay(start))
        case .calendar:
            let every = try interval()
            guard let start = optionalDay(start) else { throw FormError.date }
            let early = try early(for: every)
            return .calendar(every: every, start: start, earlyDays: early)
        case .seasonal:
            guard let from = MonthDay(isoText: windowFrom), let to = MonthDay(isoText: windowTo) else {
                throw FormError.date
            }
            guard let start = optionalDay(start) else { throw FormError.date }
            let window = Schedule.SeasonalWindow(from: from, to: to)
            let early = try seasonalEarly(window)
            return .seasonal(window: window, start: start, earlyDays: early)
        }
    }

    func lead() throws -> Int {
        guard let lead = Int(leadDays), lead >= 0 else { throw FormError.lead }
        let schedule = try schedule()
        switch schedule {
        case .calendar(_, _, let early), .seasonal(_, _, let early):
            guard lead <= early else { throw FormError.lead }
        case .completion, .unsupported:
            break
        }
        return lead
    }

    func recordedLastDone() throws -> PartialDate? {
        let text = lastDone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        var entry = EventDraft(precision: lastDonePrecision)
        let parts = text.split(separator: "-").map(String.init)
        entry.year = parts.first ?? ""
        entry.month = parts.count > 1 ? parts[1] : ""
        entry.day = parts.count > 2 ? parts[2] : ""
        if lastDonePrecision == .year { entry.month = ""; entry.day = "" }
        if lastDonePrecision == .month { entry.day = "" }
        return try EventEntry.partialDate(entry)
    }

    private func interval() throws -> Schedule.Interval {
        guard let count = Int(count), count >= 1 else { throw FormError.date }
        return Schedule.Interval(count: count, unit: unit)
    }

    private func early(for every: Schedule.Interval) throws -> Int {
        let text = earlyDays.trimmingCharacters(in: .whitespacesAndNewlines)
        let early: Int
        if text.isEmpty {
            guard let suggested = Schedule.suggestedEarlyDays(every: every) else { throw FormError.date }
            early = suggested
        } else {
            guard let value = Int(text), value >= 0 else { throw FormError.date }
            early = value
        }
        guard let gap = Schedule.minimumGapDays(every: every), early < gap else { throw FormError.date }
        return early
    }

    private func seasonalEarly(_ window: Schedule.SeasonalWindow) throws -> Int {
        let text = earlyDays.trimmingCharacters(in: .whitespacesAndNewlines)
        let early = text.isEmpty ? Schedule.suggestedEarlyDays(window: window) : (Int(text) ?? -1)
        let gap = Schedule.seasonalGapDays(from: window.from, to: window.to)
        guard early >= 0, early < gap else { throw FormError.date }
        return early
    }

    private func optionalDay(_ text: String) -> CivilDate? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        return CivilDate(isoText: trimmed)
    }
}
