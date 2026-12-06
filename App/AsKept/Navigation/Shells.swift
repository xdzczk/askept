import AsKeptCore
import AsKeptStore
import SwiftUI

enum SidebarDestination: Hashable {
    case now
    case property
    case search
    case timeline
    case documents
    case contacts
    case system(EntityID)
    case space(EntityID)
}

struct PhoneShell: View {
    let environment: AppEnvironment
    let library: LibraryScreenModel
    let property: PropertyScreenModel?
    @Binding var showSettings: Bool

    var body: some View {
        TabView {
            NavigationStack {
                NowView(property: property, needsNewerApp: library.selectedNeedsNewerApp, openSettings: { showSettings = true })
                    .toolbar { settingsButton }
            }
            .tabItem { Label("Now", systemImage: "checklist") }

            NavigationStack {
                PropertyBrowser(library: library, property: property)
                    .toolbar { settingsButton }
            }
            .tabItem { Label("Property", systemImage: "house") }

            NavigationStack {
                TimelineView(property: property)
            }
            .tabItem { Label("Timeline", systemImage: "clock") }

            NavigationStack {
                DocumentsView(property: property)
            }
            .tabItem { Label("Documents", systemImage: "doc") }

            NavigationStack {
                SearchView(library: library, property: property)
            }
            .tabItem { Label("Search", systemImage: "magnifyingglass") }
        }
    }

    private var settingsButton: some ToolbarContent {
        ToolbarItem(placement: .primaryAction) {
            Button("Settings", systemImage: "gearshape") { showSettings = true }
                .accessibilityIdentifier("settings")
        }
    }
}

