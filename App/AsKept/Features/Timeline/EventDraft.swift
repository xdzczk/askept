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
    var costAmount = ""
    var currency = ""
    var notes = ""
    var ruleID: EntityID?

    var date: PartialDateDraft {
        get {
            var date = PartialDateDraft()
            date.precision = precision
            date.year = year
            date.month = month
            date.day = day
            return date
        }
        set {
            precision = newValue.precision
            year = newValue.year
            month = newValue.month
            day = newValue.day
        }
    }

    static func from(_ event: Event, currency: String) -> EventDraft {
        var draft = EventDraft()
        draft.kind = event.kind.rawValue
        draft.title = event.title
        draft.date = PartialDateDraft(event.occurredOn)
        draft.subject = event.subject
        draft.contactID = event.contactID
        draft.costAmount = event.cost.map { MoneyEntry.amount($0) } ?? ""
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
        try draft.date.date()
    }

    static func cost(_ draft: EventDraft) throws -> Money? {
        try MoneyEntry.parse(draft.costAmount, currency: draft.currency)
    }
}
