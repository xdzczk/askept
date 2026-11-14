import Foundation

enum StoredZip {
    struct Entry {
        var name: String
        var data: Data
    }

    static func archive(_ entries: [Entry]) -> Data {
        var local = Data()
        var central = Data()
        var offset: UInt32 = 0
        for entry in entries {
            let name = Data(entry.name.utf8)
            let crc = CRC32.checksum(entry.data)
            var header = Data()
            header.append(uint32(0x04034B50))
            header.append(uint16(20))
            header.append(uint16(0))
            header.append(uint16(0))
            header.append(uint16(0))
            header.append(uint16(0))
            header.append(uint32(crc))
            header.append(uint32(UInt32(entry.data.count)))
            header.append(uint32(UInt32(entry.data.count)))
            header.append(uint16(UInt16(name.count)))
            header.append(uint16(0))
            header.append(name)
            local.append(header)
            local.append(entry.data)

            var directory = Data()
            directory.append(uint32(0x02014B50))
            directory.append(uint16(20))
            directory.append(uint16(20))
            directory.append(uint16(0))
            directory.append(uint16(0))
            directory.append(uint16(0))
            directory.append(uint16(0))
            directory.append(uint32(crc))
            directory.append(uint32(UInt32(entry.data.count)))
            directory.append(uint32(UInt32(entry.data.count)))
            directory.append(uint16(UInt16(name.count)))
            directory.append(uint16(0))
            directory.append(uint16(0))
            directory.append(uint16(0))
            directory.append(uint16(0))
            directory.append(uint32(0))
            directory.append(uint32(offset))
            directory.append(name)
            central.append(directory)
            offset += UInt32(header.count + entry.data.count)
        }
        var end = Data()
        end.append(uint32(0x06054B50))
        end.append(uint16(0))
        end.append(uint16(0))
        end.append(uint16(UInt16(entries.count)))
        end.append(uint16(UInt16(entries.count)))
        end.append(uint32(UInt32(central.count)))
        end.append(uint32(offset))
        end.append(uint16(0))
        var output = local
        output.append(central)
        output.append(end)
        return output
    }

    static func extract(_ data: Data) throws -> [Entry] {
        guard data.count >= 22 else { throw ArchiveError.truncated }
        let bytes = [UInt8](data)
        guard let end = findEnd(bytes) else { throw ArchiveError.truncated }
        let count = int(bytes, end + 10, 2)
        let directorySize = int(bytes, end + 12, 4)
        let directoryOffset = int(bytes, end + 16, 4)
        guard directoryOffset + directorySize <= bytes.count else { throw ArchiveError.truncated }
        var cursor = directoryOffset
        var entries: [Entry] = []
        for _ in 0..<count {
            guard cursor + 46 <= bytes.count, uint32(bytes, cursor) == 0x02014B50 else { throw ArchiveError.truncated }
            let method = int(bytes, cursor + 10, 2)
            let compressed = int(bytes, cursor + 20, 4)
            let uncompressed = int(bytes, cursor + 24, 4)
            let nameLength = int(bytes, cursor + 28, 2)
            let extra = int(bytes, cursor + 30, 2)
            let comment = int(bytes, cursor + 32, 2)
            let localOffset = int(bytes, cursor + 42, 4)
            let nameStart = cursor + 46
            guard nameStart + nameLength <= bytes.count else { throw ArchiveError.truncated }
            let name = String(bytes: bytes[nameStart..<(nameStart + nameLength)], encoding: .utf8) ?? ""
            try validate(name)
            guard method == 0, compressed == uncompressed else { throw ArchiveError.unexpectedEntry }
            guard localOffset + 30 <= bytes.count else { throw ArchiveError.truncated }
            let localName = int(bytes, localOffset + 26, 2)
            let localExtra = int(bytes, localOffset + 28, 2)
            let dataStart = localOffset + 30 + localName + localExtra
            let dataEnd = dataStart + uncompressed
            guard dataEnd <= bytes.count else { throw ArchiveError.truncated }
            let payload = Data(bytes[dataStart..<dataEnd])
            if CRC32.checksum(payload) != uint32(bytes, cursor + 16) { throw ArchiveError.alteredBlob }
            entries.append(Entry(name: name, data: payload))
            cursor = nameStart + nameLength + extra + comment
        }
        return entries
    }

    private static func validate(_ name: String) throws {
        if name.hasPrefix("/") || name.contains("..") || name.contains("\\") { throw ArchiveError.pathTraversal }
    }

    private static func findEnd(_ bytes: [UInt8]) -> Int? {
        var index = bytes.count - 22
        while index >= 0 {
            if uint32(bytes, index) == 0x06054B50 { return index }
            index -= 1
        }
        return nil
    }

    private static func uint32(_ bytes: [UInt8], _ index: Int) -> UInt32 {
        UInt32(bytes[index]) | (UInt32(bytes[index + 1]) << 8) | (UInt32(bytes[index + 2]) << 16) | (UInt32(bytes[index + 3]) << 24)
    }

    private static func int(_ bytes: [UInt8], _ index: Int, _ length: Int) -> Int {
        var value = 0
        for offset in 0..<length {
            value |= Int(bytes[index + offset]) << (8 * offset)
        }
        return value
    }

    private static func uint16(_ value: UInt16) -> Data {
        Data([UInt8(value & 0xFF), UInt8(value >> 8)])
    }

    private static func uint32(_ value: UInt32) -> Data {
        Data([
            UInt8(value & 0xFF),
            UInt8((value >> 8) & 0xFF),
            UInt8((value >> 16) & 0xFF),
            UInt8((value >> 24) & 0xFF),
        ])
    }
}

enum CRC32 {
    static func checksum(_ data: Data) -> UInt32 {
        var crc: UInt32 = 0xFFFF_FFFF
        for byte in data {
            crc ^= UInt32(byte)
            for _ in 0..<8 {
                if crc & 1 == 1 {
                    crc = (crc >> 1) ^ 0xEDB8_8320
                } else {
                    crc >>= 1
                }
            }
        }
        return ~crc
    }
}
