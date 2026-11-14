import Foundation

/// ChaCha20-Poly1305 as AEAD_CHACHA20_POLY1305 in RFC 8439. The nonce is 12 bytes.
enum ChaChaPoly {
    struct Box {
        var ciphertext: [UInt8]
        var tag: [UInt8]
    }

    static func seal(key: [UInt8], nonce: [UInt8], plaintext: [UInt8], additional: [UInt8] = []) -> Box {
        let ciphertext = chacha20(key: key, counter: 1, nonce: nonce, message: plaintext)
        let polyKey = Array(block(key: key, counter: 0, nonce: nonce).prefix(32))
        let tag = poly1305(key: polyKey, message: macMessage(additional: additional, ciphertext: ciphertext))
        return Box(ciphertext: ciphertext, tag: tag)
    }

    static func open(key: [UInt8], nonce: [UInt8], box: Box, additional: [UInt8] = []) -> [UInt8]? {
        let polyKey = Array(block(key: key, counter: 0, nonce: nonce).prefix(32))
        let expected = poly1305(key: polyKey, message: macMessage(additional: additional, ciphertext: box.ciphertext))
        guard constantTimeEqual(expected, box.tag) else { return nil }
        return chacha20(key: key, counter: 1, nonce: nonce, message: box.ciphertext)
    }

    private static func macMessage(additional: [UInt8], ciphertext: [UInt8]) -> [UInt8] {
        var message = additional
        message.append(contentsOf: padding(additional.count))
        message.append(contentsOf: ciphertext)
        message.append(contentsOf: padding(ciphertext.count))
        message.append(contentsOf: littleEndian64(additional.count))
        message.append(contentsOf: littleEndian64(ciphertext.count))
        return message
    }

    private static func padding(_ count: Int) -> [UInt8] {
        let extra = (16 - (count % 16)) % 16
        return [UInt8](repeating: 0, count: extra)
    }

    private static func littleEndian64(_ value: Int) -> [UInt8] {
        var number = UInt64(value)
        return (0..<8).map { _ in
            let byte = UInt8(number & 0xFF)
            number >>= 8
            return byte
        }
    }

    private static func chacha20(key: [UInt8], counter: UInt32, nonce: [UInt8], message: [UInt8]) -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(message.count)
        var blockCounter = counter
        var offset = 0
        while offset < message.count {
            let stream = block(key: key, counter: blockCounter, nonce: nonce)
            let end = min(offset + 64, message.count)
            for index in offset..<end {
                output.append(message[index] ^ stream[index - offset])
            }
            offset = end
            blockCounter += 1
        }
        return output
    }

    static func block(key: [UInt8], counter: UInt32, nonce: [UInt8]) -> [UInt8] {
        var state: [UInt32] = [
            0x61707865, 0x3320646e, 0x79622d32, 0x6b206574,
        ]
        state.append(contentsOf: littleEndianWords(key))
        state.append(counter)
        state.append(contentsOf: littleEndianWords(nonce))
        var working = state
        for _ in 0..<10 {
            quarter(&working, 0, 4, 8, 12)
            quarter(&working, 1, 5, 9, 13)
            quarter(&working, 2, 6, 10, 14)
            quarter(&working, 3, 7, 11, 15)
            quarter(&working, 0, 5, 10, 15)
            quarter(&working, 1, 6, 11, 12)
            quarter(&working, 2, 7, 8, 13)
            quarter(&working, 3, 4, 9, 14)
        }
        for index in working.indices {
            working[index] = working[index] &+ state[index]
        }
        var bytes: [UInt8] = []
        bytes.reserveCapacity(64)
        for word in working {
            bytes.append(UInt8(word & 0xFF))
            bytes.append(UInt8((word >> 8) & 0xFF))
            bytes.append(UInt8((word >> 16) & 0xFF))
            bytes.append(UInt8((word >> 24) & 0xFF))
        }
        return bytes
    }

    private static func quarter(_ state: inout [UInt32], _ a: Int, _ b: Int, _ c: Int, _ d: Int) {
        state[a] = state[a] &+ state[b]
        state[d] ^= state[a]
        state[d] = (state[d] << 16) | (state[d] >> 16)
        state[c] = state[c] &+ state[d]
        state[b] ^= state[c]
        state[b] = (state[b] << 12) | (state[b] >> 20)
        state[a] = state[a] &+ state[b]
        state[d] ^= state[a]
        state[d] = (state[d] << 8) | (state[d] >> 24)
        state[c] = state[c] &+ state[d]
        state[b] ^= state[c]
        state[b] = (state[b] << 7) | (state[b] >> 25)
    }

    private static func littleEndianWords(_ bytes: [UInt8]) -> [UInt32] {
        stride(from: 0, to: bytes.count, by: 4).map { index in
            UInt32(bytes[index])
                | (UInt32(bytes[index + 1]) << 8)
                | (UInt32(bytes[index + 2]) << 16)
                | (UInt32(bytes[index + 3]) << 24)
        }
    }

    private static func constantTimeEqual(_ left: [UInt8], _ right: [UInt8]) -> Bool {
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in left.indices {
            difference |= left[index] ^ right[index]
        }
        return difference == 0
    }
}

