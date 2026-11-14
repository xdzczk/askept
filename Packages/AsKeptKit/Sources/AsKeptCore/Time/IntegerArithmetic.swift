enum IntegerArithmetic {
    static func floorDiv<T: SignedInteger>(_ n: T, _ d: T) -> T {
        precondition(d > 0)
        let quotient = n / d
        let remainder = n % d
        if remainder != 0 && n < 0 {
            return quotient - 1
        }
        return quotient
    }

    static func floorMod<T: SignedInteger>(_ n: T, _ d: T) -> T {
        precondition(d > 0)
        let remainder = n % d
        if remainder < 0 {
            return remainder + d
        }
        return remainder
    }
}
