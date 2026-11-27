import AsKeptCore
import Foundation

struct PropertyDraft: Equatable {
    var name = ""
    var kind = ""
    var address = ""
    var countryCode = ""
    var timeZone = "Europe/Riga"
    var currencyCode = "EUR"
    var builtYear = ""
    var notes = ""

    static var localDefaults: PropertyDraft {
        let locale = Locale.current
        let region = locale.region?.identifier ?? ""
        return PropertyDraft(
            countryCode: region.utf8.count == 2 ? region : "",
            timeZone: TimeZone.current.identifier,
            currencyCode: locale.currency?.identifier ?? "EUR"
        )
    }

    static func from(_ property: Property) -> PropertyDraft {
        PropertyDraft(
            name: property.name,
            kind: property.kind ?? "",
            address: property.address ?? "",
            countryCode: property.countryCode ?? "",
            timeZone: property.timeZone,
            currencyCode: property.currencyCode,
            builtYear: property.builtYear.map(String.init) ?? "",
            notes: property.notes ?? ""
        )
    }

    func make(id: EntityID, now: Instant) throws -> Property {
        let trimmedName = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmedName.isEmpty else { throw FormError.emptyName }
        let currency = AsciiText.uppercased(currencyCode.trimmingCharacters(in: .whitespacesAndNewlines))
        guard currency.unicodeScalars.allSatisfy({ (65...90).contains($0.value) }), currency.count == 3 else {
            throw FormError.currency
        }
        let zone = timeZone.trimmingCharacters(in: .whitespacesAndNewlines)
        guard TimeZone(identifier: zone) != nil else { throw FormError.timeZone }
        let yearText = builtYear.trimmingCharacters(in: .whitespacesAndNewlines)
        let year: Int?
        if yearText.isEmpty {
            year = nil
        } else if let value = Int(yearText), (1...9999).contains(value) {
            year = value
        } else {
            throw FormError.builtYear
        }
        let country = AsciiText.uppercased(countryCode.trimmingCharacters(in: .whitespacesAndNewlines))
        if !country.isEmpty {
            guard country.count == 2, country.unicodeScalars.allSatisfy({ (65...90).contains($0.value) }) else {
                throw FormError.country
            }
        }
        return Property(
            id: id,
            name: trimmedName,
            timeZone: zone,
            currencyCode: currency,
            createdAt: now,
            updatedAt: now,
            kind: Self.blank(kind),
            address: Self.blank(address),
            countryCode: country.isEmpty ? nil : country,
            builtYear: year,
            notes: Self.blank(notes)
        )
    }

    static func blank(_ text: String) -> String? {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }
}
