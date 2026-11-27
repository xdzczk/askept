/// How history is listed. Labels keep the precision that was recorded.
public enum Timeline {
    public static let undatedWithinYear = "The date within the year was not recorded."

    public static let monthNames = [
        "January", "February", "March", "April", "May", "June",
        "July", "August", "September", "October", "November", "December",
    ]

    /// "17 May 2023", "May 2023", or "2023". Never a day or month that was not entered.
    public static func label(_ date: PartialDate) -> String {
        switch date {
        case .year(let year):
            return DecimalText.pad(year, width: 4)
        case .month(let year, let month):
            return "\(monthNames[month - 1]) \(DecimalText.pad(year, width: 4))"
        case .day(let date):
            return "\(date.day) \(monthNames[date.month - 1]) \(DecimalText.pad(date.year, width: 4))"
        }
    }

    /// Newest first. Year-only entries are the last group of their year.
    /// A month-only entry follows the dated entries of that month.
    public static func group(_ events: [Event], limit: Int? = nil) -> [Year] {
        let ordered = events.sorted { lhs, rhs in
            let left = lhs.occurredOn.timelineKey
            let right = rhs.occurredOn.timelineKey
            if left != right { return left > right }
            if lhs.createdAt != rhs.createdAt { return lhs.createdAt > rhs.createdAt }
            return lhs.id > rhs.id
        }
        var years: [Year] = []
        for event in ordered.prefix(max(0, limit ?? ordered.count)) {
            let key = event.occurredOn.timelineKey
            if years.last?.year != key.year {
                years.append(Year(year: key.year, months: []))
            }
            var year = years.removeLast()
            let undated = key.month == 0
            let heading = undated ? undatedWithinYear : "\(monthNames[key.month - 1]) \(DecimalText.pad(key.year, width: 4))"
            if year.months.last?.heading != heading {
                year.months.append(Month(heading: heading, undatedWithinYear: undated, entries: []))
            }
            var month = year.months.removeLast()
            month.entries.append(Entry(event: event, label: label(event.occurredOn)))
            year.months.append(month)
            years.append(year)
        }
        return years
    }

    public struct Entry: Hashable, Sendable {
        public var event: Event
        public var label: String

        public init(event: Event, label: String) {
            self.event = event
            self.label = label
        }
    }

    public struct Month: Hashable, Sendable {
        public var heading: String
        public var undatedWithinYear: Bool
        public var entries: [Entry]

        public init(heading: String, undatedWithinYear: Bool, entries: [Entry]) {
            self.heading = heading
            self.undatedWithinYear = undatedWithinYear
            self.entries = entries
        }
    }

    public struct Year: Hashable, Sendable {
        public var year: Int
        public var months: [Month]

        public init(year: Int, months: [Month]) {
            self.year = year
            self.months = months
        }
    }
}
