/// A source of the current instant.
///
/// Core does not read the device clock. A value that does belongs outside this module.
public protocol Clock: Sendable {
    func now() -> Instant
}

/// A clock that always returns the same instant. Tests use this.
public struct FixedClock: Clock {
    public let instant: Instant

    public init(_ instant: Instant) {
        self.instant = instant
    }

    public func now() -> Instant {
        instant
    }
}
