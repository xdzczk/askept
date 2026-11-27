import CoreFoundation
import Foundation

enum JSONText {
    static func data(from value: Any) -> Data {
        canonical(value).data(using: .utf8) ?? Data()
    }

    static func canonical(_ value: Any) -> String {
        render(normalize(value), indent: 0) + "\n"
    }

    static func parseUTF8(_ data: Data) throws -> Any {
        try parseDocument(data).value
    }

    static func parseDocument(_ data: Data) throws -> (value: Any, hasEquivalentNames: Bool) {
        guard !data.starts(with: [0xEF, 0xBB, 0xBF]), !data.contains(0),
              String(data: data, encoding: .utf8) != nil else { throw ArchiveError.invalidRecord }
        let hasEquivalentNames = try checkComplexity(data)
        return (try JSONSerialization.jsonObject(with: data), hasEquivalentNames)
    }

    private struct MemberNames {
        // Swift compares canonically equivalent Strings as equal. JSON compares scalar sequences.
        var firstSpellings: [String: Data] = [:]
        var alternateSpellings: Set<Data> = []

        mutating func insert(_ key: String, bytes: Data) throws -> Bool {
            guard let first = firstSpellings[key] else {
                firstSpellings[key] = bytes
                return false
            }
            guard first != bytes, alternateSpellings.insert(bytes).inserted else {
                throw ArchiveError.invalidRecord
            }
            return true
        }
    }

