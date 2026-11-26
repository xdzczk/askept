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
        guard !data.starts(with: [0xEF, 0xBB, 0xBF]), !data.contains(0),
              String(data: data, encoding: .utf8) != nil else { throw ArchiveError.invalidRecord }
        return try JSONSerialization.jsonObject(with: data)
    }

    static func equal(_ lhs: Data, _ rhs: Data) -> Bool {
        guard let left = try? JSONSerialization.jsonObject(with: lhs),
              let right = try? JSONSerialization.jsonObject(with: rhs) else {
            return false
        }
        return canonical(left) == canonical(right)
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
