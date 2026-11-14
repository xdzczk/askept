import AsKeptCore
import Foundation

public enum AgeError: Error, Equatable {
    case emptyPassphrase
    case workFactor
    case header
    case passphrase
    case truncated
}

/// An age v1 file with a single scrypt passphrase recipient.
///
/// The work factor is the base-2 logarithm age writes in the header. Values outside 1...22 are
/// refused before scrypt runs. 22 is the upper limit this reader will spend memory on.
public enum AgeFile {
    public static let minimumWorkFactor = 1
    public static let maximumWorkFactor = 22
    /// The age work-factor logarithm. Release builds use 18, the same cost the age tool uses.
    /// Debug builds use 14 so an export stays a few seconds while the compiler has optimisation off.
    /// Either value is a normal age file.
    #if DEBUG
    public static let defaultWorkFactor = 14
    #else
    public static let defaultWorkFactor = 18
    #endif

    public static func isEncrypted(_ data: Data) -> Bool {
        data.starts(with: Data("age-encryption.org/v1\n".utf8))
    }

    public static func encrypt(
        _ plaintext: Data,
        passphrase: String,
        workFactor: Int = defaultWorkFactor,
        randomness: inout some Randomness
    ) throws -> Data {
        guard passphrase.isEmpty == false else { throw AgeError.emptyPassphrase }
        guard (minimumWorkFactor...maximumWorkFactor).contains(workFactor) else { throw AgeError.workFactor }
        let fileKey = randomness.nextBytes(count: 16)
        let salt = randomness.nextBytes(count: 16)
        let nonce = randomness.nextBytes(count: 16)
        let wrapped = wrap(fileKey: fileKey, passphrase: Array(passphrase.utf8), salt: salt, workFactor: workFactor)
        let header = headerText(salt: salt, workFactor: workFactor, wrapped: wrapped, fileKey: fileKey)
        return header + stream(plaintext: Array(plaintext), fileKey: fileKey, nonce: nonce)
    }

    public static func decrypt(_ data: Data, passphrase: String) throws -> Data {
        guard passphrase.isEmpty == false else { throw AgeError.emptyPassphrase }
        let parsed = try parse(data)
        // The work factor, the salt, and the body length are checked before this call.
        let fileKey = try unwrap(
            wrapped: parsed.wrapped,
            passphrase: Array(passphrase.utf8),
            salt: parsed.salt,
            workFactor: parsed.workFactor
        )
        let macKey = HKDFSHA256.derive(inputKey: fileKey, salt: [], info: Array("header".utf8))
        let mac = HMACSHA256.authenticate(key: macKey, message: Array(parsed.macPrefix))
        guard constantTimeEqual(mac, parsed.mac) else { throw AgeError.header }
        return Data(try openStream(parsed.payload, fileKey: fileKey))
    }

    private struct Parsed {
        var salt: [UInt8]
        var workFactor: Int
        var wrapped: [UInt8]
        var macPrefix: Data
        var mac: [UInt8]
        var payload: [UInt8]
    }

    /// Rejects a malformed header, including an out-of-range work factor, before scrypt.
    private static func parse(_ data: Data) throws -> Parsed {
        guard isEncrypted(data) else { throw AgeError.header }
        var offset = data.startIndex
        func line() throws -> Range<Data.Index> {
            guard let newline = data[offset...].firstIndex(of: 0x0A) else { throw AgeError.truncated }
            let range = offset..<newline
            offset = data.index(after: newline)
            return range
        }
        let version = try line()
        guard data[version] == Data("age-encryption.org/v1".utf8) else { throw AgeError.header }
        var stanzas = 0
        var salt: [UInt8] = []
        var workFactor = 0
        var wrapped: [UInt8] = []
        while offset < data.endIndex {
            let text = try line()
            if data[text].starts(with: Data("---".utf8)) {
                guard stanzas == 1 else { throw AgeError.header }
                guard text.count > 4, data[data.index(text.lowerBound, offsetBy: 3)] == 0x20 else { throw AgeError.header }
                let encoded = String(decoding: data[data.index(text.lowerBound, offsetBy: 4)..<text.upperBound], as: UTF8.self)
                guard let mac = canonicalBase64(encoded), mac.count == 32 else { throw AgeError.header }
                let prefixEnd = data.index(text.lowerBound, offsetBy: 3)
                return Parsed(
                    salt: salt,
                    workFactor: workFactor,
                    wrapped: wrapped,
                    macPrefix: data[..<prefixEnd],
                    mac: mac,
                    payload: Array(data[offset...])
                )
            }
            guard data[text].starts(with: Data("-> ".utf8)) else { throw AgeError.header }
            stanzas += 1
            guard stanzas == 1 else { throw AgeError.header }
            let arguments = String(decoding: data[text].dropFirst(3), as: UTF8.self).split(separator: " ", omittingEmptySubsequences: false)
            guard arguments.count == 3, arguments[0] == "scrypt" else { throw AgeError.header }
            guard let decodedSalt = canonicalBase64(String(arguments[1])), decodedSalt.count == 16 else { throw AgeError.header }
            guard let factor = workFactorArgument(String(arguments[2])) else { throw AgeError.header }
            var body = ""
            while true {
                let bodyLine = try line()
                let decoded = String(decoding: data[bodyLine], as: UTF8.self)
                guard decoded.utf8.allSatisfy({ base64Alphabet.contains($0) }), decoded.count <= 64 else { throw AgeError.header }
                body += decoded
                if decoded.count < 64 { break }
            }
            guard let decodedBody = canonicalBase64(body), decodedBody.count == 32 else { throw AgeError.header }
            salt = decodedSalt
            workFactor = factor
            wrapped = decodedBody
        }
        throw AgeError.truncated
    }

