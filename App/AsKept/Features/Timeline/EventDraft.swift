import AsKeptCore
import Foundation

enum DatePrecision: String, Hashable, CaseIterable, Sendable {
    case year
    case month
    case day
}

struct EventDraft: Hashable, Sendable {
    var kind: String = Vocabulary.EventKind.observation.rawValue
    var title = ""
    var precision: DatePrecision = .day
    var year = ""
    var month = ""
    var day = ""
    var subject: SubjectRef = .property
    var contactID: EntityID?
    var costMinor = ""
    var currency = ""
    var notes = ""
    var ruleID: EntityID?

    static func from(_ event: Event, currency: String) -> EventDraft {
        var draft = EventDraft()
        draft.kind = event.kind.rawValue
        draft.title = event.title
        switch event.occurredOn {
        case .year(let year):
            draft.precision = .year
            draft.year = String(year)
        case .month(let year, let month):
            draft.precision = .month
            draft.year = String(year)
            draft.month = String(month)
        case .day(let date):
            draft.precision = .day
            draft.year = String(date.year)
            draft.month = String(date.month)
            draft.day = String(date.day)
        }
        draft.subject = event.subject
        draft.contactID = event.contactID
        draft.costMinor = event.cost.map { String($0.minorUnits) } ?? ""
        draft.currency = event.cost?.currencyCode ?? currency
        draft.notes = event.notes ?? ""
        draft.ruleID = event.ruleID
        return draft
    }
}

enum EventEntry {
    static let kinds = [
        "installed", "replaced", "removed", "serviced", "repaired", "inspected",
        "modified", "refinished", "warranty_claim", "observation", "skipped", "other",
    ]

    static func label(_ kind: Vocabulary) -> String {
        switch kind.rawValue {
        case "installed": String(localized: "Installed")
        case "replaced": String(localized: "Replaced")
        case "removed": String(localized: "Removed")
        case "serviced": String(localized: "Serviced")
        case "repaired": String(localized: "Repaired")
        case "inspected": String(localized: "Inspected")
        case "modified": String(localized: "Modified")
        case "refinished": String(localized: "Refinished")
        case "warranty_claim": String(localized: "Warranty claim")
        case "observation": String(localized: "Observation")
        case "skipped": String(localized: "Skipped")
        case "other": String(localized: "Other")
        default: kind.rawValue
        }
    }

    static func partialDate(_ draft: EventDraft) throws -> PartialDate {
        guard let year = Int(draft.year), (1...9999).contains(year) else { throw FormError.date }
        switch draft.precision {
        case .year:
            return .year(year)
        case .month:
            guard let month = Int(draft.month), (1...12).contains(month) else { throw FormError.date }
            return .month(year: year, month: month)
        case .day:
            guard let month = Int(draft.month),
                  let day = Int(draft.day),
                  let date = CivilDate(year: year, month: month, day: day) else {
                throw FormError.date
            }
            return .day(date)
        }
    }

    /// Minor units are an integer. An empty amount means no cost.
    static func cost(_ draft: EventDraft) throws -> Money? {
        let text = draft.costMinor.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        guard let minor = Int64(text) else { throw FormError.cost }
        let code = AsciiText.uppercased(draft.currency.trimmingCharacters(in: .whitespacesAndNewlines))
        guard let money = Money(minorUnits: minor, currencyCode: code) else { throw FormError.currency }
        return money
    }
}
