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
        var event = EventDraft()
        event.precision = precision
        event.year = year
        event.month = month
        event.day = day
        return try EventEntry.partialDate(event)
    }

    func optionalDate() throws -> PartialDate? {
        if year.isEmpty && (precision == .year || month.isEmpty) &&
            (precision != .day || day.isEmpty) { return nil }
        return try date()
    }
}

struct PartialDateFields: View {
    @Binding var draft: PartialDateDraft

    var body: some View {
        Picker("Date precision", selection: $draft.precision) {
            Text("Year only").tag(DatePrecision.year)
            Text("Month and year").tag(DatePrecision.month)
            Text("Full date").tag(DatePrecision.day)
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
