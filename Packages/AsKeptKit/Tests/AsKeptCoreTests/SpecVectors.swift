import Foundation

enum SpecVectors {
    static let civilDateDirectory: URL = {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            url.deleteLastPathComponent()
        }
        return url
            .appendingPathComponent("spec")
            .appendingPathComponent("test-vectors")
            .appendingPathComponent("civil-date")
    }()

    static func load<T: Decodable>(_ name: String, as type: T.Type = T.self) throws -> T {
        try load(name, from: "civil-date", as: type)
    }

    static func load<T: Decodable>(_ name: String, from directory: String, as type: T.Type = T.self) throws -> T {
        var url = URL(fileURLWithPath: #filePath)
        for _ in 0..<5 {
            url.deleteLastPathComponent()
        }
        url = url
            .appendingPathComponent("spec")
            .appendingPathComponent("test-vectors")
            .appendingPathComponent(directory)
            .appendingPathComponent(name)
        let data = try Data(contentsOf: url)
        return try JSONDecoder().decode(T.self, from: data)
    }
}

func utf8Sorted(_ texts: [String]) -> [String] {
    texts.sorted { $0.utf8.lexicographicallyPrecedes($1.utf8) }
}
