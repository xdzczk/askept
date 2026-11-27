import AsKeptCore
import Foundation

enum MaintenancePhrasing {
    static func phase(_ phase: RuleStatus.Phase, count: Int) -> String {
        let count = max(count, 0)
        switch phase {
        case .upcoming:
            return count == 1 ? String(localized: "1 thing is coming up.") : String(localized: "\(count) things are coming up.")
        case .dueSoon:
            return count == 1 ? String(localized: "1 thing is due soon.") : String(localized: "\(count) things are due soon.")
        case .due:
            return count == 1 ? String(localized: "1 thing is due.") : String(localized: "\(count) things are due.")
        case .overdue:
            return count == 1 ? String(localized: "1 thing is overdue.") : String(localized: "\(count) things are overdue.")
        case .notScheduled:
            return count == 1 ? String(localized: "1 thing is not scheduled.") : String(localized: "\(count) things are not scheduled.")
        case .unsupported:
            return count == 1 ? String(localized: "1 rule cannot be evaluated.") : String(localized: "\(count) rules cannot be evaluated.")
        }
    }

    static func status(_ phase: RuleStatus.Phase, occurrence: Occurrence?) -> String {
        guard let occurrence else {
            if phase == .unsupported { return String(localized: "This schedule needs a newer version of AsKept.") }
            return String(localized: "No due date yet.")
        }
        let date = RecordDate.label(.day(occurrence.opens))
        if occurrence.opens != occurrence.closes {
            let end = RecordDate.label(.day(occurrence.closes))
            if phase == .overdue { return String(localized: "Window ended \(end)") }
            return String(localized: "Window: \(date) to \(end)")
        }
        if phase == .overdue { return String(localized: "Overdue since \(date)") }
        if phase == .due { return String(localized: "Due today") }
        return String(localized: "Due \(date)")
    }

    static func skipped(_ title: String) -> String {
        String(localized: "\(title) was skipped. It was not done.")
    }

    static func lastDone(_ date: PartialDate) -> String {
        switch date {
        case .year:
            return String(localized: "Last recorded in \(RecordDate.label(date)).")
        case .month, .day:
            return String(localized: "Last done \(RecordDate.label(date)).")
        }
    }

    static func nextDue(_ date: CivilDate) -> String {
        String(localized: "Next due \(RecordDate.label(.day(date))).")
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
    static func requests(from planned: [PlannedNotification], enabled: Bool, hour: Int, minute: Int,
                         titles: [String: String] = [:]) -> [ReminderRequest] {
        guard enabled else { return [] }
        let hour = min(max(hour, 0), 23)
        let minute = min(max(minute, 0), 59)
        return planned.map { item in
            ReminderRequest(
                identifier: item.identifier,
                body: titles[item.identifier].map { notification(item, title: $0) } ?? item.sentence,
                year: item.date.year,
                month: item.date.month,
                day: item.date.day,
                hour: hour,
                minute: minute
            )
        }
    }

    private static func notification(_ item: PlannedNotification, title: String) -> String {
        let date = RecordDate.label(.day(item.date))
        switch item.kind {
        case .dueSoon:
            return String(localized: "\(title) is due soon, on \(date).")
        case .due:
            return String(localized: "\(title) is due on \(date).")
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
    var start = PartialDateDraft()
    var earlyDays = ""
    var leadDays = "14"
    var lastDone = PartialDateDraft()
    var instructions = ""
    var contactID: EntityID?
    var isActive = true
    var windowFrom = "10-01"
    var windowTo = "11-15"

    init(subject: SubjectRef = .property, today: CivilDate? = nil) {
        self.subject = subject
        start = PartialDateDraft(today.map(PartialDate.day))
    }

    init?(_ rule: MaintenanceRule) {
        self.init(subject: rule.subject)
        title = rule.title
        kind = rule.eventKind.rawValue
        leadDays = String(rule.leadDays)
        instructions = rule.instructions ?? ""
        contactID = rule.contactID
        isActive = rule.isActive
        switch Schedule(jsonText: rule.schedule) {
        case .completion(let interval, let date):
            count = String(interval.count)
            unit = interval.unit
            start = PartialDateDraft(date.map(PartialDate.day))
        case .calendar(let interval, let date, let early):
            form = .calendar
            count = String(interval.count)
            unit = interval.unit
            start = PartialDateDraft(.day(date))
            earlyDays = String(early)
        case .seasonal(let window, let date, let early):
            form = .seasonal
            windowFrom = window.from.isoText
            windowTo = window.to.isoText
            start = PartialDateDraft(.day(date))
            earlyDays = String(early)
        case .unsupported:
            return nil
        }
    }

    func preview(today: CivilDate, pastEvents: [Event]) throws -> RuleStatus {
        var history = pastEvents.compactMap { event in
            Outcome.forLinkedEvent(kind: event.kind.rawValue).map { Resolution(date: event.occurredOn, outcome: $0) }
        }
        if let done = try lastDone.optionalDate() { history.append(Resolution(date: done, outcome: .done)) }
        return ScheduleEngine.status(schedule: try schedule(), leadDays: try lead(), resolutions: history, today: today)
    }

    var reminderLimit: Int? {
        do {
            switch try schedule() {
            case .calendar(_, _, let early), .seasonal(_, _, let early): return early
            default: return nil
            }
        } catch { return nil }
    }

    func schedule() throws -> Schedule {
        switch form {
        case .completion:
            let every = try interval()
            return .completion(every: every, start: try startDay())
        case .calendar:
            let every = try interval()
            guard let start = try startDay() else { throw FormError.date }
            let early = try early(for: every)
            return .calendar(every: every, start: start, earlyDays: early)
        case .seasonal:
            guard let from = MonthDay(isoText: windowFrom), let to = MonthDay(isoText: windowTo) else {
                throw FormError.date
            }
            guard let start = try startDay() else { throw FormError.date }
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

    private func interval() throws -> Schedule.Interval {
        guard let count = Int(count), Schedule.minimumGapDays(every: .init(count: count, unit: unit)) != nil else { throw FormError.interval }
        return Schedule.Interval(count: count, unit: unit)
    }

    private func early(for every: Schedule.Interval) throws -> Int {
        let text = earlyDays.trimmingCharacters(in: .whitespacesAndNewlines)
        let early: Int
        if text.isEmpty {
            guard let suggested = Schedule.suggestedEarlyDays(every: every) else { throw FormError.interval }
            early = suggested
        } else {
            guard let value = Int(text), value >= 0 else { throw FormError.earlyWindow }
            early = value
        }
        guard let gap = Schedule.minimumGapDays(every: every), early < gap else { throw FormError.earlyWindow }
        return early
    }

    private func seasonalEarly(_ window: Schedule.SeasonalWindow) throws -> Int {
        let text = earlyDays.trimmingCharacters(in: .whitespacesAndNewlines)
        let early = text.isEmpty ? Schedule.suggestedEarlyDays(window: window) : (Int(text) ?? -1)
        let gap = Schedule.seasonalGapDays(from: window.from, to: window.to)
        guard early >= 0, early < gap else { throw FormError.earlyWindow }
        return early
    }

    private func startDay() throws -> CivilDate? {
        guard let date = try start.optionalDate() else { return nil }
        if case .day(let day) = date { return day }
        throw FormError.date
    }
}
