import AsKeptCore
import Foundation

enum RecordDate {
    static let undatedWithinYear = String(localized: "The date within the year was not recorded.")

    static func label(_ date: PartialDate) -> String {
        switch date {
        case .year:
            return date.isoText
        case .month(_, let month):
            return String(localized: "\(monthName(month)) \(String(date.isoText.prefix(4)))")
        case .day(let day):
            return String(localized: "\(day.day) \(monthName(day.month)) \(String(day.isoText.prefix(4)))")
        }
    }

    static func heading(_ month: Timeline.Month) -> String {
        if month.undatedWithinYear { return undatedWithinYear }
        guard let date = month.entries.first?.event.occurredOn.earliest else { return "" }
        return label(.month(year: date.year, month: date.month))
    }

    private static func monthName(_ month: Int) -> String {
        switch month {
        case 1: String(localized: "January")
        case 2: String(localized: "February")
        case 3: String(localized: "March")
        case 4: String(localized: "April")
        case 5: String(localized: "May")
        case 6: String(localized: "June")
        case 7: String(localized: "July")
        case 8: String(localized: "August")
        case 9: String(localized: "September")
        case 10: String(localized: "October")
        case 11: String(localized: "November")
        case 12: String(localized: "December")
        default: ""
        }
    }
}
