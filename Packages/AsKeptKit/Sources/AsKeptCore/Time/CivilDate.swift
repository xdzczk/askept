/// A calendar day in the proleptic Gregorian calendar, with no time zone.
///
/// The text form is `YYYY-MM-DD`. Representable years are 0001 through 9999.
/// `dayNumber` counts whole days since 1970-01-01, which is day 0.
public struct CivilDate: Hashable, Sendable, Comparable {
    public static let minimumYear = 1
    public static let maximumYear = 9999

    public let year: Int
    public let month: Int
    public let day: Int

    public init?(year: Int, month: Int, day: Int) {
        guard let length = Self.lengthOfMonth(year: year, month: month),
              (1...length).contains(day) else {
            return nil
        }
        self.year = year
        self.month = month
        self.day = day
    }

    public init?(dayNumber: Int) {
        let parts = GregorianDayNumber.components(dayNumber: dayNumber)
        guard let date = CivilDate(year: parts.year, month: parts.month, day: parts.day) else {
            return nil
        }
        guard date.dayNumber == dayNumber else { return nil }
        self = date
    }

    public init?(isoText: String) {
        let characters = Array(isoText)
        guard characters.count == 10, characters[4] == "-", characters[7] == "-" else {
            return nil
        }
        guard let year = DecimalText.parse(String(characters[0..<4])),
              let month = DecimalText.parse(String(characters[5..<7])),
              let day = DecimalText.parse(String(characters[8..<10])) else {
            return nil
        }
        self.init(year: year, month: month, day: day)
    }

    public var dayNumber: Int {
        GregorianDayNumber.dayNumber(year: year, month: month, day: day)
    }

    public var isoText: String {
        "\(DecimalText.pad(year, width: 4))-\(DecimalText.pad(month, width: 2))-\(DecimalText.pad(day, width: 2))"
    }

    /// The date `days` later, or nil if that day is outside 0001-01-01...9999-12-31.
    public func adding(days: Int) -> CivilDate? {
        let (sum, overflow) = dayNumber.addingReportingOverflow(days)
        guard !overflow else { return nil }
        return CivilDate(dayNumber: sum)
    }

    /// The date `months` later. The day is clamped to the last day of the target month.
    /// Nil if the result is outside 0001-01-01...9999-12-31.
    public func adding(months: Int) -> CivilDate? {
        let (index, overflow) = (year * 12 + (month - 1)).addingReportingOverflow(months)
        guard !overflow else { return nil }
        let newYear = IntegerArithmetic.floorDiv(index, 12)
        let newMonth = IntegerArithmetic.floorMod(index, 12) + 1
        guard let length = Self.lengthOfMonth(year: newYear, month: newMonth) else { return nil }
        return CivilDate(year: newYear, month: newMonth, day: min(day, length))
    }

    /// The date `years` later, which is twelve months per year and clamps the same way.
    public func adding(years: Int) -> CivilDate? {
        let (months, overflow) = years.multipliedReportingOverflow(by: 12)
        guard !overflow else { return nil }
        return adding(months: months)
    }

    public static func < (lhs: CivilDate, rhs: CivilDate) -> Bool {
        if lhs.year != rhs.year { return lhs.year < rhs.year }
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }

    static func lengthOfMonth(year: Int, month: Int) -> Int? {
        guard (minimumYear...maximumYear).contains(year), (1...12).contains(month) else {
            return nil
        }
        switch month {
        case 2:
            return isLeapYear(year) ? 29 : 28
        case 4, 6, 9, 11:
            return 30
        default:
            return 31
        }
    }

    private static func isLeapYear(_ year: Int) -> Bool {
        if year % 400 == 0 { return true }
        if year % 100 == 0 { return false }
        return year % 4 == 0
    }
}

extension CivilDate: Codable {
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isoText)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let date = CivilDate(isoText: text) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not a civil date: \(text)"
            )
        }
        self = date
    }
}