    /// A decimal work factor with no leading zero, inside the range this reader will compute.
    private static func workFactorArgument(_ text: String) -> Int? {
        guard text.range(of: #"^[1-9][0-9]*$"#, options: .regularExpression) != nil else { return nil }
        guard let value = Int(text), (minimumWorkFactor...maximumWorkFactor).contains(value) else {
            return nil
        }
        return value
    }

    private static func wrap(fileKey: [UInt8], passphrase: [UInt8], salt: [UInt8], workFactor: Int) -> [UInt8] {
        let key = wrappingKey(passphrase: passphrase, salt: salt, workFactor: workFactor)
        let box = ChaChaPoly.seal(key: key, nonce: [UInt8](repeating: 0, count: 12), plaintext: fileKey)
        return box.ciphertext + box.tag
    }

    private static func unwrap(wrapped: [UInt8], passphrase: [UInt8], salt: [UInt8], workFactor: Int) throws -> [UInt8] {
        guard wrapped.count == 32 else { throw AgeError.header }
        let key = wrappingKey(passphrase: passphrase, salt: salt, workFactor: workFactor)
        let box = ChaChaPoly.Box(ciphertext: Array(wrapped.prefix(16)), tag: Array(wrapped.suffix(16)))
        guard let fileKey = ChaChaPoly.open(key: key, nonce: [UInt8](repeating: 0, count: 12), box: box), fileKey.count == 16 else {
            throw AgeError.passphrase
        }
        return fileKey
    }

    private static func wrappingKey(passphrase: [UInt8], salt: [UInt8], workFactor: Int) -> [UInt8] {
        var labeled = Array("age-encryption.org/v1/scrypt".utf8)
        labeled.append(contentsOf: salt)
        return Scrypt.derive(password: passphrase, salt: labeled, logN: workFactor, r: 8, p: 1, length: 32)
    }

    private static func headerText(salt: [UInt8], workFactor: Int, wrapped: [UInt8], fileKey: [UInt8]) -> Data {
        let stanza = "-> scrypt \(base64(salt)) \(workFactor)\n\(base64(wrapped))\n"
        var prefix = Data("age-encryption.org/v1\n".utf8)
        prefix.append(Data(stanza.utf8))
        prefix.append(Data("---".utf8))
        let macKey = HKDFSHA256.derive(inputKey: fileKey, salt: [], info: Array("header".utf8))
        let mac = HMACSHA256.authenticate(key: macKey, message: Array(prefix))
        prefix.append(Data(" \(base64(mac))\n".utf8))
        return prefix
    }

    private static func stream(plaintext: [UInt8], fileKey: [UInt8], nonce: [UInt8]) -> Data {
        let key = HKDFSHA256.derive(inputKey: fileKey, salt: nonce, info: Array("payload".utf8))
        var output = Data(nonce)
        let chunkSize = 64 * 1024
        if plaintext.isEmpty {
            output.append(contentsOf: chunk(key: key, counter: 0, final: true, plaintext: []))
            return output
        }
        var offset = 0
        var counter = 0
        while offset < plaintext.count {
            let end = min(offset + chunkSize, plaintext.count)
            let final = end == plaintext.count
            output.append(contentsOf: chunk(key: key, counter: counter, final: final, plaintext: Array(plaintext[offset..<end])))
            offset = end
            counter += 1
        }
        return output
    }

    private static func openStream(_ payload: [UInt8], fileKey: [UInt8]) throws -> [UInt8] {
        guard payload.count >= 16 else { throw AgeError.truncated }
        let nonce = Array(payload.prefix(16))
        let key = HKDFSHA256.derive(inputKey: fileKey, salt: nonce, info: Array("payload".utf8))
        let chunkSize = 64 * 1024
        var offset = 16
        var counter = 0
        var plaintext: [UInt8] = []
        while offset < payload.count {
            let remaining = payload.count - offset
            let final = remaining <= chunkSize + 16
            let body = final ? remaining - 16 : chunkSize
            guard body >= 0, offset + body + 16 <= payload.count else { throw AgeError.truncated }
            let ciphertext = Array(payload[offset..<offset + body])
            let tag = Array(payload[offset + body..<offset + body + 16])
            guard let opened = ChaChaPoly.open(
                key: key,
                nonce: chunkNonce(counter: counter, final: final),
                box: ChaChaPoly.Box(ciphertext: ciphertext, tag: tag)
            ) else { throw AgeError.header }
            plaintext.append(contentsOf: opened)
            offset += body + 16
            counter += 1
            if final { break }
        }
        guard offset == payload.count else { throw AgeError.truncated }
        return plaintext
    }

    private static func chunk(key: [UInt8], counter: Int, final: Bool, plaintext: [UInt8]) -> [UInt8] {
        let box = ChaChaPoly.seal(key: key, nonce: chunkNonce(counter: counter, final: final), plaintext: plaintext)
        return box.ciphertext + box.tag
    }

    private static func chunkNonce(counter: Int, final: Bool) -> [UInt8] {
        var nonce = [UInt8](repeating: 0, count: 12)
        var value = counter
        for index in stride(from: 10, through: 0, by: -1) {
            nonce[index] = UInt8(value & 0xFF)
            value >>= 8
        }
        nonce[11] = final ? 1 : 0
        return nonce
    }

    private static let base64Alphabet = Set("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)

    private static func canonicalBase64(_ text: String) -> [UInt8]? {
        guard text.utf8.allSatisfy({ base64Alphabet.contains($0) }) else { return nil }
        guard let decoded = decodeBase64(text) else { return nil }
        guard base64(decoded) == text else { return nil }
        return decoded
    }

    private static func base64(_ bytes: [UInt8]) -> String {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)
        var output: [UInt8] = []
        var index = 0
        while index + 3 <= bytes.count {
            let value = (UInt32(bytes[index]) << 16) | (UInt32(bytes[index + 1]) << 8) | UInt32(bytes[index + 2])
            output.append(alphabet[Int((value >> 18) & 63)])
            output.append(alphabet[Int((value >> 12) & 63)])
            output.append(alphabet[Int((value >> 6) & 63)])
            output.append(alphabet[Int(value & 63)])
            index += 3
        }
        let rest = bytes.count - index
        if rest == 1 {
            let value = UInt32(bytes[index]) << 16
            output.append(alphabet[Int((value >> 18) & 63)])
            output.append(alphabet[Int((value >> 12) & 63)])
        } else if rest == 2 {
            let value = (UInt32(bytes[index]) << 16) | (UInt32(bytes[index + 1]) << 8)
            output.append(alphabet[Int((value >> 18) & 63)])
            output.append(alphabet[Int((value >> 12) & 63)])
            output.append(alphabet[Int((value >> 6) & 63)])
        }
        return String(bytes: output, encoding: .utf8) ?? ""
    }

    private static func decodeBase64(_ text: String) -> [UInt8]? {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/".utf8)
        var map = [UInt8: Int]()
        for (index, byte) in alphabet.enumerated() { map[byte] = index }
        var bits = 0
        var value = 0
        var output: [UInt8] = []
        for byte in text.utf8 {
            guard let digit = map[byte] else { return nil }
            value = (value << 6) | digit
            bits += 6
            if bits >= 8 {
                bits -= 8
                output.append(UInt8((value >> bits) & 0xFF))
            }
        }
        if bits > 0, (value & ((1 << bits) - 1)) != 0 { return nil }
        return output
    }

    private static func constantTimeEqual(_ left: [UInt8], _ right: [UInt8]) -> Bool {
        guard left.count == right.count else { return false }
        var difference: UInt8 = 0
        for index in left.indices { difference |= left[index] ^ right[index] }
        return difference == 0
    }
}
