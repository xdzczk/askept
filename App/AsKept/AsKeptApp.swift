import SwiftUI

@main
struct AsKeptApp: App {
    var body: some Scene {
        WindowGroup("AsKept", id: "library") {
            LibraryWindow()
        }
        #if os(macOS)
        .defaultLaunchBehavior(.presented)
        #endif
    }
}

private struct LibraryWindow: View {
    private static let sharedBoot = Boot()
    @State private var boot: Boot?

    var body: some View {
        Group {
            if let boot {
                if let environment = boot.environment {
                    RootView(environment: environment)
                } else {
                    ContentUnavailableView(
                        "The library could not be opened",
                        systemImage: "externaldrive.badge.exclamationmark",
                        description: Text(boot.message ?? String(localized: "AsKept could not open its library on this device."))
                    )
                }
            } else {
                ProgressView("Opening your property library")
            }
        }
        .task { boot = Self.sharedBoot }
    }
}
