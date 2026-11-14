import AsKeptCore
import AsKeptStore
import SwiftUI

enum SidebarDestination: Hashable {
    case now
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
                NowView(property: property, needsNewerApp: library.selectedNeedsNewerApp)
                    .toolbar { settingsButton }
            }
            .tabItem { Label("Now", systemImage: "checklist") }

            NavigationStack {
                PropertyBrowser(library: library, property: property)
                    .toolbar { settingsButton }
            }
            .tabItem { Label("Property", systemImage: "house") }

            NavigationStack {
                PlaceholderPage(
                    title: "Timeline",
                    text: "History is not on this screen yet. The record already keeps events; this is only the place they will be read."
                )
            }
            .tabItem { Label("Timeline", systemImage: "clock") }

            NavigationStack {
                PlaceholderPage(
                    title: "Documents",
                    text: "Documents are not on this screen yet. Files stay in the record's own folder when that screen arrives."
                )
            }
            .tabItem { Label("Documents", systemImage: "doc") }

            NavigationStack {
                PlaceholderPage(
                    title: "Search",
                    text: "Search is not on this screen yet."
                )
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
    @State private var destination: SidebarDestination? = .now
    @State private var componentID: EntityID?

    var body: some View {
        NavigationSplitView {
            sidebar
        } content: {
            middle
        } detail: {
            detail
        }
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Button("Settings", systemImage: "gearshape") { showSettings = true }
            }
        }
    }

    private var sidebar: some View {
        List(selection: $destination) {
            Section {
                propertySwitcher
            }
            Section {
                NavigationLink(value: SidebarDestination.now) { Label("Now", systemImage: "checklist") }
                NavigationLink(value: SidebarDestination.timeline) { Label("Timeline", systemImage: "clock") }
                NavigationLink(value: SidebarDestination.documents) { Label("Documents", systemImage: "doc") }
                NavigationLink(value: SidebarDestination.contacts) { Label("Contacts", systemImage: "person.2") }
            }
            if let property {
                Section("Systems") {
                    ForEach(property.systems) { system in
                        NavigationLink(value: SidebarDestination.system(system.id)) { Text(system.name) }
                    }
                }
                Section("Spaces") {
                    ForEach(property.spaces) { space in
                        NavigationLink(value: SidebarDestination.space(space.id)) { Text(space.name) }
                    }
                }
            }
        }
        .navigationTitle("AsKept")
    }

    private var middle: some View {
        Group {
            if library.selectedNeedsNewerApp {
                NewerRecordPage()
            } else if let property {
                switch destination ?? .now {
                case .contacts:
                    ContactList(property: property)
                case .system(let id):
                    ComponentList(property: property, components: property.components(system: id), selection: $componentID)
                case .space(let id):
                    ComponentList(property: property, components: property.components(space: id), selection: $componentID)
                case .now, .timeline, .documents:
                    ComponentList(property: property, components: property.components, selection: $componentID)
                }
            } else {
                ProgressView("Opening the record")
            }
        }
    }

    @ViewBuilder
    private var detail: some View {
        if library.selectedNeedsNewerApp {
            NewerRecordPage()
        } else if (destination ?? .now) == .now {
            NowView(property: property, needsNewerApp: false)
        } else if destination == .timeline {
            PlaceholderPage(title: "Timeline", text: "History is not on this screen yet.")
        } else if destination == .documents {
            PlaceholderPage(title: "Documents", text: "Documents are not on this screen yet.")
        } else if destination == .contacts {
            Text("Select a contact")
                .foregroundStyle(.secondary)
        } else if let property, let componentID, property.components.contains(where: { $0.id == componentID }) {
            ComponentDetail(property: property, id: componentID)
        } else {
            Text("Select a component")
                .foregroundStyle(.secondary)
        }
    }

    private var propertySwitcher: some View {
        Picker("Property", selection: Bindable(library).selectedID) {
            ForEach(library.records) { record in
                Text(record.needsNewerApp ? "\(record.name) (newer version)" : record.name)
                    .tag(Optional(record.id))
            }
        }
        .accessibilityIdentifier("propertySwitcher")
    }
}

struct PlaceholderPage: View {
    var title: String
    var text: String

    var body: some View {
        ContentUnavailableView(title, systemImage: "square.dashed", description: Text(text))
            .navigationTitle(title)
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

extension Space: Identifiable {}
extension System: Identifiable {}
extension Component: Identifiable {}
extension Contact: Identifiable {}
extension RecordSummary: Identifiable {}
