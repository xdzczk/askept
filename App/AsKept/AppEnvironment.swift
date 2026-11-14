import AsKeptCore
import AsKeptStore
import Foundation
import Observation

/// Composition root. Views receive this and never open a database themselves.
@MainActor
@Observable
final class AppEnvironment {
    let library: RecordLibrary
    let clock: any Clock
    let identifiers: IdentifierSource
    /// Debug builds offer the sample again from Settings. First launch always offers it.
    let allowsSampleInSettings: Bool

    init(
        library: RecordLibrary,
        clock: any Clock,
        identifiers: any IDGenerator,
        allowsSampleInSettings: Bool
    ) {
        self.library = library
        self.clock = clock
        self.identifiers = IdentifierSource(identifiers)
        self.allowsSampleInSettings = allowsSampleInSettings
    }

    static func live() throws -> AppEnvironment {
        let clock = SystemClock()
        return AppEnvironment(
            library: try RecordLibrary(root: libraryRoot()),
            clock: clock,
            identifiers: UUIDv7Generator(clock: clock, randomness: SystemRandomness()),
            allowsSampleInSettings: isDebug
        )
    }

    private static var isDebug: Bool {
        #if DEBUG
        true
        #else
        false
        #endif
    }

    private static func libraryRoot() throws -> URL {
        let arguments = ProcessInfo.processInfo.arguments
        if let flag = arguments.firstIndex(of: "--library"), arguments.indices.contains(flag + 1) {
            return URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        }
        return try FileManager.default.url(
            for: .applicationSupportDirectory,
            in: .userDomainMask,
            appropriateFor: nil,
            create: true
        ).appendingPathComponent("AsKept/Records", isDirectory: true)
    }
}

@MainActor
@Observable
final class Boot {
    var environment: AppEnvironment?
    var message: String?

    init() {
        do {
            environment = try AppEnvironment.live()
        } catch {
            message = "AsKept could not open its library on this device."
        }
    }
}
