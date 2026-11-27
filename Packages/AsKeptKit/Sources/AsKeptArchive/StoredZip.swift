import Foundation
import Miniz

final class StoredZip {
    struct Entry {
        let name: String
        let data: Data
    }

    struct Member {
        let name: String
        let index: UInt32
        let size: UInt64
        let offset: UInt64
    }

    private var zip = mz_zip_archive()
    private let reading: Bool
    private let headerFile: FileHandle?
    private let directory: ZipDirectory?
    static let chunkSize = 64 * 1024

    init(at url: URL, reading: Bool, forceZIP64: Bool = false) throws {
        self.reading = reading
        if reading {
            let file = try FileHandle(forReadingFrom: url)
            headerFile = file
            directory = try ZipDirectory.read(file)
            guard mz_zip_reader_init_file(&zip, url.path, UInt32(MZ_ZIP_FLAG_DO_NOT_SORT_CENTRAL_DIRECTORY.rawValue)) != 0
            else { throw ArchiveError.truncated }
            guard let directory, mz_zip_reader_get_num_files(&zip) == directory.entries,
                  zip.m_central_directory_file_ofs == directory.offset else {
                mz_zip_reader_end(&zip)
                throw ArchiveError.unexpectedEntry
            }
        } else {
            headerFile = nil
            directory = nil
            let flags = forceZIP64 ? UInt32(MZ_ZIP_FLAG_WRITE_ZIP64.rawValue) : 0
            guard mz_zip_writer_init_file_v2(&zip, url.path, 0, flags) != 0 else { throw ArchiveError.unexpectedEntry }
        }
    }

    deinit {
        if reading {
            mz_zip_reader_end(&zip)
        } else {
            mz_zip_writer_end(&zip)
        }
    }

    func add(_ entry: Entry) throws {
        let flags = UInt32(MZ_ZIP_FLAG_WRITE_HEADER_SET_SIZE.rawValue)
        let added = entry.data.withUnsafeBytes { bytes in
            var source = bytes
            return mz_zip_writer_add_read_buf_callback(&zip, entry.name, { context, offset, destination, count in
                guard let context, let destination else { return 0 }
                let source = context.assumingMemoryBound(to: UnsafeRawBufferPointer.self).pointee
                guard let start = Int(exactly: offset), start < source.count, let base = source.baseAddress else { return 0 }
                let length = min(count, source.count - start)
                destination.copyMemory(from: base.advanced(by: start), byteCount: length)
                return length
            }, &source, UInt64(bytes.count), nil, nil, 0, flags, nil, 0, nil, 0)
        }
        guard added != 0 else { throw ArchiveError.unexpectedEntry }
    }

    func addFile(_ source: URL, name: String, size: UInt64) throws {
        guard let file = fopen(source.path, "rb") else { throw ArchiveError.missingBlob }
        defer { fclose(file) }
        let flags = UInt32(MZ_ZIP_FLAG_WRITE_HEADER_SET_SIZE.rawValue)
        guard mz_zip_writer_add_cfile(&zip, name, file, size, nil, nil, 0, flags, nil, 0, nil, 0) != 0
        else { throw ArchiveError.alteredBlob }
    }

    func finish() throws {
        guard mz_zip_writer_finalize_archive(&zip) != 0, mz_zip_writer_end(&zip) != 0
        else { throw ArchiveError.unexpectedEntry }
    }

