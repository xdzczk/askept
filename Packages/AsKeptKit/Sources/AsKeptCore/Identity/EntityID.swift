/// A globally unique identifier for one logical entity.
///
/// The text form is a lowercase canonical UUID. Identifiers are never reused.
/// An identifier names one entity anywhere, not one entity within a record.
public struct EntityID: Hashable, Sendable, Comparable, Codable {
    public let rawValue: String

    public init?(_ rawValue: String) {
        let bytes = Array(rawValue.utf8)
        guard bytes.count == 36 else { return nil }
        for index in bytes.indices {
            let byte = bytes[index]
            if index == 8 || index == 13 || index == 18 || index == 23 {
                guard byte == 45 else { return nil }
            } else {
                let digit = byte >= 48 && byte <= 57
                let lower = byte >= 97 && byte <= 102
                guard digit || lower else { return nil }
            }
        }
        self.rawValue = rawValue
    }

    init(uuidBytes bytes: [UInt8]) {
        precondition(bytes.count == 16)
        self.rawValue = Self.format(bytes)
    }

    /// A version-7 UUID. `random` is 10 bytes: 12 bits of `rand_a` and 62 bits of `rand_b`.
    init(version7 timestamp: UInt64, random: [UInt8]) {
        precondition(random.count == 10)
        let timestamp = timestamp & 0x0000_FFFF_FFFF_FFFF
        var bytes = [UInt8](repeating: 0, count: 16)
        bytes[0] = UInt8((timestamp >> 40) & 0xFF)
        bytes[1] = UInt8((timestamp >> 32) & 0xFF)
        bytes[2] = UInt8((timestamp >> 24) & 0xFF)
        bytes[3] = UInt8((timestamp >> 16) & 0xFF)
        bytes[4] = UInt8((timestamp >> 8) & 0xFF)
        bytes[5] = UInt8(timestamp & 0xFF)
        bytes[6] = 0x70 | (random[0] & 0x0F)
        bytes[7] = random[1]
        bytes[8] = 0x80 | (random[2] & 0x3F)
        bytes[9] = random[3]
        bytes[10] = random[4]
        bytes[11] = random[5]
        bytes[12] = random[6]
        bytes[13] = random[7]
        bytes[14] = random[8]
        bytes[15] = random[9]
        self.init(uuidBytes: bytes)
    }

    public static func < (lhs: EntityID, rhs: EntityID) -> Bool {
        lhs.rawValue.utf8.lexicographicallyPrecedes(rhs.rawValue.utf8)
    }

    public func encode(to encoder: Encoder) throws {
        var container = encoder.singleValueContainer()
        try container.encode(rawValue)
    }

    public init(from decoder: Decoder) throws {
        let container = try decoder.singleValueContainer()
        let text = try container.decode(String.self)
        guard let id = EntityID(text) else {
            throw DecodingError.dataCorruptedError(
                in: container,
                debugDescription: "Not a lowercase canonical UUID: \(text)"
            )
        }
        self = id
    }

    private static func format(_ bytes: [UInt8]) -> String {
        let hex = Array("0123456789abcdef".utf8)
        var characters: [UInt8] = []
        characters.reserveCapacity(36)
        for (index, byte) in bytes.enumerated() {
            if index == 4 || index == 6 || index == 8 || index == 10 {
                characters.append(45)
            }
            characters.append(hex[Int(byte >> 4)])
            characters.append(hex[Int(byte & 0x0F)])
        }
        return String(bytes: characters, encoding: .utf8)!
    }
}
