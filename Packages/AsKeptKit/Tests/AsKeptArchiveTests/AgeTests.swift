@testable import AsKeptArchive
import AsKeptCore
import Foundation
import Testing

@Test func thePublishedAgeScryptVectorOpens() throws {
    let file = try vector("scrypt")
    let opened = try AgeFile.decrypt(file.body, passphrase: file.passphrase)
    #expect(SHA256.hex(Data(opened)) == file.payloadHash)
}

@Test func anOutOfRangeWorkFactorIsRefusedBeforeScrypt() throws {
    let file = try vector("scrypt_work_factor_23").body
    #expect(throws: AgeError.workFactor) {
        try AgeFile.decrypt(file, passphrase: "password")
    }
    var justOverBudget = Data(file)
    let factor = try #require(justOverBudget.range(of: Data(" 23\n".utf8)))
    justOverBudget.replaceSubrange(factor, with: Data(" 19\n".utf8))
    #expect(throws: AgeError.workFactor) {
        try AgeFile.decrypt(justOverBudget, passphrase: "password")
    }
}

@Test func aWrongPassphraseDoesNotOpenThePublishedVector() throws {
    let file = try vector("scrypt_no_match")
    #expect(throws: AgeError.passphrase) {
        try AgeFile.decrypt(file.body, passphrase: file.passphrase)
    }
}

@Test func aScryptMemoryFailureReturnsAnAgeError() {
    #expect(throws: AgeError.keyDerivation) {
        try AgeFile.wrappingKey(passphrase: "phrase", salt: Data(repeating: 0, count: 16),
                                workFactor: AgeFile.defaultWorkFactor, memoryLimit: 1)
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

@Test(arguments: [0, 1, 65_536, 65_537, 131_072])
func ageAuthenticatesTheFinalChunk(count: Int) throws {
    var randomness = FixedRandomness(bytes: Array(0..<48))
    let plain = Data(repeating: 42, count: count)
    let file = try AgeFile.encrypt(plain, passphrase: "phrase", workFactor: 4, randomness: &randomness)
    #expect(try AgeFile.decrypt(file, passphrase: "phrase") == plain)
    #expect(throws: AgeError.self) {
        try AgeFile.decrypt(file.dropLast(), passphrase: "phrase")
    }

    let end = try #require(file.range(of: Data("\n--- ".utf8)))
    let headerEnd = try #require(file[end.upperBound...].firstIndex(of: 10))
    #expect(throws: AgeError.truncated) {
        try AgeFile.decrypt(file.prefix(headerEnd + 1 + 16), passphrase: "phrase")
    }
}

@Test func streamingAgeFailureDoesNotPublishPartialPlaintext() throws {
    let directory = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { do { try FileManager.default.removeItem(at: directory) } catch {} }
    let source = directory.appendingPathComponent("source")
    let output = directory.appendingPathComponent("output")
    var randomness = FixedRandomness(bytes: Array(0..<48))
    let cipher = try AgeFile.encrypt(Data(repeating: 42, count: 131_073), passphrase: "phrase",
                                     workFactor: 4, randomness: &randomness)
    try cipher.dropLast().write(to: source)
    #expect(throws: AgeError.self) {
        try AgeFile.decrypt(from: source, to: output, passphrase: "phrase")
    }
    #expect(!FileManager.default.fileExists(atPath: output.path))
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path) == ["source"])

    let prior = Data("prior destination".utf8)
    try prior.write(to: output)
    #expect(throws: AgeError.self) {
        try AgeFile.decrypt(from: source, to: output, passphrase: "phrase")
    }
    try cipher.write(to: source)
    #expect(throws: AgeError.passphrase) {
        try AgeFile.decrypt(from: source, to: output, passphrase: "wrong")
    }
    #expect(throws: (any Error).self) {
        try AgeFile.decrypt(from: source, to: output, passphrase: "phrase")
    }
    var secondRandomness = FixedRandomness(bytes: Array(0..<48))
    #expect(throws: (any Error).self) {
        try AgeFile.encrypt(from: source, to: output, passphrase: "phrase", workFactor: 4,
                            randomness: &secondRandomness)
    }
    #expect(try Data(contentsOf: output) == prior)
    #expect(try FileManager.default.contentsOfDirectory(atPath: directory.path).sorted() == ["output", "source"])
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