enum Poly1305 {
    static func tag(key: [UInt8], message: [UInt8]) -> [UInt8] {
        poly1305(key: key, message: message)
    }
}

private func poly1305(key: [UInt8], message: [UInt8]) -> [UInt8] {
    var rBytes = Array(key.prefix(16))
    rBytes[3] &= 15
    rBytes[7] &= 15
    rBytes[11] &= 15
    rBytes[15] &= 15
    rBytes[4] &= 252
    rBytes[8] &= 252
    rBytes[12] &= 252
    let r = Field130(le: rBytes)
    let s = Field130(le: Array(key.suffix(16)))
    var accumulator = Field130.zero
    var offset = 0
    while offset < message.count {
        let end = min(offset + 16, message.count)
        var block = Array(message[offset..<end])
        block.append(1)
        accumulator = accumulator.adding(Field130(le: block)).multiplied(by: r).moduloPrime()
        offset = end
    }
    let sum = accumulator.adding(s).limbs
    var bytes: [UInt8] = []
    for index in 0..<2 {
        var word = index < sum.count ? sum[index] : 0
        for _ in 0..<8 {
            bytes.append(UInt8(word & 0xFF))
            word >>= 8
        }
    }
    return bytes
}

/// An integer used by Poly1305. Values stay small enough for a 320-bit product.
private struct Field130 {
    var limbs: [UInt64]

    static let zero = Field130(limbs: [UInt64](repeating: 0, count: 6))

    init(limbs: [UInt64]) {
        var copy = limbs
        if copy.count < 6 {
            copy.append(contentsOf: [UInt64](repeating: 0, count: 6 - copy.count))
        }
        self.limbs = Array(copy.prefix(6))
    }

    init(le bytes: [UInt8]) {
        var value = [UInt64](repeating: 0, count: 6)
        for (index, byte) in bytes.enumerated() {
            value[index / 8] |= UInt64(byte) << ((index % 8) * 8)
        }
        limbs = value
    }

    func adding(_ other: Field130) -> Field130 {
        var result = [UInt64](repeating: 0, count: 6)
        var carry: UInt64 = 0
        for index in 0..<6 {
            let sum = limbs[index].addingReportingOverflow(other.limbs[index])
            let withCarry = sum.partialValue.addingReportingOverflow(carry)
            result[index] = withCarry.partialValue
            carry = (sum.overflow ? 1 : 0) + (withCarry.overflow ? 1 : 0)
        }
        return Field130(limbs: result)
    }

    func multiplied(by other: Field130) -> Field130 {
        var result = [UInt64](repeating: 0, count: 12)
        for left in 0..<6 {
            var carry: UInt64 = 0
            for right in 0..<6 {
                let (high, low) = limbs[left].multipliedFullWidth(by: other.limbs[right])
                let slot = left + right
                let first = result[slot].addingReportingOverflow(low)
                let second = first.partialValue.addingReportingOverflow(carry)
                result[slot] = second.partialValue
                var next = high &+ (first.overflow ? 1 : 0) &+ (second.overflow ? 1 : 0)
                var spill = slot + 1
                while next > 0 && spill < result.count {
                    let added = result[spill].addingReportingOverflow(next)
                    result[spill] = added.partialValue
                    next = added.overflow ? 1 : 0
                    spill += 1
                }
                carry = 0
            }
        }
        return Field130(limbs: Array(result.prefix(6)) + [UInt64](repeating: 0, count: 0)).taking(result)
    }

    private func taking(_ wide: [UInt64]) -> Field130 {
        Field130(wide: wide)
    }

