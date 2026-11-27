import AsKeptCore
import AsKeptStore
import SwiftUI

enum SearchDestination: String, CaseIterable, Identifiable {
    case property, space, system, component, event, contact, attachment

    var id: Self { self }

    var title: LocalizedStringKey {
        switch self {
        case .property: "Property"
        case .space: "Spaces"
        case .system: "Systems"
        case .component: "Components"
        case .event: "History"
        case .contact: "Contacts"
        case .attachment: "Documents"
        }
    }

    @ViewBuilder
    func view(id: EntityID, library: LibraryScreenModel, property: PropertyScreenModel) -> some View {
        switch self {
        case .property: PropertyBrowser(library: library, property: property, showsSwitcher: false)
        case .space: ContainerDetail(property: property, container: .space(id))
        case .system: ContainerDetail(property: property, container: .system(id))
        case .component: ComponentDetail(property: property, id: id)
        case .event: EventDetail(property: property, id: id)
        case .contact: ContactDetail(property: property, id: id)
        case .attachment: DocumentDetail(property: property, id: id)
        }
    }
}

struct SearchView: View {
    let library: LibraryScreenModel
    let property: PropertyScreenModel?
    @State private var request = Request()
    @State private var results: [SearchDestination: [SearchHit]] = [:]
    @State private var finishedQuery: String?
    @State private var failed = false
    @FocusState private var focused: Bool

    var body: some View {
        List {
            Section {
                TextField("Search this property", text: $request.query)
                    .accessibilityIdentifier("searchField")
                    .focused($focused)
                    .submitLabel(.search)
                    .onSubmit { request.submission += 1 }
            }
            if request.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView(
                    "Find something in this property",
                    systemImage: "magnifyingglass",
                    description: Text("Try a model number, contractor, photo title, or a detail you remember.")
                )
            } else if finishedQuery != request.query {
                ProgressView("Searching")
            } else if failed {
                ContentUnavailableView {
                    Label("Search unavailable", systemImage: "exclamationmark.magnifyingglass")
                } description: {
                    Text("AsKept could not search this record.")
                } actions: {
                    Button("Try again") { request.submission += 1 }
                }
            } else if results.isEmpty {
                ContentUnavailableView.search(text: request.query)
            } else if let property {
                ForEach(SearchDestination.allCases) { destination in
                    if let hits = results[destination] {
                        Section(destination.title) {
                            ForEach(hits, id: \.id) { hit in
                                NavigationLink {
                                    destination.view(id: hit.id, library: library, property: property)
                                } label: {
                                    VStack(alignment: .leading, spacing: 3) {
                                        Text(hit.title)
                                        if hit.excerpt != hit.title && !hit.excerpt.isEmpty {
                                            Text(hit.excerpt).font(.subheadline).foregroundStyle(.secondary)
                                                .lineLimit(2)
                                        }
                                    }
                                    .accessibilityElement(children: .combine)
                                }
                                .accessibilityIdentifier("search-result-\(destination.rawValue)")
                            }
                        }
                    }
                }
            }
        }
        .navigationTitle("Search")
        .task(id: request) { await search(request) }
        #if os(macOS)
        .defaultFocus($focused, true)
        #endif
    }

    private func search(_ submitted: Request) async {
        let query = submitted.query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty, let property else { return }
        do {
            if submitted.submission == 0 || finishedQuery != submitted.query {
                try await Task.sleep(for: .milliseconds(250))
            }
            let hits = try await property.search(query)
            try Task.checkCancellation()
            guard request == submitted else { return }
            results = Dictionary(grouping: hits.compactMap { hit in
                SearchDestination(rawValue: hit.kind).map { ($0, hit) }
            }, by: \.0).mapValues { $0.map(\.1) }
            finishedQuery = submitted.query
            failed = false
        } catch is CancellationError {
            return
        } catch {
            guard request == submitted else { return }
            finishedQuery = submitted.query
            failed = true
        }
    }

    private struct Request: Hashable {
        var query = ""
        var submission = 0
    }
}
