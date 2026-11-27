import AsKeptCore
import SwiftUI

struct RootView: View {
    let environment: AppEnvironment
    @State private var library: LibraryScreenModel
    @State private var property: PropertyScreenModel?
    @State private var showSettings = false
    @State private var loggingEvent = false
    @State private var propertyReadError: String?
    @State private var showImporter = false
    @State private var importAfterSettings = false
    @State private var pendingOpenURL: URL?
    @Environment(\.scenePhase) private var scenePhase
    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderHour") private var reminderHour = 9
    @AppStorage("reminderMinute") private var reminderMinute = 0
    @Environment(\.horizontalSizeClass) private var sizeClass

    init(environment: AppEnvironment) {
        self.environment = environment
        _library = State(initialValue: LibraryScreenModel(environment: environment))
    }

    var body: some View {
        Group {
            if let message = library.libraryReadError {
                ContentUnavailableView {
                    Label("Could not open the library", systemImage: "externaldrive.badge.exclamationmark")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await library.reload() } }
                }
            } else if library.isOpeningLibrary && library.records.isEmpty {
                ProgressView("Opening your property library")
            } else if library.records.isEmpty {
                FirstLaunchView(library: library, restoreCopy: { showImporter = true })
            } else if !usesColumns, let record = library.selectedRecord, !record.canOpen {
                NavigationStack {
                    if record.issue != nil {
                        UnavailableRecordPage(record: record, library: library, openSettings: { showSettings = true })
                            .toolbar { unavailableSwitcher }
                    } else {
                        NewerRecordPage().toolbar { unavailableSwitcher }
                    }
                }
            } else if let message = propertyReadError ?? (property?.snapshot == nil ? property?.errorMessage : nil) {
                ContentUnavailableView {
                    Label("Could not open the property", systemImage: "house")
                } description: {
                    Text(message)
                } actions: {
                    Button("Try again") { Task { await library.retryAccess() } }
                    Picker("Property", selection: Bindable(library).selectedID) {
                        RecordPickerOptions(records: library.records)
                    }
                    Button("Settings") { showSettings = true }
                }
            } else if usesColumns {
                SplitShell(environment: environment, library: library, property: property, showSettings: $showSettings,
                           logEvent: { loggingEvent = true })
            } else {
                PhoneShell(environment: environment, library: library, property: property, showSettings: $showSettings)
                    .id(Selection(id: library.selectedID, revision: library.selectionRevision))
            }
        }
        .safeAreaInset(edge: .bottom) {
            if library.restoring && library.restoreStep == nil {
                ProgressView("Opening the copy")
                    .padding(8)
                    .frame(maxWidth: .infinity)
                    .background(.regularMaterial)
            }
        }
        .safeAreaInset(edge: .top) {
            if property?.isHeld == true {
                Label {
                    Text(Phrasing.heldNotice).font(.callout)
                } icon: {
                    Image(systemName: "lock.shield").foregroundStyle(BrandColor.warning)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .padding(RecordSpacing.label)
                .background(BrandColor.secondaryBackground)
            }
        }
        .task { await library.start() }
        .onChange(of: scenePhase) { _, phase in
            if phase == .active { Task { await environment.refreshReminders() } }
        }
        .onChange(of: remindersEnabled) { Task { await environment.refreshReminders() } }
        .onChange(of: reminderHour) { Task { await environment.refreshReminders() } }
        .onChange(of: reminderMinute) { Task { await environment.refreshReminders() } }
        .task(id: Selection(id: library.selectedID, revision: library.selectionRevision)) { await openSelection() }
        .sheet(isPresented: $showSettings, onDismiss: settingsDismissed) {
            SettingsView(
                environment: environment,
                library: library,
                timeZone: property?.snapshot?.property.timeZone,
                restoreCopy: {
                    importAfterSettings = true
                    showSettings = false
                }
            )
        }
        .sheet(isPresented: $loggingEvent) {
            if let property {
                EventForm(property: property, draft: property.newEventDraft(), title: "Log an event",
                          attachingAfterSave: true, save: { try await property.logEvent($0) })
            }
        }
        .fileImporter(isPresented: $showImporter, allowedContentTypes: [RecordDocument.contentType, .data]) { result in
            switch result {
            case .success(let url):
                Task { await library.beginRestore(url) }
            case .failure(let error):
                library.reportRestoreError(error)
            }
        }
        .sheet(isPresented: restorePresented) {
            RestoreCopySheet(library: library)
                .interactiveDismissDisabled(library.restoring)
        }
        .alert("Restore a copy", isPresented: restoreMessagePresented) {
            Button("OK") { library.clearRestoreMessage() }
        } message: {
            Text(library.restoreError ?? library.restoreNotice ?? "")
        }
        .onOpenURL { url in
            if showSettings {
                pendingOpenURL = url
                showSettings = false
            } else {
                Task { await library.beginRestore(url) }
            }
        }
    }

    private var unavailableSwitcher: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Picker("Property", selection: Bindable(library).selectedID) {
                RecordPickerOptions(records: library.records)
            }
            .accessibilityIdentifier("propertySwitcher")
        }
    }

    private var restorePresented: Binding<Bool> {
        Binding(get: { library.restoreStep != nil },
                set: { if !$0 { library.cancelRestore() } })
    }

    private var restoreMessagePresented: Binding<Bool> {
        Binding(get: { library.restoreStep == nil && (library.restoreError != nil || library.restoreNotice != nil) },
                set: { if !$0 { library.clearRestoreMessage() } })
    }

    private func settingsDismissed() {
        if let url = pendingOpenURL {
            pendingOpenURL = nil
            importAfterSettings = false
            Task { await library.beginRestore(url) }
        } else if importAfterSettings {
            importAfterSettings = false
            showImporter = true
        }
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
        property = nil
        propertyReadError = nil
        do {
            guard let store = try await library.openSelected() else {
                property = nil
                return
            }
            let model = PropertyScreenModel(store: store, identifiers: environment.identifiers, clock: environment.clock) {
                await environment.refreshReminders()
            }
            await model.load()
            guard !Task.isCancelled else {
                model.stop()
                return
            }
            property = model
        } catch {
            guard !Task.isCancelled else { return }
            property = nil
            propertyReadError = Phrasing.message(for: error, fallback: String(localized: "AsKept could not open this local property."))
        }
    }

    private struct Selection: Hashable {
        let id: EntityID?
        let revision: Int
    }
}
