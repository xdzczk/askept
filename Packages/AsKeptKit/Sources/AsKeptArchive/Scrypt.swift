import Foundation

/// scrypt from RFC 7914. `logN` is the base-2 logarithm of N, which is how age records the work factor.
enum Scrypt {
    static func derive(password: [UInt8], salt: [UInt8], logN: Int, r: Int = 8, p: Int = 1, length: Int = 32) -> [UInt8] {
        let n = 1 << logN
        let blockLength = 128 * r
        var buffer = pbkdf2SHA256(password: password, salt: salt, iterations: 1, length: p * blockLength)
        for index in 0..<p {
            let start = index * blockLength
            var block = Array(buffer[start..<start + blockLength])
            roMix(&block, n: n)
            buffer.replaceSubrange(start..<start + blockLength, with: block)
        }
        return pbkdf2SHA256(password: password, salt: buffer, iterations: 1, length: length)
    }

    static func salsa20_8(_ block: inout [UInt32]) {
        var x0 = block[0], x1 = block[1], x2 = block[2], x3 = block[3]
        var x4 = block[4], x5 = block[5], x6 = block[6], x7 = block[7]
        var x8 = block[8], x9 = block[9], x10 = block[10], x11 = block[11]
        var x12 = block[12], x13 = block[13], x14 = block[14], x15 = block[15]
        @inline(__always) func rot(_ value: UInt32, _ bits: UInt32) -> UInt32 {
            (value << bits) | (value >> (32 - bits))
        }
        for _ in 0..<4 {
            x4 ^= rot(x0 &+ x12, 7); x8 ^= rot(x4 &+ x0, 9)
            x12 ^= rot(x8 &+ x4, 13); x0 ^= rot(x12 &+ x8, 18)
            x9 ^= rot(x5 &+ x1, 7); x13 ^= rot(x9 &+ x5, 9)
            x1 ^= rot(x13 &+ x9, 13); x5 ^= rot(x1 &+ x13, 18)
            x14 ^= rot(x10 &+ x6, 7); x2 ^= rot(x14 &+ x10, 9)
            x6 ^= rot(x2 &+ x14, 13); x10 ^= rot(x6 &+ x2, 18)
            x3 ^= rot(x15 &+ x11, 7); x7 ^= rot(x3 &+ x15, 9)
            x11 ^= rot(x7 &+ x3, 13); x15 ^= rot(x11 &+ x7, 18)
            x1 ^= rot(x0 &+ x3, 7); x2 ^= rot(x1 &+ x0, 9)
            x3 ^= rot(x2 &+ x1, 13); x0 ^= rot(x3 &+ x2, 18)
            x6 ^= rot(x5 &+ x4, 7); x7 ^= rot(x6 &+ x5, 9)
            x4 ^= rot(x7 &+ x6, 13); x5 ^= rot(x4 &+ x7, 18)
            x11 ^= rot(x10 &+ x9, 7); x8 ^= rot(x11 &+ x10, 9)
            x9 ^= rot(x8 &+ x11, 13); x10 ^= rot(x9 &+ x8, 18)
            x12 ^= rot(x15 &+ x14, 7); x13 ^= rot(x12 &+ x15, 9)
            x14 ^= rot(x13 &+ x12, 13); x15 ^= rot(x14 &+ x13, 18)
        }
        block[0] = block[0] &+ x0; block[1] = block[1] &+ x1
        block[2] = block[2] &+ x2; block[3] = block[3] &+ x3
        block[4] = block[4] &+ x4; block[5] = block[5] &+ x5
        block[6] = block[6] &+ x6; block[7] = block[7] &+ x7
        block[8] = block[8] &+ x8; block[9] = block[9] &+ x9
        block[10] = block[10] &+ x10; block[11] = block[11] &+ x11
        block[12] = block[12] &+ x12; block[13] = block[13] &+ x13
        block[14] = block[14] &+ x14; block[15] = block[15] &+ x15
    }

