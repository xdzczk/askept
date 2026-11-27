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
    @State private var selected: SidebarDestination? = .now

    var body: some View {
        NavigationSplitView {
            sidebar
        } detail: {
            NavigationStack {
                detail
            }
            .id(selected)
            .toolbar {
                ToolbarItem(placement: .primaryAction) {
                    Button("Find in property", systemImage: "magnifyingglass") { selected = .search }
                        .keyboardShortcut("f")
                        .disabled(selected == .search || property == nil)
                }
            }
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
                    .accessibilityIdentifier("settings")
            }
        }
    }

    private var sidebar: some View {
        List(selection: $selected) {
            Section {
                Picker("Property", selection: Bindable(library).selectedID) {
                    ForEach(library.records) { record in
                        Text(record.name).tag(Optional(record.id))
                    }
                }
                .accessibilityIdentifier("propertySwitcher")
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
                    Section("Systems") {
                        ForEach(property.systems) { system in
                            NavigationLink(value: SidebarDestination.system(system.id)) { Text(system.name) }
                        }
                    }
                }
                if !property.spaces.isEmpty {
                    Section("Spaces") {
                        ForEach(property.spaces) { space in
                            NavigationLink(value: SidebarDestination.space(space.id)) { Text(space.name) }
                        }
                    }
                }
            }
        }
        .listStyle(.sidebar)
        .navigationTitle("AsKept")
    }

    private func item(_ destination: SidebarDestination, _ title: LocalizedStringKey, icon: String) -> some View {
        NavigationLink(value: destination) {
            Label(title, systemImage: icon)
        }
        .accessibilityIdentifier("sidebar-\(icon)")
    }

    @ViewBuilder
    private var detail: some View {
        if library.selectedNeedsNewerApp {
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
