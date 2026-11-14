import CoreFoundation
import Foundation

/// A maintenance schedule, or the original JSON of a schedule this version will not evaluate.
///
/// A known schedule is validated as it is read. An unknown type, or a known type
/// that breaks a validation rule, is kept as the original text and is never
/// edited into another shape. Extra keys on a schedule that does validate are
/// not part of the meaning this version understands, and encoding omits them.
public enum Schedule: Hashable, Sendable {
    case completion(every: Interval, start: CivilDate?)
    case calendar(every: Interval, start: CivilDate, earlyDays: Int)
    case seasonal(window: SeasonalWindow, start: CivilDate, earlyDays: Int)
    case unsupported(jsonText: String)

    public struct Interval: Hashable, Sendable {
        public var count: Int
        public var unit: Unit

        public init(count: Int, unit: Unit) {
            self.count = count
            self.unit = unit
        }

        public enum Unit: String, Hashable, Sendable {
            case day
            case week
            case month
            case year
        }
    }

    public struct SeasonalWindow: Hashable, Sendable {
        public var from: MonthDay
        public var to: MonthDay

        public init(from: MonthDay, to: MonthDay) {
            self.from = from
            self.to = to
        }
    }

    public init(jsonText: String) {
        if let schedule = Self.parse(jsonText) {
            self = schedule
        } else {
            self = .unsupported(jsonText: jsonText)
        }
    }

    /// Canonical JSON for a known schedule, or the original text for an unsupported one.
    public var jsonText: String {
        switch self {
        case .unsupported(let jsonText):
            return jsonText
        case .completion(let every, let start):
            var text = "{\"type\":\"interval\",\"every\":\(every.jsonText),\"anchor\":\"completion\""
            if let start {
                text += ",\"start\":\"\(start.isoText)\""
            }
            text += "}"
            return text
        case .calendar(let every, let start, let earlyDays):
            return "{\"type\":\"interval\",\"every\":\(every.jsonText),\"anchor\":\"calendar\",\"start\":\"\(start.isoText)\",\"early_days\":\(earlyDays)}"
        case .seasonal(let window, let start, let earlyDays):
            return "{\"type\":\"seasonal\",\"window\":{\"from\":\"\(window.from.isoText)\",\"to\":\"\(window.to.isoText)\"},\"start\":\"\(start.isoText)\",\"early_days\":\(earlyDays)}"
        }
    }

    /// Days from `to` to the next `from`, counted in a year that has no 29 February.
    ///
    /// `early_days` must be strictly smaller than this gap.
    public static func seasonalGapDays(from: MonthDay, to: MonthDay) -> Int {
        let close = CivilDate(year: 2021, month: to.month, day: to.day)!
        let openThisYear = CivilDate(year: 2021, month: from.month, day: from.day)!
        let nextOpen: CivilDate
        if openThisYear > close {
            nextOpen = openThisYear
        } else {
            nextOpen = CivilDate(year: 2022, month: from.month, day: from.day)!
        }
        return nextOpen.dayNumber - close.dayNumber
    }

    /// Editor preset: one tenth of the cycle, rounded down. Not part of the format.
    ///
    /// A week is 7 days, a month is 30, and a year is 365. The result is a legal
    /// `early_days` for this interval. Nil only when the cycle itself overflows.
    public static func suggestedEarlyDays(every: Interval) -> Int? {
        let cycle: Int
        switch every.unit {
        case .day:
            cycle = every.count
        case .week:
            let (days, overflow) = every.count.multipliedReportingOverflow(by: 7)
            guard !overflow else { return nil }
            cycle = days
        case .month:
            let (days, overflow) = every.count.multipliedReportingOverflow(by: 30)
            guard !overflow else { return nil }
            cycle = days
        case .year:
            let (days, overflow) = every.count.multipliedReportingOverflow(by: 365)
            guard !overflow else { return nil }
            cycle = days
        }
        guard cycle >= 0 else { return nil }
        return cycle / 10
    }

    /// Editor preset for a seasonal rule: 36 days, or less when the gap is shorter.
    public static func suggestedEarlyDays(window: SeasonalWindow) -> Int {
        let gap = seasonalGapDays(from: window.from, to: window.to)
        return min(36, gap - 1)
    }