    // Bound structural work and check names before Foundation can collapse object members.
    @discardableResult
    static func checkComplexity(_ data: Data) throws -> Bool {
        try data.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            // A nil frame represents an array. Objects track only their own keys.
            var containers: [MemberNames?] = []
            var hasEquivalentNames = false
            var units = 0
            var stringStart: Int?
            var escaped = false
            var hasEscape = false
            let decoder = JSONDecoder()
            for index in bytes.indices {
                let byte = bytes[index]
                if let start = stringStart {
                    if escaped {
                        escaped = false
                    } else if byte == 92 {
                        escaped = true
                        hasEscape = true
                    } else if byte == 34 {
                        stringStart = nil
                        guard let object = containers.indices.last, containers[object] != nil else { continue }
                        var next = index + 1
                        while next < bytes.count && isWhitespace(bytes[next]) { next += 1 }
                        guard next < bytes.count, bytes[next] == 58 else { continue }
                        // Decode an escaped string in isolation. No object parser sees unchecked names.
                        let key: String
                        let name: Data
                        if hasEscape {
                            key = try decoder.decode(String.self, from: Data(bytes[start...index]))
                            name = Data(key.utf8)
                        } else {
                            let rawName = bytes[(start + 1)..<index]
                            key = String(decoding: rawName, as: UTF8.self)
                            name = Data(rawName)
                        }
                        if try containers[object]?.insert(key, bytes: name) == true {
                            hasEquivalentNames = true
                        }
                    }
                    continue
                }
                switch byte {
                case 34: stringStart = index; hasEscape = false; units += 1
                case 91: containers.append(nil); units += 1
                case 123: containers.append(MemberNames()); units += 1
                case 93, 125:
                    guard !containers.isEmpty else { throw ArchiveError.invalidRecord }
                    containers.removeLast()
                case 44, 58: units += 1
                default: continue
                }
                guard containers.count <= 64, units <= 2_000_000 else { throw ArchiveError.archiveLimit }
            }
            return hasEquivalentNames
        }
    }

    private static func isWhitespace(_ byte: UInt8) -> Bool {
        byte == 32 || byte == 10 || byte == 13 || byte == 9
    }

    static func equal(_ lhs: Data, _ rhs: Data) -> Bool {
        guard let left = try? JSONSerialization.jsonObject(with: lhs),
              let right = try? JSONSerialization.jsonObject(with: rhs) else {
            return false
        }
        return equalValues(left, right)
    }

    private static func equalValues(_ left: Any, _ right: Any) -> Bool {
        if let lhs = left as? [String: Any], let rhs = right as? [String: Any] {
            return lhs.count == rhs.count && lhs.allSatisfy { key, value in
                rhs[key].map { equalValues(value, $0) } ?? false
            }
        }
        if let lhs = left as? [Any], let rhs = right as? [Any] {
            return lhs.count == rhs.count && zip(lhs, rhs).allSatisfy { equalValues($0.0, $0.1) }
        }
        if let lhs = left as? String, let rhs = right as? String { return lhs == rhs }
        if let lhs = left as? NSNumber, let rhs = right as? NSNumber {
            return isJSONBoolean(lhs) == isJSONBoolean(rhs) && lhs.stringValue == rhs.stringValue
        }
        return left is NSNull && right is NSNull
    }

    private enum Node {
        case object([(String, Node)])
        case array([Node])
        case string(String)
        case number(String)
        case bool(Bool)
        case null
    }

    private static func normalize(_ value: Any) -> Node {
        if value is NSNull { return .null }
        if let dictionary = value as? [String: Any] {
            let pairs = dictionary.keys.sorted().map { ($0, normalize(dictionary[$0] ?? NSNull())) }
            return .object(pairs)
        }
        if let dictionary = value as? NSDictionary {
            let keys = dictionary.allKeys.compactMap { $0 as? String }.sorted()
            return .object(keys.map { ($0, normalize(dictionary[$0] ?? NSNull())) })
        }
        if let array = value as? [Any] {
            return .array(array.map(normalize))
        }
        if let array = value as? NSArray {
            return .array(array.map { normalize($0) })
        }
        if let text = value as? String { return .string(text) }
        if isJSONBoolean(value) {
            if let flag = value as? Bool { return .bool(flag) }
            if let number = value as? NSNumber { return .bool(number.boolValue) }
            return .null
        }
        if let number = value as? NSNumber {
            return .number(number.stringValue)
        }
        if let text = value as? CustomStringConvertible { return .number(text.description) }
        return .null
    }

    /// JSON `true` and `false` must stay booleans. They are NSNumber values, and
    /// `is Bool` is also true for the integers 0 and 1, so the CoreFoundation type decides.
    private static func isJSONBoolean(_ value: Any) -> Bool {
        guard let number = value as? NSNumber else { return type(of: value) == Bool.self }
        return CFGetTypeID(number) == CFBooleanGetTypeID()
    }

    private static func render(_ value: Node, indent: Int) -> String {
        switch value {
        case .object(let pairs):
            if pairs.isEmpty { return "{}" }
            let pad = String(repeating: "  ", count: indent + 1)
            let close = String(repeating: "  ", count: indent)
            let body = pairs.map { key, item in
                "\(pad)\(string(key)): \(render(item, indent: indent + 1))"
            }.joined(separator: ",\n")
            return "{\n\(body)\n\(close)}"
        case .array(let items):
            if items.isEmpty { return "[]" }
            let pad = String(repeating: "  ", count: indent + 1)
            let close = String(repeating: "  ", count: indent)
            let body = items.map { "\(pad)\(render($0, indent: indent + 1))" }.joined(separator: ",\n")
            return "[\n\(body)\n\(close)]"
        case .string(let text):
            return string(text)
        case .number(let text):
            return text
        case .bool(let flag):
            return flag ? "true" : "false"
        case .null:
            return "null"
        }
    }

    private static func string(_ value: String) -> String {
        var out = "\""
        for scalar in value.unicodeScalars {
            switch scalar.value {
            case 34: out += "\\\""
            case 92: out += "\\\\"
            case 8: out += "\\b"
            case 12: out += "\\f"
            case 10: out += "\\n"
            case 13: out += "\\r"
            case 9: out += "\\t"
            case 0..<32:
                out += "\\u\(String(format: "%04x", scalar.value))"
            default:
                out.unicodeScalars.append(scalar)
            }
        }
        out += "\""
        return out
    }
}
