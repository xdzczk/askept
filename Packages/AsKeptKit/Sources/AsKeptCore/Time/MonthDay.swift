/// A month and day with no year, written `MM-DD`.
///
/// 29 February is rejected, along with every other day that does not occur
/// in every year. A leap day belongs on a `CivilDate`, which has a year.
public struct MonthDay: Hashable, Sendable, Comparable {
    public let month: Int
    public let day: Int

    public init?(month: Int, day: Int) {
        guard (1...12).contains(month) else { return nil }
        let length = [0, 31, 28, 31, 30, 31, 30, 31, 31, 30, 31, 30, 31][month]
        guard (1...length).contains(day) else { return nil }
        self.month = month
        self.day = day
    }

    public init?(isoText: String) {
        let characters = Array(isoText)
        guard characters.count == 5, characters[2] == "-" else { return nil }
        guard let month = DecimalText.parse(String(characters[0..<2])),
              let day = DecimalText.parse(String(characters[3..<5])) else {
            return nil
        }
        self.init(month: month, day: day)
    }

    public var isoText: String {
        "\(DecimalText.pad(month, width: 2))-\(DecimalText.pad(day, width: 2))"
    }

    public static func < (lhs: MonthDay, rhs: MonthDay) -> Bool {
        if lhs.month != rhs.month { return lhs.month < rhs.month }
        return lhs.day < rhs.day
    }
}

extension MonthDay: Codable {
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isoText)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let value = MonthDay(isoText: text) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not a month-day: \(text)"
            )
        }
        self = value
    }
}