    func members() throws -> [Member] {
        guard let headerFile, let directory else { throw ArchiveError.unexpectedEntry }
        var ranges: [Range<UInt64>] = []
        let members = try (0..<mz_zip_reader_get_num_files(&zip)).map { index -> Member in
            var stat = mz_zip_archive_file_stat()
            guard mz_zip_reader_file_stat(&zip, index, &stat) != 0 else { throw ArchiveError.truncated }
            // Only regular stored entries. Unix file type zero is used by a number of ZIP writers.
            let unixType = (stat.m_external_attr >> 16) & 0o170000
            guard stat.m_method == 0, stat.m_comp_size == stat.m_uncomp_size,
                  stat.m_is_supported != 0, stat.m_is_encrypted == 0, stat.m_is_directory == 0,
                  unixType == 0 || unixType == 0o100000,
                  stat.m_bit_flag & ~0x0800 == 0 else { throw ArchiveError.unexpectedEntry }
            let count = mz_zip_reader_get_filename(&zip, index, nil, 0)
            guard (2...256).contains(count) else { throw ArchiveError.unexpectedEntry }
            var nameBytes = [CChar](repeating: 0, count: Int(count))
            guard mz_zip_reader_get_filename(&zip, index, &nameBytes, count) == count,
                  !nameBytes.dropLast().contains(0),
                  let name = String(bytes: nameBytes.dropLast().map { UInt8(bitPattern: $0) }, encoding: .utf8)
            else { throw ArchiveError.unexpectedEntry }
            if name.hasPrefix("/") || name.contains("\\") || name.split(separator: "/").contains("..") {
                throw ArchiveError.pathTraversal
            }
            let offset = stat.m_local_header_ofs
            guard offset <= directory.offset, directory.offset - offset >= 30 else { throw ArchiveError.truncated }
            let header = try ZipDirectory.read(headerFile, at: offset, count: 30)
            let nameCount = Int(header.zipInteger(26, 2))
            let dataOffset = offset + 30 + UInt64(nameCount) + header.zipInteger(28, 2)
            let compressed = header.zipInteger(18, 4)
            let uncompressed = header.zipInteger(22, 4)
            guard header.zipInteger(0, 4) == 0x04034b50,
                  header.zipInteger(6, 2) == stat.m_bit_flag, header.zipInteger(8, 2) == 0,
                  header.zipInteger(14, 4) == stat.m_crc32,
                  compressed == stat.m_comp_size || compressed == UInt32.max,
                  uncompressed == stat.m_uncomp_size || uncompressed == UInt32.max,
                  stat.m_uncomp_size != 0 || (header.zipInteger(18, 8) == 0 && stat.m_crc32 == 0),
                  nameCount == name.utf8.count, dataOffset <= directory.offset,
                  stat.m_comp_size <= directory.offset - dataOffset,
                  try ZipDirectory.read(headerFile, at: offset + 30, count: nameCount) == Data(name.utf8),
                  mz_zip_validate_file(&zip, index, UInt32(MZ_ZIP_FLAG_VALIDATE_HEADERS_ONLY.rawValue)) != 0
            else { throw ArchiveError.unexpectedEntry }
            ranges.append(offset..<(dataOffset + stat.m_comp_size))
            return Member(name: name, index: index, size: stat.m_uncomp_size, offset: offset)
        }
        var next: UInt64 = 0
        for range in ranges.sorted(by: { $0.lowerBound < $1.lowerBound }) {
            guard range.lowerBound == next else { throw ArchiveError.unexpectedEntry }
            next = range.upperBound
        }
        guard next == directory.offset else { throw ArchiveError.unexpectedEntry }
        return members
    }

    func read(_ member: Member, limit: UInt64) throws -> Data {
        var data = Data()
        try stream(member, limit: limit) { data.append($0) }
        return data
    }

    func stream(_ member: Member, limit: UInt64, _ consume: (Data) throws -> Void) throws {
        guard member.size <= limit else { throw ArchiveError.archiveLimit }
        try withoutActuallyEscaping(consume) { consume in
            let reader = ZipConsumer(limit: member.size, consume: consume)
            let context = Unmanaged.passUnretained(reader).toOpaque()
            let extracted = mz_zip_reader_extract_to_callback(&zip, member.index, { pointer, offset, address, count in
                guard let pointer, let address else { return 0 }
                let receiver = Unmanaged<ZipConsumer>.fromOpaque(pointer).takeUnretainedValue()
                return receiver.write(offset: offset, address: address, count: count)
            }, context, 0)
            if let error = reader.error { throw error }
            guard extracted != 0, reader.written == member.size else { throw ArchiveError.alteredBlob }
        }
    }

    static func archive(_ entries: [Entry]) throws -> Data {
        let temporary = try ArchiveWorkspace()
        let url = temporary.url.appendingPathComponent("archive")
        let zip = try StoredZip(at: url, reading: false)
        for entry in entries { try zip.add(entry) }
        try zip.finish()
        return try Data(contentsOf: url)
    }
}

private final class ZipConsumer {
    let limit: UInt64
    let consume: (Data) throws -> Void
    var written: UInt64 = 0
    var error: Error?