    private static func roMix(_ block: inout [UInt8], n: Int) {
        var words = littleEndianWords(block)
        let count = words.count
        let blocks = count / 16
        var memory = ContiguousArray<UInt32>(repeating: 0, count: count * n)
        var mixed = [UInt32](repeating: 0, count: count)
        var ordered = [UInt32](repeating: 0, count: count)
        var x = [UInt32](repeating: 0, count: 16)
        for index in 0..<n {
            let start = index * count
            for word in 0..<count { memory[start + word] = words[word] }
            blockMix(input: &words, mixed: &mixed, ordered: &ordered, x: &x, blocks: blocks)
            swap(&words, &ordered)
        }
        for _ in 0..<n {
            let j = integerify(words) % n
            let start = j * count
            for word in 0..<count { words[word] ^= memory[start + word] }
            blockMix(input: &words, mixed: &mixed, ordered: &ordered, x: &x, blocks: blocks)
            swap(&words, &ordered)
        }
        block = littleEndianBytes(words)
    }

    private static func blockMix(
        input: inout [UInt32],
        mixed: inout [UInt32],
        ordered: inout [UInt32],
        x: inout [UInt32],
        blocks: Int
    ) {
        let last = (blocks - 1) * 16
        for word in 0..<16 { x[word] = input[last + word] }
        for index in 0..<blocks {
            let start = index * 16
            for word in 0..<16 { x[word] ^= input[start + word] }
            salsa20_8(&x)
            for word in 0..<16 { mixed[start + word] = x[word] }
        }
        var cursor = 0
        for index in stride(from: 0, to: blocks, by: 2) {
            let from = index * 16
            let to = cursor * 16
            for word in 0..<16 { ordered[to + word] = mixed[from + word] }
            cursor += 1
        }
        for index in stride(from: 1, to: blocks, by: 2) {
            let from = index * 16
            let to = cursor * 16
            for word in 0..<16 { ordered[to + word] = mixed[from + word] }
            cursor += 1
        }
    }

    /// The low 64 bits of the last 64-byte block, which is enough while N is at most 2^22.
    private static func integerify(_ words: [UInt32]) -> Int {
        let start = words.count - 16
        let value = UInt64(words[start]) | (UInt64(words[start + 1]) << 32)
        return Int(value & 0x7FFF_FFFF_FFFF_FFFF)
    }

    private static func littleEndianWords(_ bytes: [UInt8]) -> [UInt32] {
        stride(from: 0, to: bytes.count, by: 4).map { index in
            UInt32(bytes[index])
                | (UInt32(bytes[index + 1]) << 8)
                | (UInt32(bytes[index + 2]) << 16)
                | (UInt32(bytes[index + 3]) << 24)
        }
    }

    private static func littleEndianBytes(_ words: [UInt32]) -> [UInt8] {
        words.flatMap { word in
            [
                UInt8(word & 0xFF),
                UInt8((word >> 8) & 0xFF),
                UInt8((word >> 16) & 0xFF),
                UInt8((word >> 24) & 0xFF),
            ]
        }
    }

    static func pbkdf2SHA256(password: [UInt8], salt: [UInt8], iterations: Int, length: Int) -> [UInt8] {
        var output: [UInt8] = []
        output.reserveCapacity(length)
        var block: UInt32 = 1
        while output.count < length {
            var message = salt
            message.append(UInt8((block >> 24) & 0xFF))
            message.append(UInt8((block >> 16) & 0xFF))
            message.append(UInt8((block >> 8) & 0xFF))
            message.append(UInt8(block & 0xFF))
            var mixed = HMACSHA256.authenticate(key: password, message: message)
            var folded = mixed
            if iterations > 1 {
                for _ in 1..<iterations {
                    mixed = HMACSHA256.authenticate(key: password, message: mixed)
                    for index in folded.indices {
                        folded[index] ^= mixed[index]
                    }
                }
            }
            output.append(contentsOf: folded)
            block += 1
        }
        return Array(output.prefix(length))
    }
}
