import AsKeptCore
import CryptoExtras
import Foundation
#if canImport(CryptoKit)
import CryptoKit
private typealias AgeSHA256 = CryptoKit.SHA256
#else
import Crypto
private typealias AgeSHA256 = Crypto.SHA256
#endif

public enum AgeError: Error, Equatable {
    case emptyPassphrase
    case workFactor
    case keyDerivation
    case header
    case passphrase
    case truncated
}

/// Binary age v1 with one scrypt passphrase recipient.
public enum AgeFile {
    public static let minimumWorkFactor = 1
    // scrypt's main allocation is 128 * r * 2^logN bytes. At r = 8, 18 costs
    // 256 MiB and matches the reference CLI's default. Higher costs are rejected.
    public static let maximumWorkFactor = 18
    public static let defaultWorkFactor = 18

    private static let version = Data("age-encryption.org/v1\n".utf8)
    private static let chunkSize = 64 * 1024
    private static let tagSize = 16
    private static let kdfLock = NSLock()
    static let kdfMemoryLimit = 257 * 1024 * 1024

    public static func isEncrypted(_ data: Data) -> Bool { data.starts(with: version) }

    public static func isEncrypted(at url: URL) throws -> Bool {
        let input = try openInput(url)
        defer { input.closeFile() }
        return isEncrypted(try read(input, count: version.count))
    }

    public static func encrypt(
        _ plaintext: Data,
        passphrase: String,
        workFactor: Int = defaultWorkFactor,
        randomness: inout some Randomness
    ) throws -> Data {
        var output = Data()
        try seal(passphrase: passphrase, workFactor: workFactor, randomness: &randomness,
                 read: reader(for: plaintext), write: { output.append($0) })
        return output
    }

    public static func decrypt(_ data: Data, passphrase: String) throws -> Data {
        var output = Data()
        try open(passphrase: passphrase, read: reader(for: data), write: { output.append($0) })
        return output
    }

    public static func encrypt(
        from source: URL,
        to destination: URL,
        passphrase: String,
        workFactor: Int = defaultWorkFactor,
        randomness: inout some Randomness
    ) throws {
        try transform(from: source, to: destination) { read, write in
            try seal(passphrase: passphrase, workFactor: workFactor, randomness: &randomness, read: read, write: write)
        }
    }

    public static func decrypt(from source: URL, to destination: URL, passphrase: String) throws {
        try transform(from: source, to: destination) { read, write in
            try open(passphrase: passphrase, read: read, write: write)
        }
    }

    private static func seal(
        passphrase: String,
        workFactor: Int,
        randomness: inout some Randomness,
        read: (Int) throws -> Data,
        write: (Data) throws -> Void
    ) throws {
        guard !passphrase.isEmpty else { throw AgeError.emptyPassphrase }
        let fileKey = Data(randomness.nextBytes(count: 16))
        let salt = Data(randomness.nextBytes(count: 16))
        let nonce = Data(randomness.nextBytes(count: 16))
        guard fileKey.count == 16, nonce.count == 16 else { throw AgeError.header }
        let wrapKey = try wrappingKey(passphrase: passphrase, salt: salt, workFactor: workFactor)
        let wrapped = try ChaChaPoly.seal(fileKey, using: wrapKey, nonce: chunkNonce(0, final: false))
        var header = version
        header.append(Data("-> scrypt \(base64(salt)) \(workFactor)\n\(base64(wrapped.ciphertext + wrapped.tag))\n---".utf8))
        let mac = HMAC<AgeSHA256>.authenticationCode(for: header, using: key(fileKey, label: "header"))
        header.append(Data(" \(base64(Data(mac)))\n".utf8))
        try write(header)
        try write(nonce)

        let payloadKey = key(fileKey, salt: nonce, label: "payload")
        var counter: UInt64 = 0
        var chunk = try read(chunkSize)
        while true {
            let next = try read(chunkSize)
            let final = next.isEmpty
            let box = try ChaChaPoly.seal(chunk, using: payloadKey, nonce: chunkNonce(counter, final: final))
            try write(box.ciphertext + box.tag)
            if final { break }
            chunk = next
            counter += 1
        }
    }

    private static func open(
        passphrase: String,
        read: (Int) throws -> Data,
        write: (Data) throws -> Void
    ) throws {
        guard !passphrase.isEmpty else { throw AgeError.emptyPassphrase }
        let versionLine = try read(version.count)
        guard versionLine == version else { throw AgeError.header }
        let stanza = try line(read)
        let body = try line(read)
        let end = try line(read)
        let args = String(decoding: stanza.dropLast(), as: UTF8.self).split(separator: " ", omittingEmptySubsequences: false)
        guard args.count == 4, args[0] == "->", args[1] == "scrypt",
              let salt = rawBase64(args[2]), salt.count == 16,
              let wrapped = rawBase64(String(decoding: body.dropLast(), as: UTF8.self)), wrapped.count == 32,
              end.starts(with: Data("--- ".utf8)),
              let mac = rawBase64(String(decoding: end.dropFirst(4).dropLast(), as: UTF8.self)), mac.count == 32
        else { throw AgeError.header }
        guard let workFactor = Int(args[3]), String(workFactor) == args[3] else { throw AgeError.header }
        let wrapKey = try wrappingKey(passphrase: passphrase, salt: salt, workFactor: workFactor)
        let wrapBox = try ChaChaPoly.SealedBox(nonce: chunkNonce(0, final: false),
                                             ciphertext: wrapped.prefix(16), tag: wrapped.suffix(16))
        let fileKey: Data
        do { fileKey = try ChaChaPoly.open(wrapBox, using: wrapKey) }
        catch { throw AgeError.passphrase }

        let prefix = versionLine + stanza + body + end.prefix(3)
        guard HMAC<AgeSHA256>.isValidAuthenticationCode(mac, authenticating: prefix, using: key(fileKey, label: "header"))
        else { throw AgeError.header }

        let nonce = try read(16)
        guard nonce.count == 16 else { throw AgeError.truncated }
        let payloadKey = key(fileKey, salt: nonce, label: "payload")
        var counter: UInt64 = 0
        var chunk = try read(chunkSize + tagSize)
        while true {
            let next = try read(chunkSize + tagSize)
            let final = next.isEmpty
            guard chunk.count >= tagSize, !(final && counter > 0 && chunk.count == tagSize)
            else { throw AgeError.truncated }
            let box = try ChaChaPoly.SealedBox(nonce: chunkNonce(counter, final: final),
                                             ciphertext: chunk.dropLast(tagSize), tag: chunk.suffix(tagSize))
            let plaintext: Data
            do { plaintext = try ChaChaPoly.open(box, using: payloadKey) }
            catch { throw AgeError.header }
            try write(plaintext)
            if final { break }
            chunk = next
            counter += 1
        }
    }

