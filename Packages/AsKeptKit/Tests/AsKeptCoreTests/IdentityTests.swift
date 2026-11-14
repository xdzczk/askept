import AsKeptCore
import Foundation
import Testing

struct ZeroRandomness: Randomness {
    func nextBytes(count: Int) -> [UInt8] {
        Array(repeating: 0, count: count)
    }
}

@Test func sequentialIdentifiersAreDeterministicAndOrdered() {
    var first = SequentialIDGenerator()
    var second = SequentialIDGenerator()
    let left = [first.next(), first.next(), first.next()]
    let right = [second.next(), second.next(), second.next()]
    #expect(left == right)
    #expect(left[0] < left[1])
    #expect(left[1] < left[2])
    for id in left {
        #expect(EntityID(id.rawValue) == id)
        #expect(id.rawValue.count == 36)
    }
}

@Test func uuidVersion7UsesTheClockAndSortsByIt() throws {
    let earlier = try #require(Instant(millisecondsSinceUnixEpoch: 1_700_000_000_000))
    let later = try #require(Instant(millisecondsSinceUnixEpoch: 1_700_000_000_000 + 25))
    var generator = UUIDv7Generator(clock: FixedClock(earlier), randomness: ZeroRandomness())
    let first = generator.next()
    generator.clock = FixedClock(later)
    let second = generator.next()

    #expect(first < second)
    #expect(timestampMilliseconds(first) == earlier.millisecondsSinceUnixEpoch)
    #expect(timestampMilliseconds(second) == later.millisecondsSinceUnixEpoch)
    #expect(character(first, at: 14) == "7")
    #expect(character(second, at: 14) == "7")
    #expect(character(first, at: 19) == "8")
    #expect(character(second, at: 19) == "8")
    let encoded = try JSONEncoder().encode(first)
    #expect(encoded == Data("\"\(first.rawValue)\"".utf8))
    #expect(try JSONDecoder().decode(EntityID.self, from: encoded) == first)
}

@Test func entityIdentifiersRejectNonCanonicalText() {
    var generator = SequentialIDGenerator()
    let accepted = generator.next()
    #expect(EntityID(accepted.rawValue) == accepted)
    let withLetters = "00000000-0001-7000-8000-00000000000a"
    #expect(EntityID(withLetters) != nil)
    #expect(EntityID(withLetters.uppercased()) == nil)
    #expect(EntityID(accepted.rawValue.replacingOccurrences(of: "-", with: "")) == nil)
    #expect(EntityID("") == nil)
    #expect(EntityID("not-a-uuid") == nil)
}

@Test func vocabularyAndMoneyPreserveTheRules() {
    #expect(Vocabulary("") == nil)
    #expect(Vocabulary("future-kind")?.rawValue == "future-kind")
    #expect(Vocabulary.EventKind.serviced.rawValue == "serviced")
    #expect(Money(minorUnits: 34000, currencyCode: "EUR") != nil)
    #expect(Money(minorUnits: 0, currencyCode: "eur") == nil)
    #expect(Money(minorUnits: 0, currencyCode: "EURO") == nil)
    #expect(Money(minorUnits: -1, currencyCode: "EUR")?.minorUnits == -1)
}

private func timestampMilliseconds(_ id: EntityID) -> Int64 {
    let hex = id.rawValue.replacingOccurrences(of: "-", with: "")
    return Int64(hex.prefix(12), radix: 16)!
}

private func character(_ id: EntityID, at offset: Int) -> Character {
    id.rawValue[id.rawValue.index(id.rawValue.startIndex, offsetBy: offset)]
}
