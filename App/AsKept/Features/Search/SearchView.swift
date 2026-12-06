import AsKeptCore
import AsKeptStore
import SwiftUI
#if os(macOS)
import AppKit
#endif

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

    @MainActor @ViewBuilder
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
    #if os(iOS)
    @FocusState private var focused: Bool
    #endif
    @Environment(\.dynamicTypeSize) private var typeSize

    var body: some View {
        List {
            if request.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
                ContentUnavailableView(
                    "Find something in this property",
                    systemImage: "magnifyingglass",
                    description: Text("Try a model number, contractor, photo title, or a detail you remember.")
                )
                .recordHeadingRow()
            } else if finishedQuery != request.query {
                ProgressView("Searching").recordHeadingRow()
            } else if failed {
                ContentUnavailableView {
                    Label("Search unavailable", systemImage: "exclamationmark.magnifyingglass")
                } description: {
                    Text("AsKept could not search this record.")
                } actions: {
                    Button("Try again") { request.submission += 1 }
                }
                .recordHeadingRow()
            } else if results.isEmpty {
                ContentUnavailableView.search(text: request.query).recordHeadingRow()
            } else if let property {
                ForEach(SearchDestination.allCases) { destination in
                    if let hits = results[destination] {
                        Section {
                            ForEach(hits, id: \.id) { hit in
                                NavigationLink {
                                    destination.view(id: hit.id, library: library, property: property)
                                } label: {
                                    RecordRow(title: Text(hit.title)) {
                                        if let context = context(for: hit, destination: destination, property: property) {
                                            Text(context).lineLimit(typeSize.isAccessibilitySize ? nil : 2)
                                        }
                                    }
                                }
                                .accessibilityIdentifier("search-result-\(destination.rawValue)")
                                .recordRowSurface()
                            }
                        } header: {
                            RecordSectionHeading(title: Text(destination.title))
                        }
                    }
                }
            }
        }
        .recordList()
        .safeAreaInset(edge: .top, spacing: 0) { searchBar }
        .navigationTitle("Search")
        .recordInlineTitle()
        .task(id: request) { await search(request) }
    }

    private var searchBar: some View {
        Group {
            #if os(macOS)
            RecordSearchField(query: $request.query) { request.submission += 1 }
            #else
                HStack(spacing: RecordSpacing.row) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(BrandColor.tertiaryText)
                        .accessibilityHidden(true)
                    TextField("Search this property", text: $request.query)
                        .textFieldStyle(.plain)
                        .accessibilityIdentifier("searchField")
                        .focused($focused)
                        .submitLabel(.search)
                        .onSubmit {
                            request.submission += 1
                            focused = false
                        }
                    if !request.query.isEmpty {
                        Button("Clear search", systemImage: "xmark.circle.fill") { request.query = "" }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                    }
                }
                .padding(.horizontal, RecordSpacing.label)
                .padding(.vertical, RecordSpacing.row)
                .frame(minHeight: 44)
                .background(BrandColor.secondaryBackground, in: RoundedRectangle(cornerRadius: RecordSpacing.thumbnailRadius))
            #endif
        }
        .frame(maxWidth: 720)
        .padding(.horizontal, RecordSpacing.section)
        .padding(.vertical, RecordSpacing.row)
        .frame(maxWidth: .infinity)
        .background(BrandColor.background)
    }

    private func context(for hit: SearchHit, destination: SearchDestination, property: PropertyScreenModel) -> String? {
        if destination == .component, let component = property.components.first(where: { $0.id == hit.id }) {
            let identity = [component.manufacturer, component.model, component.serialNumber]
                .compactMap { $0 }
                .filter { !$0.isEmpty && $0 != hit.title }
            let matching = identity.filter { field in
                request.query.split(whereSeparator: \.isWhitespace).contains { field.localizedStandardContains(String($0)) }
            }
            if !matching.isEmpty {
                let maker = identity.first.flatMap { $0 == component.manufacturer && !matching.contains($0) ? $0 : nil }
                return ([maker].compactMap { $0 } + matching).joined(separator: " · ")
            }
        }
        let prefix = "\(hit.title) "
        let excerpt = hit.excerpt.hasPrefix(prefix) ? String(hit.excerpt.dropFirst(prefix.count)) : hit.excerpt
        return excerpt == hit.title || excerpt.isEmpty ? nil : excerpt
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
            Diagnostics.failure("search", error)
            finishedQuery = submitted.query
            failed = true
        }
    }

    private struct Request: Hashable {
        var query = ""
        var submission = 0
    }
}

#if os(macOS)
/// Own the native field editor when this search destination is mounted in the split view.
private struct RecordSearchField: NSViewRepresentable {
    @Binding var query: String
    let submit: () -> Void

    func makeNSView(context: Context) -> NSSearchField {
        let field = SearchField()
        field.placeholderString = String(localized: "Search this property")
        field.setAccessibilityIdentifier("searchField")
        field.setAccessibilityLabel(String(localized: "Search this property"))
        field.delegate = context.coordinator
        field.sendsWholeSearchString = true
        field.target = context.coordinator
        field.action = #selector(Coordinator.didSubmit(_:))
        return field
    }

    func updateNSView(_ field: NSSearchField, context: Context) {
        context.coordinator.parent = self
        if field.stringValue != query { field.stringValue = query }
    }

    func makeCoordinator() -> Coordinator { Coordinator(parent: self) }

    private final class SearchField: NSSearchField {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            Task { @MainActor [weak self] in
                guard let self, let window else { return }
                window.makeFirstResponder(self)
            }
        }
    }

    final class Coordinator: NSObject, NSSearchFieldDelegate {
        var parent: RecordSearchField

        init(parent: RecordSearchField) { self.parent = parent }

        // AppKit delivers both callbacks on the main thread. The checker cannot see that,
        // so the values cross into the main-actor update explicitly.
        func controlTextDidChange(_ notification: Notification) {
            nonisolated(unsafe) let coordinator = self
            nonisolated(unsafe) let notification = notification
            MainActor.assumeIsolated {
                guard let field = notification.object as? NSSearchField else { return }
                coordinator.parent.query = field.stringValue
            }
        }

        @objc func didSubmit(_ field: NSSearchField) {
            nonisolated(unsafe) let coordinator = self
            let field = field
            MainActor.assumeIsolated {
                coordinator.parent.query = field.stringValue
                coordinator.parent.submit()
            }
        }
    }
}
#endif
