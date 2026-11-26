import AsKeptCore
import AsKeptStore
import SwiftUI
import UniformTypeIdentifiers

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
                TimelineView(property: property)
            }
            .tabItem { Label("Timeline", systemImage: "clock") }

            NavigationStack {
                DocumentsView(property: property)
            }
            .tabItem { Label("Documents", systemImage: "doc") }

            NavigationStack {
                SearchView(property: property)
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
            TimelineView(property: property)
        } else if destination == .documents {
            DocumentsView(property: property)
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

struct DocumentsView: View {
    let property: PropertyScreenModel?
    @State private var importing = false
    @State private var message: String?

    var body: some View {
        Group {
            if let property {
                documents(property)
            } else {
                ProgressView("Opening the record")
            }
        }
        .navigationTitle("Documents")
        .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func documents(_ property: PropertyScreenModel) -> some View {
        let attachments = property.snapshot?.attachments ?? []
        return Group {
            if attachments.isEmpty {
                VStack(spacing: 16) {
                    ContentUnavailableView(
                        "No documents yet",
                        systemImage: "doc",
                        description: Text("A file you attach is copied into this record and checked by its SHA-256.")
                    )
                    if property.canEdit {
                        Button("Attach a file") { importing = true }
                    }
                }
            } else {
                List {
                    ForEach(attachments) { attachment in
                        VStack(alignment: .leading) {
                            Text(attachment.title ?? attachment.filename)
                            Text(attachment.filename)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                    }
                    if property.canEdit {
                        Button("Attach a file") { importing = true }
                    }
                }
            }
        }
        .fileImporter(isPresented: $importing, allowedContentTypes: [.data]) { result in
            guard case .success(let url) = result else { return }
            Task {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                do {
                    guard url.isFileURL, try url.resourceValues(forKeys: [.isRegularFileKey]).isRegularFile == true else {
                        throw FormError.attachmentFile
                    }
                    try await property.attach(from: url, filename: url.lastPathComponent, title: url.deletingPathExtension().lastPathComponent)
                } catch {
                    message = Phrasing.message(for: error)
                }
            }
        }
    }
}

struct SearchView: View {
    let property: PropertyScreenModel?
    @State private var query = ""
    @State private var hits: [SearchHit] = []
    @State private var searched = false

    var body: some View {
        List {
            TextField("Search", text: $query)
                .accessibilityIdentifier("searchField")
                .onSubmit { Task { await run() } }
            Button("Search") { Task { await run() } }
            if searched && query.isEmpty == false && hits.isEmpty {
                Text("Nothing in this record matches that.")
            }
            ForEach(hits, id: \.id) { hit in
                VStack(alignment: .leading) {
                    Text(hit.title)
                    Text(hit.kind)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                }
            }
        }
        .navigationTitle("Search")
    }

    private func run() async {
        searched = true
        hits = await property?.search(query) ?? []
    }
}

extension Attachment: Identifiable {}
extension Space: Identifiable {}
extension System: Identifiable {}
extension Component: Identifiable {}
extension Contact: Identifiable {}
extension RecordSummary: Identifiable {}
