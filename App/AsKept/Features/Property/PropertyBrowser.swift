import AsKeptCore
import AsKeptStore
import SwiftUI

struct PropertyBrowser: View {
    let library: LibraryScreenModel
    let property: PropertyScreenModel?
    var showsSwitcher = true
    @State private var editing = false
    @State private var addingProperty = false

    var body: some View {
        Group {
            if library.selectedNeedsNewerApp {
                NewerRecordPage()
            } else if let property, let snapshot = property.snapshot {
                dossier(property, snapshot: snapshot)
            } else {
                ProgressView("Opening the record")
            }
        }
        .navigationTitle(property?.snapshot?.property.name ?? String(localized: "Property"))
    }

    private func dossier(_ property: PropertyScreenModel, snapshot: RecordSnapshot) -> some View {
        List {
            if showsSwitcher && library.records.count > 1 {
                Section {
                    Picker("Property", selection: Bindable(library).selectedID) {
                        RecordPickerOptions(records: library.records)
                    }
                    .accessibilityIdentifier("propertySwitcher")
                    .recordRowSurface()
                }
            }
            Section {
                RecordHeading(title: snapshot.property.name) {
                    if let kind = snapshot.property.kind { Text(kind) }
                    if let address = snapshot.property.address { Text(address) }
                    if let year = snapshot.property.builtYear { Text("Built in \(String(year))") }
                }
                .recordHeadingRow()
                if let notes = snapshot.property.notes {
                    Text(notes)
                        .foregroundStyle(BrandColor.secondaryText)
                        .recordHeadingRow()
                }
            }
            Section {
                NavigationLink {
                    ContainersView(property: property, group: .spaces)
                } label: {
                    countRow("Spaces", icon: "door.left.hand.open", count: snapshot.spaces.count)
                }
                .recordRowSurface()
                NavigationLink {
                    ContainersView(property: property, group: .systems)
                } label: {
                    countRow("Systems", icon: "point.3.connected.trianglepath.dotted", count: snapshot.systems.count)
                }
                .recordRowSurface()
                NavigationLink {
                    ComponentList(property: property)
                } label: {
                    countRow("Components", icon: "shippingbox", count: snapshot.components.count)
                }
                .accessibilityIdentifier("propertyComponents")
                .recordRowSurface()
                NavigationLink {
                    DocumentsView(property: property)
                } label: {
                    countRow("Documents", icon: "doc", count: snapshot.attachments.count)
                }
                .recordRowSurface()
                NavigationLink {
                    ContactList(property: property)
                } label: {
                    countRow("Contacts", icon: "person.2", count: snapshot.contacts.count)
                }
                .recordRowSurface()
                NavigationLink {
                    RuleList(property: property)
                } label: { Label("Maintenance rules", systemImage: "calendar") }
                .accessibilityIdentifier("propertyRules")
                .recordRowSurface()
            } header: {
                RecordSectionHeading(title: Text("Property record"))
            }
            RecentHistory(property: property, alwaysShowTimelineLink: true)
            RelatedDocuments(property: property)
        }
        .recordList()
        #if os(iOS)
        .toolbarTitleDisplayMode(.inline)
        .toolbar(removing: .title)
        #endif
        .modifier(DocumentDrop(property: property))
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Property actions", systemImage: "ellipsis.circle") {
                    if property.canEdit { Button("Edit property") { editing = true } }
                    Button("Create another property") { addingProperty = true }
                }
                .accessibilityIdentifier("propertyActions")
            }
        }
        .sheet(isPresented: $editing) {
            PropertyForm(draft: .from(snapshot.property), title: "Edit property") { draft in
                try await property.updateProperty(draft)
                await library.reload()
            }
        }
        .sheet(isPresented: $addingProperty) { NewPropertyForm(library: library) }
    }

    private func countRow(_ title: LocalizedStringKey, icon: String, count: Int) -> some View {
        LabeledContent {
            Text(count, format: .number).monospacedDigit()
        } label: { Label(title, systemImage: icon) }
    }
}

struct RecentHistory: View {
    let property: PropertyScreenModel
    var alwaysShowTimelineLink = false

    var body: some View {
        let recent = property.timeline(limit: 3).flatMap(\.months).flatMap(\.entries)
        if !recent.isEmpty || alwaysShowTimelineLink {
            Section {
                ForEach(recent, id: \.event.id) { entry in
                    NavigationLink {
                        EventDetail(property: property, id: entry.event.id)
                    } label: { EventRow(event: entry.event, property: property) }
                    .recordRowSurface()
                }
                NavigationLink("Open timeline") { TimelineView(property: property) }
                    .recordRowSurface()
            } header: {
                RecordSectionHeading(title: Text("Recent history"))
            }
        }
    }
}
