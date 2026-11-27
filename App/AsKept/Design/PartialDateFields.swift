import AsKeptCore
import SwiftUI

struct PartialDateDraft: Hashable, Sendable {
    var precision: DatePrecision = .day
    var year = ""
    var month = ""
    var day = ""

    init(_ date: PartialDate? = nil) {
        switch date {
        case .year(let year):
            precision = .year
            self.year = String(year)
        case .month(let year, let month):
            precision = .month
            self.year = String(year)
            self.month = String(month)
        case .day(let date):
            year = String(date.year)
            month = String(date.month)
            day = String(date.day)
        case nil:
            break
        }
    }

    func date() throws -> PartialDate {
        guard let year = Int(year), (1...9999).contains(year) else { throw FormError.date }
        switch precision {
        case .year:
            return .year(year)
        case .month:
            guard let month = Int(month), (1...12).contains(month) else { throw FormError.date }
            return .month(year: year, month: month)
        case .day:
            guard let month = Int(month), let day = Int(day),
                  let date = CivilDate(year: year, month: month, day: day) else { throw FormError.date }
            return .day(date)
        }
    }

    var validDate: PartialDate? {
        do { return try date() }
        catch { return nil }
    }

    func optionalDate() throws -> PartialDate? {
        if year.isEmpty && (precision == .year || month.isEmpty) &&
            (precision != .day || day.isEmpty) { return nil }
        return try date()
    }
}

struct PartialDateFields: View {
    @Binding var draft: PartialDateDraft
    var allowsPartial = true

    var body: some View {
        if allowsPartial {
            Picker("Date precision", selection: $draft.precision) {
                Text("Year only").tag(DatePrecision.year)
                Text("Month and year").tag(DatePrecision.month)
                Text("Full date").tag(DatePrecision.day)
            }
        }
        TextField("Year", text: $draft.year)
            .numericEntry()
            .accessibilityIdentifier("partialDateYear")
        if draft.precision != .year {
            TextField("Month (1–12)", text: $draft.month).numericEntry()
        }
        if draft.precision == .day {
            TextField("Day", text: $draft.day).numericEntry()
        }
    }
}

extension View {
    @ViewBuilder
    func numericEntry(decimal: Bool = false) -> some View {
        #if os(iOS)
        keyboardType(decimal ? .numbersAndPunctuation : .numberPad)
        #else
        self
        #endif
    }
}
