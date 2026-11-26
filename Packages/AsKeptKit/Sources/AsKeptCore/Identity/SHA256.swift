import Foundation
#if canImport(CryptoKit)
import CryptoKit
private typealias PlatformSHA256 = CryptoKit.SHA256
#else
import Crypto
private typealias PlatformSHA256 = Crypto.SHA256
#endif

/// The content identifier shared by the record, blob store, and archive.
public struct SHA256 {
    private var hasher = PlatformSHA256()

    public init() {}

    public mutating func update(_ data: Data) { hasher.update(data: data) }

    public func hexDigest() -> String { Self.hexBytes(hasher.finalize()) }

    public static func digest(_ data: Data) -> [UInt8] { Array(PlatformSHA256.hash(data: data)) }

    public static func hex(_ data: Data) -> String { hexBytes(PlatformSHA256.hash(data: data)) }

    private static func hexBytes(_ bytes: some Sequence<UInt8>) -> String {
        let digits = Array("0123456789abcdef".utf8)
        var characters: [UInt8] = []
        characters.reserveCapacity(64)
        for byte in bytes {
            characters.append(digits[Int(byte >> 4)])
            characters.append(digits[Int(byte & 0x0F)])
        }
        return String(decoding: characters, as: UTF8.self)
    }
}