    private init(wide: [UInt64]) {
        limbs = wide
    }

    /// Reduce modulo 2^130 - 5.
    func moduloPrime() -> Field130 {
        var current = limbs
        for _ in 0..<3 {
            let low = mask130(current)
            let high = shiftRight130(current)
            current = add(low, multiplySmall(high, 5))
        }
        if compare(current, prime) >= 0 {
            current = subtract(current, prime)
        }
        if compare(current, prime) >= 0 {
            current = subtract(current, prime)
        }
        return Field130(limbs: Array(current.prefix(6)))
    }
}

private let prime: [UInt64] = {
    // 2^130 - 5
    var value = [UInt64](repeating: 0, count: 8)
    value[0] = ~UInt64(4) // 2^64 - 5, then borrow is accounted by setting bit 130 and subtracting 5
    // 2^130 - 5 in little-endian limbs:
    // bits 0...63: 2^64 - 5? No. 2^130 - 5 = 0x3fffffffffffffffffffffffffffffffb
    // limb0 = 0xfffffffffffffffb
    // limb1 = 0xffffffffffffffff
    // limb2 = 0x3
    value[0] = 0xFFFFFFFFFFFFFFFB
    value[1] = 0xFFFFFFFFFFFFFFFF
    value[2] = 0x3
    return value
}()

private func mask130(_ value: [UInt64]) -> [UInt64] {
    var low = [UInt64](repeating: 0, count: 8)
    low[0] = value[safe: 0]
    low[1] = value[safe: 1]
    low[2] = value[safe: 2] & 0x3
    return low
}

private func shiftRight130(_ value: [UInt64]) -> [UInt64] {
    var high = [UInt64](repeating: 0, count: 8)
    let count = value.count
    func at(_ index: Int) -> UInt64 { index < count ? value[index] : 0 }
    // Shift right by 130 = 2*64 + 2.
    for index in 0..<6 {
        let source = index + 2
        high[index] = (at(source) >> 2) | (at(source + 1) << 62)
    }
    return high
}

private func multiplySmall(_ value: [UInt64], _ factor: UInt64) -> [UInt64] {
    var result = [UInt64](repeating: 0, count: 8)
    var carry: UInt64 = 0
    for index in 0..<value.count {
        let (high, low) = value[index].multipliedFullWidth(by: factor)
        let first = low.addingReportingOverflow(carry)
        result[index] = first.partialValue
        carry = high &+ (first.overflow ? 1 : 0)
    }
    if value.count < result.count {
        result[value.count] = carry
    }
    return result
}

private func add(_ left: [UInt64], _ right: [UInt64]) -> [UInt64] {
    let count = max(left.count, right.count)
    var result = [UInt64](repeating: 0, count: count + 1)
    var carry: UInt64 = 0
    for index in 0..<count {
        let leftLimb = index < left.count ? left[index] : 0
        let rightLimb = index < right.count ? right[index] : 0
        let first = leftLimb.addingReportingOverflow(rightLimb)
        let second = first.partialValue.addingReportingOverflow(carry)
        result[index] = second.partialValue
        carry = (first.overflow ? 1 : 0) + (second.overflow ? 1 : 0)
    }
    result[count] = carry
    return result
}

private func subtract(_ left: [UInt64], _ right: [UInt64]) -> [UInt64] {
    var result = [UInt64](repeating: 0, count: max(left.count, right.count))
    var borrow: UInt64 = 0
    for index in result.indices {
        let leftLimb = index < left.count ? left[index] : 0
        let rightLimb = index < right.count ? right[index] : 0
        let first = leftLimb.subtractingReportingOverflow(rightLimb)
        let second = first.partialValue.subtractingReportingOverflow(borrow)
        result[index] = second.partialValue
        borrow = (first.overflow ? 1 : 0) + (second.overflow ? 1 : 0)
    }
    return result
}

private func compare(_ left: [UInt64], _ right: [UInt64]) -> Int {
    let count = max(left.count, right.count)
    for index in stride(from: count - 1, through: 0, by: -1) {
        let leftLimb = index < left.count ? left[index] : 0
        let rightLimb = index < right.count ? right[index] : 0
        if leftLimb != rightLimb { return leftLimb > rightLimb ? 1 : -1 }
    }
    return 0
}

private extension Array where Element == UInt64 {
    subscript(safe index: Int) -> UInt64 {
        indices.contains(index) ? self[index] : 0
    }
}
