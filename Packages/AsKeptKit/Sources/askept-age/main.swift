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
    static func main() {
        let arguments = Array(CommandLine.arguments.dropFirst())
        guard arguments.count == 4, arguments[0] == "encrypt" || arguments[0] == "decrypt" else {
            FileHandle.standardError.write(Data("usage: askept-age encrypt <work-factor> <input> <output>\n       askept-age decrypt - <input> <output>\nRead the passphrase from standard input.\n".utf8))
            Foundation.exit(2)
        }
        let input = URL(fileURLWithPath: arguments[2])
        let output = URL(fileURLWithPath: arguments[3])
        guard let passphrase = readLine(), !passphrase.isEmpty else {
            FileHandle.standardError.write(Data("A passphrase is required.\n".utf8))
            Foundation.exit(2)
        }
        do {
            if arguments[0] == "encrypt" {
                guard let workFactor = Int(arguments[1]) else { Foundation.exit(2) }
                var randomness = ToolRandomness()
                try AgeFile.encrypt(from: input, to: output, passphrase: passphrase, workFactor: workFactor,
                                    randomness: &randomness)
            } else {
                try AgeFile.decrypt(from: input, to: output, passphrase: passphrase)
            }
        } catch {
            FileHandle.standardError.write(Data("The age operation failed: \(error)\n".utf8))
            Foundation.exit(1)
        }
    }
}
