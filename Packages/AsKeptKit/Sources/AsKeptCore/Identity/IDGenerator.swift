/// A source of new identifiers. Core does not read a random source of its own.
public protocol IDGenerator {
    mutating func next() -> EntityID
}

/// Bytes for identifier generation. `nextBytes(count:)` returns exactly `count` bytes.
public protocol Randomness: Sendable {
    mutating func nextBytes(count: Int) -> [UInt8]
}

/// Identifiers that increase by one each call. Tests use this so runs do not depend on chance.
public struct SequentialIDGenerator: IDGenerator, Sendable {
    private var nextValue: UInt64

    public init(start: UInt64 = 1) {
        nextValue = start
    }

    public mutating func next() -> EntityID {
        let value = nextValue
        nextValue += 1
        return EntityID(version7: value, random: [UInt8](repeating: 0, count: 10))
    }
}

/// UUIDv7 identifiers. The timestamp comes from `clock` and the remaining bits from `randomness`.
public struct UUIDv7Generator<Source: Randomness>: IDGenerator, Sendable {
    public var clock: any Clock
    public var randomness: Source

    public init(clock: any Clock, randomness: Source) {
        self.clock = clock
        self.randomness = randomness
    }

    public mutating func next() -> EntityID {
        let milliseconds = clock.now().millisecondsSinceUnixEpoch
        let timestamp = UInt64(clamping: milliseconds)
        let random = randomness.nextBytes(count: 10)
        precondition(random.count == 10, "Randomness.nextBytes(count:) returned fewer than 10 bytes")
        return EntityID(version7: timestamp, random: random)
    }
}