    static func wrappingKey(
        passphrase: String, salt: Data, workFactor: Int, memoryLimit: Int = kdfMemoryLimit
    ) throws -> SymmetricKey {
        guard (minimumWorkFactor...maximumWorkFactor).contains(workFactor) else { throw AgeError.workFactor }
        guard !passphrase.isEmpty else { throw AgeError.emptyPassphrase }
        guard salt.count == 16 else { throw AgeError.header }
        let labeledSalt = Data("age-encryption.org/v1/scrypt".utf8) + salt
        // Serialize derivations so concurrent callers cannot multiply the memory budget.
        return try kdfLock.withLock {
            do {
                return try KDF.Scrypt.deriveKey(
                    from: Data(passphrase.utf8), salt: labeledSalt, outputByteCount: 32,
                    rounds: 1 << workFactor, blockSize: 8, parallelism: 1, maxMemory: memoryLimit
                )
            } catch {
                // Swift Crypto throws when scrypt cannot allocate or fit its scratch memory.
                throw AgeError.keyDerivation
            }
        }
    }

    private static func key(_ fileKey: Data, salt: Data = Data(), label: String) -> SymmetricKey {
        HKDF<AgeSHA256>.deriveKey(inputKeyMaterial: SymmetricKey(data: fileKey),
                                     salt: salt, info: Data(label.utf8), outputByteCount: 32)
    }

    private static func chunkNonce(_ counter: UInt64, final: Bool) throws -> ChaChaPoly.Nonce {
        var nonce = [UInt8](repeating: 0, count: 3)
        withUnsafeBytes(of: counter.bigEndian) { nonce.append(contentsOf: $0) }
        nonce.append(final ? 1 : 0)
        return try ChaChaPoly.Nonce(data: nonce)
    }

    private static func line(_ read: (Int) throws -> Data) throws -> Data {
        var result = Data()
        for _ in 0..<65 {
            guard let byte = try read(1).first else { throw AgeError.truncated }
            result.append(byte)
            if byte == 0x0A { return result }
        }
        throw AgeError.header
    }

    private static func base64(_ data: Data) -> String {
        String(data.base64EncodedString().prefix { $0 != "=" })
    }

    private static func rawBase64(_ text: some StringProtocol) -> Data? {
        let padding = String(repeating: "=", count: (4 - text.utf8.count % 4) % 4)
        guard let data = Data(base64Encoded: String(text) + padding), base64(data) == text else { return nil }
        return data
    }

    private static func reader(for data: Data) -> (Int) -> Data {
        var offset = data.startIndex
        return { count in
            let end = offset + min(count, data.endIndex - offset)
            defer { offset = end }
            return data[offset..<end]
        }
    }

    private static func read(_ input: FileHandle, count: Int) throws -> Data {
        var result = Data()
        while result.count < count,
              let next = try input.read(upToCount: count - result.count), !next.isEmpty {
            result.append(next)
        }
        return result
    }

    private static func transform(
        from source: URL,
        to destination: URL,
        _ operation: ((Int) throws -> Data, (Data) throws -> Void) throws -> Void
    ) throws {
        let input = try openInput(source)
        defer { try? input.close() }
        let workspace = try ArchiveWorkspace(near: destination, prefix: ".age-")
        let size = try input.seekToEnd()
        try input.seek(toOffset: 0)
        // Also covers an encrypted output, which adds a small header and a tag per chunk.
        let overhead = 256 + (size / UInt64(chunkSize) + 1) * UInt64(tagSize)
        try ArchiveWorkspace.requireSpace(for: [size, overhead], at: workspace.url)
        let temporary = workspace.url.appendingPathComponent("output")
        try Data().write(to: temporary, options: .withoutOverwriting)
        let output = try FileHandle(forWritingTo: temporary)
        do {
            try operation({ try read(input, count: $0) }, { try output.write(contentsOf: $0) })
            try output.synchronize()
            try output.close()
            try input.close()
        } catch {
            try? output.close()
            throw error
        }
        try workspace.publishOutput(to: destination)
    }

    private static func openInput(_ url: URL) throws -> FileHandle {
        guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
            throw ArchiveError.unexpectedEntry
        }
        return try FileHandle(forReadingFrom: url)
    }
}
