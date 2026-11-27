import AsKeptCore
import Foundation

enum MoneyEntry {
    /// The currency is entered separately. Accept the locale's decimal separator and no grouping.
    static func parse(_ amount: String, currency: String, locale: Locale = .current) throws -> Money? {
        var text = amount.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return nil }
        let code = currency.trimmingCharacters(in: .whitespacesAndNewlines).uppercased()
        guard Money(minorUnits: 0, currencyCode: code) != nil else { throw FormError.currency }
        let negative = text.first == "-"
        if negative || text.first == "+" { text.removeFirst() }
        let parts = text.components(separatedBy: decimalSeparator(locale))
        guard parts.count <= 2, let whole = parts.first.flatMap(digits), !whole.isEmpty else {
            throw FormError.cost
        }
        let scale = fractionDigits(code, locale: locale)
        let fraction = parts.count == 2 ? digits(parts[1]) : ""
        guard let fraction, fraction.count <= scale,
              parts.count == 1 || !fraction.isEmpty else { throw FormError.cost }
        let padded = fraction + String(repeating: "0", count: scale - fraction.count)
        guard let minor = Int64((negative ? "-" : "") + whole + padded) else { throw FormError.cost }
        return Money(minorUnits: minor, currencyCode: code)
    }

    static func amount(_ money: Money, locale: Locale = .current) -> String {
        let scale = fractionDigits(money.currencyCode, locale: locale)
        let magnitude = String(money.minorUnits.magnitude)
        let sign = money.minorUnits < 0 ? "-" : ""
        if scale == 0 { return sign + magnitude }
        let digits = String(repeating: "0", count: max(0, scale + 1 - magnitude.count)) + magnitude
        return sign + digits.dropLast(scale) + decimalSeparator(locale) + digits.suffix(scale)
    }

    static func label(_ money: Money, locale: Locale = .current) -> String {
        String(localized: "\(amount(money, locale: locale)) \(money.currencyCode)")
    }

    private static func decimalSeparator(_ locale: Locale) -> String {
        locale.decimalSeparator ?? "."
    }

    private static func fractionDigits(_ code: String, locale: Locale) -> Int {
        let formatter = NumberFormatter()
        formatter.locale = locale
        formatter.numberStyle = .currency
        formatter.currencyCode = code
        return formatter.maximumFractionDigits
    }

    private static func digits(_ text: String) -> String? {
        var result = ""
        for character in text {
            guard character.unicodeScalars.count == 1,
                  character.unicodeScalars.first?.properties.numericType == .decimal,
                  let value = character.wholeNumberValue else { return nil }
            result += String(value)
        }
        return result
    }
}
