import SwiftUI

@main
struct AsKeptApp: App {
    @State private var boot = Boot()

    var body: some Scene {
        WindowGroup {
            if let environment = boot.environment {
                RootView(environment: environment)
            } else {
                ContentUnavailableView(
                    "The library could not be opened",
                    systemImage: "externaldrive.badge.exclamationmark",
                    description: Text(boot.message ?? String(localized: "AsKept could not open its library on this device."))
                )
            }
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 720)
        #endif
        .commands {
            CommandGroup(replacing: .newItem) { }
            RecordCommands()
        }
    }
}


private struct LogEventActionKey: FocusedValueKey {
    typealias Value = () -> Void
}

extension FocusedValues {
    var logEventAction: (() -> Void)? {
        get { self[LogEventActionKey.self] }
        set { self[LogEventActionKey.self] = newValue }
    }
}

private struct RecordCommands: Commands {
    @FocusedValue(\.logEventAction) private var logEvent

    var body: some Commands {
        CommandMenu("Record") {
            Button("Log an event") { logEvent?() }
                .keyboardShortcut("l")
                .disabled(logEvent == nil)
        }
    }
}
