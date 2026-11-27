import SwiftUI

@main
struct AsKeptApp: App {
    var body: some Scene {
        WindowGroup("AsKept", id: "library") {
            LibraryWindow()
                #if DEBUG
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("--test-dark-appearance") ? .dark : nil)
                #endif
        }
        #if os(macOS)
        .defaultLaunchBehavior(.presented)
        .defaultSize(width: 1040, height: 740)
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
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(BrandColor.background)
        .tint(BrandColor.accent)
        .task { boot = Self.sharedBoot }
    }
}
