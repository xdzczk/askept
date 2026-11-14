import AsKeptArchive
import AsKeptCore
import Foundation

/// A small tool so CI can round-trip a file with the age command.
/// It is not part of the app.
struct ToolRandomness: Randomness {
    mutating func nextBytes(count: Int) -> [UInt8] {
        var generator = SystemRandomNumberGenerator()
        return (0..<count).map { _ in
            UInt8.random(in: UInt8.min...UInt8.max, using: &generator)
        }
    }
}

@main
enum AsKeptAgeTool {
    static func main() throws {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count == 5, arguments[0] == "encrypt" || arguments[0] == "decrypt" else {
            FileHandle.standardError.write(Data("usage: askept-age encrypt <work-factor> <passphrase> <input> <output>\n       askept-age decrypt - <passphrase> <input> <output>\n".utf8))
            Foundation.exit(2)
        }
        let input = try Data(contentsOf: URL(fileURLWithPath: arguments[3]))
        let output: Data
        if arguments[0] == "encrypt" {
            guard let workFactor = Int(arguments[1]) else { Foundation.exit(2) }
            var randomness = ToolRandomness()
            output = try AgeFile.encrypt(input, passphrase: arguments[2], workFactor: workFactor, randomness: &randomness)
        } else {
            output = try AgeFile.decrypt(input, passphrase: arguments[2])
        }
        try output.write(to: URL(fileURLWithPath: arguments[4]))
    }
}