    /// The shortest gap the format allows between occurrences. `early_days` must be strictly smaller.
    public static func minimumGapDays(every: Interval) -> Int? {
        guard every.count >= 1 else { return nil }
        let factor: Int
        switch every.unit {
        case .day: factor = 1
        case .week: factor = 7
        case .month: factor = 28
        case .year: factor = 365
        }
        let (gap, overflow) = every.count.multipliedReportingOverflow(by: factor)
        guard !overflow, gap >= 1 else { return nil }
        return gap
    }

    private static func parse(_ jsonText: String) -> Schedule? {
        guard let data = jsonText.data(using: .utf8),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let type = object["type"] as? String else {
            return nil
        }
        switch type {
        case "interval":
            return parseInterval(object)
        case "seasonal":
            return parseSeasonal(object)
        default:
            return nil
        }
    }

    private static func parseInterval(_ object: [String: Any]) -> Schedule? {
        guard let everyObject = object["every"] as? [String: Any],
              let count = exactInteger(everyObject["count"]),
              count >= 1,
              let unitName = everyObject["unit"] as? String,
              let unit = Interval.Unit(rawValue: unitName),
              let anchor = object["anchor"] as? String else {
            return nil
        }
        let every = Interval(count: count, unit: unit)
        let start = civilDateField(object, key: "start")
        let early = intField(object, key: "early_days")
        switch anchor {
        case "completion":
            guard case .absent = early, case .value(let startDate) = startOptional(start) else {
                return nil
            }
            return .completion(every: every, start: startDate)
        case "calendar":
            guard case .value(let days) = early,
                  days >= 0,
                  case .value(let startDate?) = start,
                  let gap = minimumGapDays(every: every),
                  days < gap else {
                return nil
            }
            return .calendar(every: every, start: startDate, earlyDays: days)
        default:
            return nil
        }
    }

    private static func parseSeasonal(_ object: [String: Any]) -> Schedule? {
        guard let windowObject = object["window"] as? [String: Any],
              let fromText = windowObject["from"] as? String,
              let toText = windowObject["to"] as? String,
              let from = MonthDay(isoText: fromText),
              let to = MonthDay(isoText: toText),
              case .value(let start?) = civilDateField(object, key: "start"),
              case .value(let days) = intField(object, key: "early_days"),
              days >= 0 else {
            return nil
        }
        let gap = seasonalGapDays(from: from, to: to)
        guard days < gap else { return nil }
        return .seasonal(
            window: SeasonalWindow(from: from, to: to),
            start: start,
            earlyDays: days
        )
    }

    /// Completion may omit `start`. A present but unreadable `start` is invalid.
    private static func startOptional(_ field: JSONField<CivilDate?>) -> JSONField<CivilDate?> {
        switch field {
        case .absent:
            return .value(nil)
        case .invalid:
            return .invalid
        case .value(let date):
            return .value(date)
        }
    }

    private enum JSONField<Value> {
        case absent
        case invalid
        case value(Value)
    }

    private static func civilDateField(_ object: [String: Any], key: String) -> JSONField<CivilDate?> {
        guard let raw = object[key] else { return .absent }
        guard let text = raw as? String, let date = CivilDate(isoText: text) else { return .invalid }
        return .value(date)
    }

    private static func intField(_ object: [String: Any], key: String) -> JSONField<Int> {
        guard let raw = object[key] else { return .absent }
        guard let value = exactInteger(raw) else { return .invalid }
        return .value(value)
    }

    private static func exactInteger(_ value: Any?) -> Int? {
        guard let value, !isJSONBoolean(value), let number = value as? NSNumber else { return nil }
        let int64 = number.int64Value
        if number.doubleValue != Double(int64) { return nil }
        return Int(exactly: int64)
    }

    /// JSON `true` and `false` must not read as the integers 1 and 0.
    /// Those booleans are NSNumber values, and `is Bool` is also true for the integers 0 and 1.
    private static func isJSONBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return type(of: value) == Bool.self }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }
}

extension Schedule.Interval {
    fileprivate var jsonText: String {
        "{\"count\":\(count),\"unit\":\"\(unit.rawValue)\"}"
    }
}
