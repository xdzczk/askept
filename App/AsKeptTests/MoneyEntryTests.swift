import AsKeptCore
@testable import AsKept
import Foundation
import Testing

@Test func monetaryEntryUsesExactIntegerAmounts() throws {
    let locale = Locale(identifier: "en_US")
    for text in ["186", "186.0", "186.00"] {
        #expect(try MoneyEntry.parse(text, currency: "eur", locale: locale)?.minorUnits == 18_600)
    }
    #expect(try MoneyEntry.parse("-0.01", currency: "EUR", locale: locale)?.minorUnits == -1)
    #expect(try MoneyEntry.parse("92233720368547758.07", currency: "EUR", locale: locale)?.minorUnits == Int64.max)
    let minimum = try #require(try MoneyEntry.parse("-92233720368547758.08", currency: "EUR", locale: locale))
    #expect(minimum.minorUnits == Int64.min)
    #expect(MoneyEntry.amount(minimum, locale: locale) == "-92233720368547758.08")
    #expect(try MoneyEntry.parse("", currency: "EUR", locale: locale) == nil)
}

@Test func monetaryEntryRespectsCurrencyPrecisionAndLocale() throws {
    let locale = Locale(identifier: "lv_LV")
    let value = try #require(try MoneyEntry.parse("186,05", currency: "EUR", locale: locale))
    #expect(value.minorUnits == 18_605)
    #expect(MoneyEntry.amount(value, locale: locale) == "186,05")
    #expect(try MoneyEntry.parse("12", currency: "JPY", locale: locale)?.minorUnits == 12)
    #expect(try MoneyEntry.parse("12,345", currency: "KWD", locale: locale)?.minorUnits == 12_345)
    for text in ["1,000", "1.200,00", "1.20", "1,", "1e3", "€2", "+", "92233720368547758,08"] {
        #expect(throws: FormError.cost) { try MoneyEntry.parse(text, currency: "EUR", locale: locale) }
    }
    #expect(throws: FormError.cost) { try MoneyEntry.parse("12,1", currency: "JPY", locale: locale) }
    #expect(throws: FormError.currency) { try MoneyEntry.parse("12", currency: "euro", locale: locale) }
}
