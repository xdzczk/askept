@testable import AsKeptArchive
import AsKeptCore
import Foundation
import Testing

@Test func hmacSha256MatchesTheRfc4231Vector() {
    let key = [UInt8](repeating: 0x0B, count: 20)
    let message = Array("Hi There".utf8)
    let digest = HMACSHA256.authenticate(key: key, message: message)
    #expect(hex(digest) == "b0344c61d8db38535ca8afceaf0bf12b881dc200c9833da726e9376c2e32cff7")
}

@Test func poly1305MatchesTheRfc8439Vector() {
    let key = bytes("85d6be7857556d337f4452fe42d506a80103808afb0db2fd4abff6af4149f51b")
    let message = Array("Cryptographic Forum Research Group".utf8)
    #expect(hex(Poly1305.tag(key: key, message: message)) == "a8061dc1305136c6c22b8baf0c0127a9")
}

@Test func chacha20Poly1305RoundTripsAnEmptyMessage() throws {
    let key = [UInt8](repeating: 7, count: 32)
    let nonce = [UInt8](repeating: 0, count: 12)
    let box = ChaChaPoly.seal(key: key, nonce: nonce, plaintext: [])
    #expect(ChaChaPoly.open(key: key, nonce: nonce, box: box) == [])
    #expect(ChaChaPoly.open(key: key, nonce: nonce, box: ChaChaPoly.Box(ciphertext: box.ciphertext, tag: [UInt8](repeating: 0, count: 16))) == nil)
}

@Test func salsa20_8MatchesTheRfc7914Vector() {
    var block = words("7e879a214f3ec9867ca940e641718f26baee555b8c61c1b50df846116dcd3b1dee24f319df9b3d8514121e4b5ac5aa3276021d2909c74829edebc68db8b8c25e")
    Scrypt.salsa20_8(&block)
    #expect(hex(littleEndian(block)) == "a41f859c6608cc993b81cacb020cef05044b2181a2fd337dfd7b1c6396682f29b4393168e3c9e6bcfe6bc5b7a06d96bae424cc102c91745c24ad673dc7618f81")
}

@Test func scryptMatchesTheRfc7914EmptyVector() {
    let derived = Scrypt.derive(password: [], salt: [], logN: 4, r: 1, p: 1, length: 64)
    #expect(hex(derived) == "77d6576238657b203b19ca42c18a0497f16b4844e3074ae8dfdffa3fede21442fcd0069ded0948f8326a753a0fc81f17e8d3e0fb2e0d3628cf35e20c38d18906")
}

@Test func thePublishedAgeScryptVectorOpens() throws {
    let file = try vector("scrypt")
    let opened = try AgeFile.decrypt(file.body, passphrase: file.passphrase)
    #expect(SHA256.hex(Data(opened)) == file.payloadHash)
}

@Test func anOutOfRangeWorkFactorIsRefusedBeforeScrypt() throws {
    let started = ContinuousClock.now
    let file = try vector("scrypt_work_factor_23").body
    #expect(throws: AgeError.header) {
        try AgeFile.decrypt(file, passphrase: "password")
    }
    let elapsed = ContinuousClock.now - started
    #expect(elapsed < .milliseconds(200))
}

@Test func aWrongPassphraseDoesNotOpenThePublishedVector() throws {
    let file = try vector("scrypt").body
    #expect(throws: AgeError.passphrase) {
        try AgeFile.decrypt(file, passphrase: "wrong")
    }
}

@Test func ageRoundTripsWithInjectedRandomness() throws {
    var randomness = FixedRandomness(bytes: Array(0..<48))
    let plain = Data("the boiler manual".utf8)
    let file = try AgeFile.encrypt(plain, passphrase: "correct horse", workFactor: 4, randomness: &randomness)
    #expect(AgeFile.isEncrypted(file))
    #expect(try AgeFile.decrypt(file, passphrase: "correct horse") == plain)
    #expect(throws: AgeError.passphrase) {
        try AgeFile.decrypt(file, passphrase: "other")
    }
}

private struct FixedRandomness: Randomness {
    var bytes: [UInt8]
    var cursor = 0
    mutating func nextBytes(count: Int) -> [UInt8] {
        let slice = Array(bytes[cursor..<cursor + count])
        cursor += count
        return slice
    }
}

private struct AgeVector {
    var passphrase: String
    var payloadHash: String
    var body: Data
}

private func vector(_ name: String) throws -> AgeVector {
    let url = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent()
        .appendingPathComponent("Fixtures/age/\(name)")
    let data = try Data(contentsOf: url)
    guard let separator = data.range(of: Data("\n\n".utf8)) else {
        throw AgeError.truncated
    }
    let header = String(decoding: data[..<separator.lowerBound], as: UTF8.self)
    var passphrase = ""
    var payload = ""
    for line in header.split(separator: "\n") {
        let parts = line.split(separator: ":", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
        guard parts.count == 2 else { continue }
        if parts[0] == "passphrase" { passphrase = parts[1] }
        if parts[0] == "payload" { payload = parts[1] }
    }
    return AgeVector(passphrase: passphrase, payloadHash: payload, body: data[separator.upperBound...])
}

private func bytes(_ hexText: String) -> [UInt8] {
    stride(from: 0, to: hexText.count, by: 2).map { index in
        let start = hexText.index(hexText.startIndex, offsetBy: index)
        return UInt8(hexText[start..<hexText.index(start, offsetBy: 2)], radix: 16)!
    }
}

private func words(_ hexText: String) -> [UInt32] {
    let raw = bytes(hexText)
    return stride(from: 0, to: raw.count, by: 4).map { index in
        UInt32(raw[index]) | (UInt32(raw[index + 1]) << 8) | (UInt32(raw[index + 2]) << 16) | (UInt32(raw[index + 3]) << 24)
    }
}

private func littleEndian(_ words: [UInt32]) -> [UInt8] {
    words.flatMap { word in
        [UInt8(word & 0xFF), UInt8((word >> 8) & 0xFF), UInt8((word >> 16) & 0xFF), UInt8((word >> 24) & 0xFF)]
    }
}

private func hex(_ bytes: [UInt8]) -> String {
    let digits = Array("0123456789abcdef".utf8)
    var characters: [UInt8] = []
    for byte in bytes {
        characters.append(digits[Int(byte >> 4)])
        characters.append(digits[Int(byte & 0x0F)])
    }
    return String(bytes: characters, encoding: .utf8) ?? ""
}
