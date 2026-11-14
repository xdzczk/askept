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
                    description: Text(boot.message ?? "AsKept could not open its library on this device.")
                )
            }
        }
        #if os(macOS)
        .defaultSize(width: 1100, height: 720)
        #endif
        .commands {
            CommandGroup(replacing: .newItem) { }
        }
    }
}
