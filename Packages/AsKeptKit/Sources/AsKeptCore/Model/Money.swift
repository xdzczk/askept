/// An amount of money: integer minor units and an ISO 4217 alphabetic code.
public struct Money: Hashable, Sendable {
    public let minorUnits: Int64
    public let currencyCode: String

    public init?(minorUnits: Int64, currencyCode: String) {
        guard CurrencyCode.isValid(currencyCode) else { return nil }
        self.minorUnits = minorUnits
        self.currencyCode = currencyCode
    }
}

enum CurrencyCode {
    static func isValid(_ code: String) -> Bool {
        let bytes = Array(code.utf8)
        guard bytes.count == 3 else { return false }
        return bytes.allSatisfy { $0 >= 65 && $0 <= 90 }
    }
}
