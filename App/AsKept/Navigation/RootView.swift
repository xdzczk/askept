import AsKeptCore
import SwiftUI

struct RootView: View {
    let environment: AppEnvironment
    @State private var library: LibraryScreenModel
    @State private var property: PropertyScreenModel?
    @State private var showSettings = false
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(environment: AppEnvironment) {
        self.environment = environment
        _library = State(initialValue: LibraryScreenModel(environment: environment))
    }

    var body: some View {
        Group {
            if library.records.isEmpty {
                FirstLaunchView(library: library)
            } else if usesColumns {
                SplitShell(environment: environment, library: library, property: property, showSettings: $showSettings)
            } else {
                PhoneShell(environment: environment, library: library, property: property, showSettings: $showSettings)
            }
        }
        .task { await library.reload() }
        .task(id: library.selectedID) { await openSelection() }
        .sheet(isPresented: $showSettings) {
            SettingsView(
                environment: environment,
                library: library,
                timeZone: property?.snapshot?.property.timeZone
            )
        }
        .sheet(item: passphraseBinding) { prompt in
            PassphraseEntry(
                title: "Open an encrypted copy",
                detail: "A forgotten passphrase cannot be recovered. AsKept does not keep it.",
                confirm: false,
                message: library.errorMessage
            ) { text in
                Task { await library.finishRestore(passphrase: text) }
            }
        }
        .onOpenURL { url in
            Task { await restoreOpenedFile(url) }
        }
    }

    private var passphraseBinding: Binding<PassphrasePrompt?> {
        Binding(
            get: { library.passphrasePrompt },
            set: { library.passphrasePrompt = $0 }
        )
    }

    private func restoreOpenedFile(_ url: URL) async {
        let accessed = url.startAccessingSecurityScopedResource()
        defer { if accessed { url.stopAccessingSecurityScopedResource() } }
        guard let data = try? Data(contentsOf: url) else { return }
        _ = try? await library.restore(data: data, keepBoth: false)
    }

    private var usesColumns: Bool {
        #if os(macOS)
        true
        #else
        sizeClass != .compact
        #endif
    }

    private func openSelection() async {
        property?.stop()
        guard let store = try? await library.openSelected() else {
            property = nil
            return
        }
        let model = PropertyScreenModel(
            store: store,
            identifiers: environment.identifiers,
            clock: environment.clock
        )
        await model.load()
        property = model
    }
}
