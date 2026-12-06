import SwiftUI
#if os(macOS)
import AppKit
#endif

@main
struct AsKeptApp: App {
    /// UI tests pass this so a large development display still uses the short window that clips an uncapped rule sheet.
    private var shortWindow: Bool {
        ProcessInfo.processInfo.arguments.contains("--test-short-window")
    }

    var body: some Scene {
        WindowGroup("AsKept", id: "library") {
            LibraryWindow()
                #if DEBUG
                .preferredColorScheme(ProcessInfo.processInfo.arguments.contains("--test-dark-appearance") ? .dark : nil)
                #endif
        }
        #if os(macOS)
        .defaultLaunchBehavior(.presented)
        .defaultSize(width: 1040, height: shortWindow ? 660 : 740)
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
        #if os(macOS)
        .background { LibraryWindowIdentity() }
        #endif
        .task { boot = Self.sharedBoot }
    }
}

#if os(macOS)
/// Gives the library window the `library-AppWindow-` identifier UI tests look for
/// when SwiftUI has not already supplied one.
private struct LibraryWindowIdentity: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { WindowIdentityView() }
    func updateNSView(_ nsView: NSView, context: Context) {
        (nsView as? WindowIdentityView)?.tagWindow()
    }
}

private final class WindowIdentityView: NSView {
    private static var count = 0

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        tagWindow()
    }

    func tagWindow() {
        guard Thread.isMainThread, let window else { return }
        if window.accessibilityIdentifier().hasPrefix("library-AppWindow-") { return }
        Self.count += 1
        let assigned = "library-AppWindow-\(Self.count)"
        window.setAccessibilityIdentifier(assigned)
        if window.identifier?.rawValue.hasPrefix("library-AppWindow-") != true {
            window.identifier = NSUserInterfaceItemIdentifier(assigned)
        }
    }
}
#endif
