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

    @Environment(\.dynamicTypeSize) private var typeSize

    private func dossier(_ property: PropertyScreenModel, snapshot: RecordSnapshot) -> some View {
        GeometryReader { geometry in
            let columns = typeSize.isAccessibilitySize ? 1 : (geometry.size.width >= 720 ? 3 : (geometry.size.width >= 380 ? 2 : 1))
            ScrollView {
                VStack(alignment: .leading, spacing: RecordSpacing.section) {
                    if showsSwitcher && library.records.count > 1 {
                        Picker("Property", selection: Bindable(library).selectedID) {
                            RecordPickerOptions(records: library.records)
                        }
                        .accessibilityIdentifier("propertySwitcher")
                    }
                    identity(snapshot.property)
                    if !property.isHeld { maintenance(property, wide: columns == 3) }
                    structure(property, snapshot: snapshot, columns: columns)
                    let layout = columns == 3
                        ? AnyLayout(HStackLayout(alignment: .top, spacing: RecordSpacing.section))
                        : AnyLayout(VStackLayout(alignment: .leading, spacing: RecordSpacing.section))
                    layout {
                        history(property)
                        documents(property, snapshot: snapshot)
                    }
                    if let notes = snapshot.property.notes, !notes.isEmpty {
                        Text(notes).font(.subheadline).foregroundStyle(BrandColor.secondaryText)
                    }
                }
                .frame(maxWidth: 935, alignment: .leading)
                .padding(.horizontal, columns == 3 ? RecordSpacing.page : RecordSpacing.section)
                .padding(.vertical, RecordSpacing.label)
                .frame(maxWidth: .infinity, alignment: .center)
            }
            .background(BrandColor.background)
        }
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

    private func identity(_ record: Property) -> some View {
        RecordHeading(title: record.name) {
            if let kind = record.kind, let year = record.builtYear {
                Text("\(kind.localizedCapitalized) · Built in \(String(year))")
            } else if let kind = record.kind {
                Text(kind.localizedCapitalized)
            } else if let year = record.builtYear {
                Text("Built in \(String(year))")
            }
            if let address = record.address { Text(address) }
        }
    }

    @ViewBuilder
    private func maintenance(_ property: PropertyScreenModel, wide: Bool) -> some View {
        if let summary = property.summaryForToday(), !summary.isHeld, !summary.hasUnsupportedRule {
            let layout = wide
                ? AnyLayout(HStackLayout(alignment: .top, spacing: RecordSpacing.label))
                : AnyLayout(VStackLayout(alignment: .leading, spacing: RecordSpacing.row))
            layout {
                Group {
                    if !summary.needsAttention.isEmpty {
                        let count = summary.needsAttention.count
                        summaryPanel("Needs attention", icon: "clock.badge.exclamationmark", tint: BrandColor.warning) {
                            Text(count == 1 ? "1 scheduled item needs attention" : "\(count) scheduled items need attention")
                        }
                    } else if summary.isAllClear {
                        summaryPanel("All clear", icon: "checkmark.circle", tint: BrandColor.positive) {
                            Text("Nothing is due in this maintenance summary.")
                        }
                    } else if !summary.expiringWarranties.isEmpty {
                        summaryPanel("Expiring warranties", icon: "doc.badge.clock", tint: BrandColor.warning) {
                            let count = summary.expiringWarranties.count
                            Text(count == 1 ? "1 warranty is expiring" : "\(count) warranties are expiring")
                        }
                    } else {
                        summaryPanel("Maintenance", icon: "calendar", tint: BrandColor.accent) {
                            Text("No work due now")
                        }
                    }
                }
                .accessibilityIdentifier("dossierMaintenance")
                if let next = summary.comingUp.first {
                    NavigationLink {
                        RuleDetail(property: property, id: next.ruleID)
                    } label: {
                        summaryPanel("Next maintenance", icon: "calendar", tint: BrandColor.accent) {
                            Text(next.title).foregroundStyle(BrandColor.primaryText)
                            Text(MaintenancePhrasing.status(next.phase, occurrence: next.occurrence))
                        }
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("dossierNextMaintenance")
                }
            }
        } else {
            summaryPanel("Maintenance summary unavailable", icon: "calendar.badge.exclamationmark", tint: BrandColor.warning) {
                Text("Some maintenance dates could not be evaluated.")
            }
        }
    }

    private func summaryPanel<Content: View>(
        _ title: LocalizedStringKey, icon: String, tint: Color, @ViewBuilder content: () -> Content
    ) -> some View {
        HStack(alignment: .top, spacing: RecordSpacing.label) {
            Image(systemName: icon).foregroundStyle(tint).accessibilityHidden(true)
            VStack(alignment: .leading, spacing: RecordSpacing.tight) {
                Text(title).font(.headline).foregroundStyle(BrandColor.primaryText)
                content().font(.subheadline).foregroundStyle(BrandColor.secondaryText)
            }
        }
        .padding(RecordSpacing.label)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background(BrandColor.surface, in: RoundedRectangle(cornerRadius: 10))
        .contentShape(.rect)
        .accessibilityElement(children: .combine)
    }

    private func structure(_ property: PropertyScreenModel, snapshot: RecordSnapshot, columns: Int) -> some View {
        VStack(alignment: .leading, spacing: RecordSpacing.row) {
            RecordSectionHeading(title: Text("Property record"))
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: RecordSpacing.row), count: columns), spacing: RecordSpacing.row) {
                route("Spaces", icon: "door.left.hand.open", count: snapshot.spaces.count) {
                    ContainersView(property: property, group: .spaces)
                }
                route("Systems", icon: "point.3.connected.trianglepath.dotted", count: snapshot.systems.count) {
                    ContainersView(property: property, group: .systems)
                }
                route("Components", icon: "shippingbox", count: snapshot.components.count) {
                    ComponentList(property: property)
                }
                .accessibilityIdentifier("propertyComponents")
                route("Documents", icon: "doc", count: snapshot.attachments.count) {
                    DocumentsView(property: property)
                }
                route("Contacts", icon: "person.2", count: snapshot.contacts.count) {
                    ContactList(property: property)
                }
                route("Maintenance rules", icon: "calendar") { RuleList(property: property) }
                    .accessibilityIdentifier("propertyRules")
            }
        }
    }

    private func route<Destination: View>(
        _ title: LocalizedStringKey, icon: String, count: Int? = nil, @ViewBuilder destination: () -> Destination
    ) -> some View {
        NavigationLink(destination: destination) {
            HStack(alignment: .firstTextBaseline, spacing: RecordSpacing.tight) {
                Image(systemName: icon).foregroundStyle(BrandColor.accent).accessibilityHidden(true)
                Text(title).foregroundStyle(BrandColor.primaryText).layoutPriority(1)
                Spacer(minLength: 2)
                if let count {
                    Text(count, format: .number).monospacedDigit().foregroundStyle(BrandColor.secondaryText)
                }
                Image(systemName: "chevron.forward")
                    .font(.caption.weight(.semibold)).foregroundStyle(BrandColor.tertiaryText)
                    .accessibilityHidden(true)
            }
            .font(.subheadline.weight(.medium))
            .padding(.horizontal, RecordSpacing.row)
            .padding(.vertical, RecordSpacing.tight)
            .frame(minHeight: 44, alignment: .leading)
            .background(BrandColor.surface, in: RoundedRectangle(cornerRadius: RecordSpacing.thumbnailRadius))
            .contentShape(.rect)
        }
        .buttonStyle(.plain)
    }

    private func history(_ property: PropertyScreenModel) -> some View {
        VStack(alignment: .leading, spacing: RecordSpacing.row) {
            RecordSectionHeading(title: Text("Recent history"))
            ForEach(property.timeline(limit: 3).flatMap(\.months).flatMap(\.entries), id: \.event.id) { entry in
                NavigationLink {
                    EventDetail(property: property, id: entry.event.id)
                } label: {
                    EventRow(event: entry.event, property: property)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                Divider().overlay(BrandColor.separator)
            }
            NavigationLink("Open timeline") { TimelineView(property: property) }
                .padding(.vertical, RecordSpacing.row)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func documents(_ property: PropertyScreenModel, snapshot: RecordSnapshot) -> some View {
        let attachments = snapshot.attachments.filter { $0.links.isEmpty }
        return VStack(alignment: .leading, spacing: RecordSpacing.row) {
            RecordSectionHeading(title: Text("Property documents"))
            if attachments.isEmpty {
                Text("Documents linked to rooms, equipment, or events are available in the document library.")
                    .font(.subheadline).foregroundStyle(BrandColor.secondaryText)
            }
            ForEach(attachments) { attachment in
                NavigationLink {
                    DocumentDetail(property: property, id: attachment.id)
                } label: {
                    DocumentRow(property: property, attachment: attachment)
                        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
                        .contentShape(.rect)
                }
                .buttonStyle(.plain)
                Divider().overlay(BrandColor.separator)
            }
            if property.canEdit { DocumentIntake(property: property, compact: true) }
            NavigationLink("Open documents") { DocumentsView(property: property) }
                .padding(.vertical, RecordSpacing.row)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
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
