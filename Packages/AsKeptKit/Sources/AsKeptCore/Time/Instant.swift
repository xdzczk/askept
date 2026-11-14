import Foundation

/// An absolute instant: milliseconds since 1970-01-01 00:00:00 UTC.
///
/// The text form is `YYYY-MM-DDTHH:MM:SS.sssZ`, always UTC and always this
/// width. Only instants whose UTC date falls in 0001-01-01...9999-12-31 can
/// be represented, because that is the range of the text form.
public struct Instant: Hashable, Sendable, Comparable {
    public let millisecondsSinceUnixEpoch: Int64

    public init?(millisecondsSinceUnixEpoch: Int64) {
        let seconds = IntegerArithmetic.floorDiv(millisecondsSinceUnixEpoch, 1000)
        let day = IntegerArithmetic.floorDiv(seconds, 86_400)
        guard let dayNumber = Int(exactly: day), CivilDate(dayNumber: dayNumber) != nil else {
            return nil
        }
        self.millisecondsSinceUnixEpoch = millisecondsSinceUnixEpoch
    }

    public init?(isoText: String) {
        let characters = Array(isoText)
        guard characters.count == 24 else { return nil }
        let separators: [(Int, Character)] = [
            (4, "-"), (7, "-"), (10, "T"), (13, ":"), (16, ":"), (19, "."), (23, "Z"),
        ]
        guard separators.allSatisfy({ characters[$0.0] == $0.1 }) else { return nil }
        guard let year = DecimalText.parse(String(characters[0..<4])),
              let month = DecimalText.parse(String(characters[5..<7])),
              let day = DecimalText.parse(String(characters[8..<10])),
              let hour = DecimalText.parse(String(characters[11..<13])),
              let minute = DecimalText.parse(String(characters[14..<16])),
              let second = DecimalText.parse(String(characters[17..<19])),
              let millis = DecimalText.parse(String(characters[20..<23])),
              let date = CivilDate(year: year, month: month, day: day),
              (0...23).contains(hour),
              (0...59).contains(minute),
              (0...59).contains(second) else {
            return nil
        }
        self.millisecondsSinceUnixEpoch =
            Int64(date.dayNumber) * 86_400_000
            + Int64(hour) * 3_600_000
            + Int64(minute) * 60_000
            + Int64(second) * 1000
            + Int64(millis)
    }

    public var isoText: String {
        let day = IntegerArithmetic.floorDiv(millisecondsSinceUnixEpoch, 86_400_000)
        let millisecondOfDay = IntegerArithmetic.floorMod(millisecondsSinceUnixEpoch, 86_400_000)
        let date = CivilDate(dayNumber: Int(day))!
        let hour = millisecondOfDay / 3_600_000
        let minute = (millisecondOfDay % 3_600_000) / 60_000
        let second = (millisecondOfDay % 60_000) / 1000
        let millis = millisecondOfDay % 1000
        return date.isoText
            + "T"
            + DecimalText.pad(Int(hour), width: 2)
            + ":"
            + DecimalText.pad(Int(minute), width: 2)
            + ":"
            + DecimalText.pad(Int(second), width: 2)
            + "."
            + DecimalText.pad(Int(millis), width: 3)
            + "Z"
    }

    /// The civil date of this instant in the named IANA time zone.
    ///
    /// The zone is the caller's. This reads neither the device zone nor the device clock.
    /// Nil if the identifier is unknown or the local date is outside 0001-01-01...9999-12-31.
    public func civilDate(inTimeZone identifier: String) -> CivilDate? {
        guard let timeZone = TimeZone(identifier: identifier) else { return nil }
        let seconds = IntegerArithmetic.floorDiv(millisecondsSinceUnixEpoch, 1000)
        let utc = Date(timeIntervalSince1970: TimeInterval(seconds))
        let offset = timeZone.secondsFromGMT(for: utc)
        let localSeconds = seconds + Int64(offset)
        let day = IntegerArithmetic.floorDiv(localSeconds, 86_400)
        guard let dayNumber = Int(exactly: day) else { return nil }
        return CivilDate(dayNumber: dayNumber)
    }

    public static func < (lhs: Instant, rhs: Instant) -> Bool {
        lhs.millisecondsSinceUnixEpoch < rhs.millisecondsSinceUnixEpoch
    }
}

extension Instant: Codable {
    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(isoText)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let instant = Instant(isoText: text) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not an instant: \(text)"
            )
        }
        self = instant
    }
}
