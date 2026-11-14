import AsKeptCore
import Foundation

enum HMACSHA256 {
    static func authenticate(key: [UInt8], message: [UInt8]) -> [UInt8] {
        let block = 64
        var secret = key.count > block ? SHA256.digest(Data(key)) : key
        if secret.count < block {
            secret.append(contentsOf: [UInt8](repeating: 0, count: block - secret.count))
        }
        var inner = secret.map { $0 ^ 0x36 }
        inner.append(contentsOf: message)
        var outer = secret.map { $0 ^ 0x5C }
        outer.append(contentsOf: SHA256.digest(Data(inner)))
        return SHA256.digest(Data(outer))
    }
}

enum HKDFSHA256 {
    /// HKDF-SHA-256 from RFC 5869. An empty salt is the 32 zero bytes the extract step specifies.
    static func derive(inputKey: [UInt8], salt: [UInt8], info: [UInt8], length: Int = 32) -> [UInt8] {
        let extractSalt = salt.isEmpty ? [UInt8](repeating: 0, count: 32) : salt
        let pseudorandom = HMACSHA256.authenticate(key: extractSalt, message: inputKey)
        var output: [UInt8] = []
        var previous: [UInt8] = []
        var counter: UInt8 = 1
        while output.count < length {
            var message = previous
            message.append(contentsOf: info)
            message.append(counter)
            previous = HMACSHA256.authenticate(key: pseudorandom, message: message)
            output.append(contentsOf: previous)
            counter += 1
        }
        return Array(output.prefix(length))
    }
}