    init(limit: UInt64, consume: @escaping (Data) throws -> Void) {
        self.limit = limit
        self.consume = consume
    }

    func write(offset: UInt64, address: UnsafeRawPointer, count: Int) -> Int {
        guard offset == written, UInt64(count) <= limit - written else { return 0 }
        do {
            try consume(Data(bytes: address, count: count))
            written += UInt64(count)
            return count
        } catch {
            self.error = error
            return 0
        }
    }
}

/// Bounds the central directory before handing it to miniz, which loads that directory into memory.
struct ZipDirectory {
    let entries: UInt64
    let offset: UInt64
    private static let maxDirectory: UInt64 = 64 * 1024 * 1024
    static let maxEntries = 100_000

    static func read(_ file: FileHandle) throws -> ZipDirectory {
        let end = try file.seekToEnd()
        guard end >= 22 else { throw ArchiveError.truncated }
        let count = Int(min(end, 65_535 + 22))
        let tail = try read(file, at: end - UInt64(count), count: count)
        // miniz uses the last signature with room for a header, without checking
        // its comment length. Validate that same header instead of looking past it.
        guard let index = (0...(count - 4)).reversed().first(where: { tail.zipInteger($0, 4) == 0x06054b50 }),
              index + 22 <= count, index + 22 + Int(tail.zipInteger(index + 20, 2)) == count
        else { throw ArchiveError.truncated }
        let endOffset = end - UInt64(count - index)
        guard tail.zipInteger(index + 4, 4) == 0,
              tail.zipInteger(index + 8, 2) == tail.zipInteger(index + 10, 2)
        else { throw ArchiveError.unexpectedEntry }
        let entries = tail.zipInteger(index + 10, 2)
        let size = tail.zipInteger(index + 12, 4)
        let offset = tail.zipInteger(index + 16, 4)
        if endOffset >= 20 {
            let locator = try read(file, at: endOffset - 20, count: 20)
            if locator.zipInteger(0, 4) == 0x07064b50 {
                let position = locator.zipInteger(8, 8)
                // miniz tries the fixed position before following the locator.
                // Both positions must identify the same record before it allocates.
                guard locator.zipInteger(4, 4) == 0, locator.zipInteger(16, 4) == 1,
                      endOffset >= 76, position == endOffset - 76
                else { throw ArchiveError.unexpectedEntry }
                let zip64 = try read(file, at: position, count: 56)
                let recordSize = zip64.zipInteger(4, 8)
                let totalEntries = zip64.zipInteger(32, 8)
                let directorySize = zip64.zipInteger(40, 8)
                let directoryOffset = zip64.zipInteger(48, 8)
                guard zip64.zipInteger(0, 4) == 0x06064b50,
                      recordSize == 44, zip64.zipInteger(16, 8) == 0,
                      zip64.zipInteger(24, 8) == totalEntries,
                      entries == 0xffff || entries == totalEntries,
                      size == 0xffff_ffff || size == directorySize,
                      offset == 0xffff_ffff || offset == directoryOffset
                else { throw ArchiveError.unexpectedEntry }
                return try checked(entries: totalEntries, offset: directoryOffset, size: directorySize, end: position)
            }
        }
        return try checked(entries: entries, offset: offset, size: size, end: endOffset)
    }

    private static func checked(entries: UInt64, offset: UInt64, size: UInt64, end: UInt64) throws -> ZipDirectory {
        guard size <= maxDirectory, entries <= UInt64(maxEntries) else { throw ArchiveError.archiveLimit }
        guard offset <= end, end - offset == size, entries <= size / 46 else { throw ArchiveError.truncated }
        return ZipDirectory(entries: entries, offset: offset)
    }

    static func read(_ file: FileHandle, at offset: UInt64, count: Int) throws -> Data {
        try file.seek(toOffset: offset)
        guard let bytes = try file.read(upToCount: count), bytes.count == count else { throw ArchiveError.truncated }
        return bytes
    }
}

private extension Data {
    func zipInteger(_ index: Int, _ count: Int) -> UInt64 {
        var value: UInt64 = 0
        for byte in 0..<count { value |= UInt64(self[startIndex + index + byte]) << (byte * 8) }
        return value
    }
}
