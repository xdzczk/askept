import AsKeptCore
import Foundation

/// The device clock. It stays in the app target so Core never reads one.
struct SystemClock: Clock {
    func now() -> Instant {
        let milliseconds = Int64((Date().timeIntervalSince1970 * 1000).rounded())
        guard let instant = Instant(millisecondsSinceUnixEpoch: milliseconds) else {
            preconditionFailure("The system clock is outside 0001-01-01...9999-12-31 UTC")
        }
        return instant
    }
}

struct SystemRandomness: Randomness {
    mutating func nextBytes(count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in
            UInt8.random(in: UInt8.min...UInt8.max, using: &generator)
        }
    }
}