struct SplitShell: View {
    let environment: AppEnvironment
    let library: LibraryScreenModel
    let property: PropertyScreenModel?
    @Binding var showSettings: Bool
    let logEvent: () -> Void
    @State private var selected: SidebarDestination? = .now

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            NavigationStack {
                detail
            }
            .id(DetailSelection(destination: selected, recordID: library.selectedID, revision: library.selectionRevision))
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Find in property", systemImage: "magnifyingglass") { selected = .search }
                        .keyboardShortcut("f")
                        .disabled(selected == .search || property == nil)
                }
            }
        }
        .toolbar {
            #if os(macOS)
            if property?.canEdit == true && selected != .timeline {
                ToolbarItem(placement: .primaryAction) {
                    Button("Log an event", systemImage: "plus", action: logEvent)
                        .keyboardShortcut("l")
                }
            }
            #endif
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
                    .accessibilityIdentifier("settings")
            }
        }
    }

    private struct DetailSelection: Hashable {
        let destination: SidebarDestination?
        let recordID: EntityID?
        let revision: Int
    }

    private var sidebar: some View {
        List(selection: $selected) {
            Section {
                AsKeptSignature()
                    .padding(.vertical, RecordSpacing.tight)
                RecordSwitcher(library: library)
            }
            Section {
                item(.now, "Now", icon: "calendar.badge.clock")
                item(.property, "Property", icon: "house")
                item(.timeline, "Timeline", icon: "clock")
                item(.documents, "Documents", icon: "doc")
                item(.contacts, "Contacts", icon: "person.2")
                item(.search, "Search", icon: "magnifyingglass")
            }
            if let property {
                if !property.systems.isEmpty {
                    Section {
                        ForEach(property.systems) { system in
                            sidebarLink(.system(system.id)) { Text(system.name) }
                        }
                    } header: {
                        Text("Systems").foregroundStyle(BrandColor.secondaryText)
                    }
                }
                if !property.spaces.isEmpty {
                    Section {
                        ForEach(property.spaces) { space in
                            sidebarLink(.space(space.id)) { Text(space.name) }
                        }
                    } header: {
                        Text("Spaces").foregroundStyle(BrandColor.secondaryText)
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("AsKept")
        #if os(macOS)
        .navigationSplitViewColumnWidth(min: 224, ideal: 246, max: 310)
        #else
        .navigationSplitViewColumnWidth(min: 200, ideal: 232, max: 310)
        #endif
    }

    private func item(_ destination: SidebarDestination, _ title: LocalizedStringKey, icon: String) -> some View {
        sidebarLink(destination) {
            Label {
                Text(title)
            } icon: {
                Image(systemName: icon)
                    #if os(macOS)
                    .foregroundStyle(BrandColor.secondaryText)
                    #endif
            }
        }
        .accessibilityIdentifier("sidebar-\(icon)")
    }

    private func sidebarLink<Title: View>(
        _ destination: SidebarDestination, @ViewBuilder title: () -> Title
    ) -> some View {
        NavigationLink(value: destination) {
            title()
                #if os(macOS)
                .foregroundStyle(BrandColor.primaryText)
                #endif
        }
        #if os(macOS)
        .listRowBackground(selected == destination ? BrandColor.selection : .clear)
        #endif
    }

    @ViewBuilder
    private var detail: some View {
        if let record = library.selectedRecord, record.issue != nil {
            UnavailableRecordPage(record: record, library: library, openSettings: { showSettings = true })
        } else if library.selectedNeedsNewerApp {
            NewerRecordPage()
        } else if let property {
            switch selected ?? .now {
            case .now: NowView(property: property, needsNewerApp: false, openSettings: { showSettings = true })
            case .property: PropertyBrowser(library: library, property: property, showsSwitcher: false)
            case .timeline: TimelineView(property: property)
            case .documents: DocumentsView(property: property)
            case .contacts: ContactList(property: property)
            case .search: SearchView(library: library, property: property)
            case .system(let id): ContainerDetail(property: property, container: .system(id))
            case .space(let id): ContainerDetail(property: property, container: .space(id))
            }
        } else {
            ProgressView("Opening the record")
        }
    }
}

/// A menu rather than a toolbar picker. On iOS 26 a toolbar `Picker` is exposed to accessibility
/// as a control that does not present its options, so the property list could not be operated.
struct RecordSwitcher: View {
    let library: LibraryScreenModel

    var body: some View {
        Menu {
            ForEach(library.records.filter { $0.issue == nil }) { record in
                option(record)
            }
            if library.records.contains(where: { $0.issue != nil }) {
                Section("Unavailable on this device") {
                    ForEach(library.records.filter { $0.issue != nil }) { record in
                        option(record, unavailable: true)
                    }
                }
            }
        } label: {
            Text(library.records.first { $0.id == library.selectedID }?.name ?? String(localized: "Property"))
        }
        .accessibilityIdentifier("propertySwitcher")
    }

    private func option(_ record: RecordSummary, unavailable: Bool = false) -> some View {
        Button {
            library.selectedID = record.id
        } label: {
            if unavailable {
                Label(record.name, systemImage: "exclamationmark.circle")
            } else if library.selectedID == record.id {
                Label(record.name, systemImage: "checkmark")
            } else {
                Text(record.name)
            }
        }
        .accessibilityIdentifier("propertyOption-\(record.id.rawValue)")
    }
}

struct UnavailableRecordPage: View {
    let record: RecordSummary
    let library: LibraryScreenModel
    let openSettings: () -> Void
    @State private var retrying = false

    var body: some View {
        ContentUnavailableView {
            Label("Property unavailable", systemImage: "externaldrive.badge.exclamationmark")
        } description: {
            VStack(spacing: 8) {
                Text(record.name)
                if let issue = record.issue { Text(Phrasing.message(for: StoreError.unavailable(issue))) }
                Text("Keep a copy of the local property folder before attempting recovery. A verified .askept copy can be restored as a separate property.")
            }
        } actions: {
            Button("Try again") {
                Task {
                    retrying = true
                    await library.retryAccess()
                    retrying = false
                }
            }
            .disabled(retrying)
            .accessibilityIdentifier("retryUnavailableProperty")
            Button("Settings", action: openSettings)
        }
    }
}

struct NewerRecordPage: View {
    var body: some View {
        ContentUnavailableView(
            "This record needs a newer version of AsKept",
            systemImage: "arrow.down.doc",
            description: Text("This version will not open it or change it. The file is left as it is.")
        )
    }
}

extension Attachment: @retroactive Identifiable {}
extension Space: @retroactive Identifiable {}
extension System: @retroactive Identifiable {}
extension Component: @retroactive Identifiable {}
extension Contact: @retroactive Identifiable {}
extension RecordSummary: @retroactive Identifiable {}
