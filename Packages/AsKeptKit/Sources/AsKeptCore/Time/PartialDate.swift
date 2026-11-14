/// A date known to the year, the month, or the day.
///
/// The text form keeps that precision: `YYYY`, `YYYY-MM`, or `YYYY-MM-DD`.
/// A year or a month is not the first day of that period. `earliest` and
/// `latest` are separate values for arithmetic, and `timelineKey` is a
/// separate value for sorting. This type is intentionally not `Comparable`.
public enum PartialDate: Hashable, Sendable {
    case year(Int)
    case month(year: Int, month: Int)
    case day(CivilDate)

    public enum Precision: String, Sendable, Hashable {
        case year
        case month
        case day
    }

    /// Sort key `(year, month or 0, day or 0)`. Its order is the byte order of `isoText`.
    public struct TimelineKey: Hashable, Sendable, Comparable {
        public let year: Int
        public let month: Int
        public let day: Int

        public static func < (lhs: TimelineKey, rhs: TimelineKey) -> Bool {
            if lhs.year != rhs.year { return lhs.year < rhs.year }
            if lhs.month != rhs.month { return lhs.month < rhs.month }
            return lhs.day < rhs.day
        }
    }

    public init?(isoText: String) {
        switch isoText.count {
        case 4:
            guard let year = DecimalText.parse(isoText),
                  (CivilDate.minimumYear...CivilDate.maximumYear).contains(year) else {
                return nil
            }
            self = .year(year)
        case 7:
            let characters = Array(isoText)
            guard characters[4] == "-" else { return nil }
            guard let year = DecimalText.parse(String(characters[0..<4])),
                  let month = DecimalText.parse(String(characters[5..<7])),
                  (CivilDate.minimumYear...CivilDate.maximumYear).contains(year),
                  (1...12).contains(month) else {
                return nil
            }
            self = .month(year: year, month: month)
        case 10:
            guard let date = CivilDate(isoText: isoText) else { return nil }
            self = .day(date)
        default:
            return nil
        }
    }

    public var precision: Precision {
        switch self {
        case .year: .year
        case .month: .month
        case .day: .day
        }
    }

    public var isoText: String {
        switch self {
        case .year(let year):
            DecimalText.pad(year, width: 4)
        case .month(let year, let month):
            "\(DecimalText.pad(year, width: 4))-\(DecimalText.pad(month, width: 2))"
        case .day(let date):
            date.isoText
        }
    }

    /// The first civil day of the period. Arithmetic only; not the recorded date.
    public var earliest: CivilDate {
        switch self {
        case .year(let year):
            CivilDate(year: year, month: 1, day: 1)!
        case .month(let year, let month):
            CivilDate(year: year, month: month, day: 1)!
        case .day(let date):
            date
        }
    }

    /// The last civil day of the period. Arithmetic only; not the recorded date.
    public var latest: CivilDate {
        switch self {
        case .year(let year):
            return CivilDate(year: year, month: 12, day: 31)!
        case .month(let year, let month):
            let length = CivilDate.lengthOfMonth(year: year, month: month)!
            return CivilDate(year: year, month: month, day: length)!
        case .day(let date):
            return date
        }
    }

    public var timelineKey: TimelineKey {
        switch self {
        case .year(let year):
            TimelineKey(year: year, month: 0, day: 0)
        case .month(let year, let month):
            TimelineKey(year: year, month: month, day: 0)
        case .day(let date):
            TimelineKey(year: date.year, month: date.month, day: date.day)
        }
    }
}

extension PartialDate: Codable {
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isoText)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = PartialDate(isoText: text) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not a partial date: \(text)"
            )
        }
        self = value
    }
}
