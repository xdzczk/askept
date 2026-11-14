enum DecimalText {
    static func parse(_ text: some StringProtocol) -> Int? {
        guard !text.isEmpty else { return nil }
        var value = 0
        for byte in text.utf8 {
            guard byte >= 48, byte <= 57 else { return nil }
            value = value * 10 + Int(byte - 48)
        }
        return value
    }

    /// Decimal digits, padded with ASCII zeros. Not a locale formatter.
    static func pad(_ value: Int, width: Int) -> String {
        precondition(value >= 0)
        var number = value
        var digits: [UInt8] = []
        repeat {
            digits.append(UInt8(48 + number % 10))
            number /= 10
        } while number > 0
        while digits.count < width {
            digits.append(48)
        }
        return String(bytes: digits.reversed(), encoding: .utf8)!
    }
}
