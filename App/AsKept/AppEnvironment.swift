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
    let reminders: ReminderScheduler
    /// The sample property is available from Settings in every build, including release.
    let allowsSampleInSettings: Bool

    init(
        library: RecordLibrary,
        clock: any Clock,
        identifiers: any IDGenerator,
        allowsSampleInSettings: Bool,
        reminders: ReminderScheduler = ReminderScheduler()
    ) {
        self.library = library
        self.clock = clock
        self.identifiers = IdentifierSource(identifiers)
        self.reminders = reminders
        self.allowsSampleInSettings = allowsSampleInSettings
    }

    func refreshReminders(defaults: UserDefaults = .standard) async {
        let enabled = defaults.object(forKey: "remindersEnabled") == nil || defaults.bool(forKey: "remindersEnabled")
        let hour = defaults.object(forKey: "reminderHour") == nil ? 9 : defaults.integer(forKey: "reminderHour")
        let minute = defaults.integer(forKey: "reminderMinute")
        await reminders.refresh(library: library, now: clock.now(), enabled: enabled, hour: hour, minute: minute)
    }

    static func live() throws -> AppEnvironment {
        let clock = SystemClock()
        return AppEnvironment(
            library: try RecordLibrary(root: libraryRoot(), clock: clock),
            clock: clock,
            identifiers: UUIDv7Generator(clock: clock, randomness: SystemRandomness()),
            allowsSampleInSettings: true
        )
    }

    private static func libraryRoot() throws -> URL {
        #if DEBUG
        let arguments = ProcessInfo.processInfo.arguments
        if arguments.contains("--temporary-library") {
            return FileManager.default.temporaryDirectory
                .appendingPathComponent("askept-test-\(UUID().uuidString)", isDirectory: true)
        }
        if let flag = arguments.firstIndex(of: "--library"), arguments.indices.contains(flag + 1) {
            return URL(fileURLWithPath: arguments[flag + 1], isDirectory: true)
        }
        #endif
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
            Diagnostics.failure("open library", error)
            message = String(localized: "AsKept could not open its library on this device.")
        }
    }
}
