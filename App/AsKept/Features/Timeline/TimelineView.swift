import AsKeptCore
import SwiftUI

struct TimelineView: View {
    let property: PropertyScreenModel?
    @State private var kind = ""
    @State private var subject = SubjectChoice.everything
    @State private var composing = false
    @State private var limit = 100

    var body: some View {
        Group {
            if let property {
                list(property)
            } else {
                ProgressView("Opening the record")
            }
        }
        .navigationTitle("Timeline")
        .recordInlineTitle()
        .accessibilityIdentifier("timeline")
    }

    private func list(_ property: PropertyScreenModel) -> some View {
        let years = property.timeline(kinds: kind.isEmpty ? [] : [kind], subject: subject.ref, limit: limit + 1)
        let count = years.reduce(0) { total, year in
            total + year.months.reduce(0) { $0 + $1.entries.count }
        }
        let kinds = Set(EventEntry.kinds).union(property.snapshot?.events.map { $0.kind.rawValue } ?? []).sorted()
        let documents = eventDocuments(property.snapshot?.attachments ?? [])
        return List {
            let filters = activeFilters(property)
            if !filters.isEmpty { RecordFilterSummary(filters: filters, clear: clearFilters) }
            if years.isEmpty {
                Section {
                    ContentUnavailableView("No matching events", systemImage: "clock",
                                           description: Text("Nothing is recorded for this filter."))
                        .recordHeadingRow()
                }
            }
            ForEach(years, id: \.year) { year in
                Section {
                    ForEach(year.months, id: \.heading) { month in
                        if month.undatedWithinYear || year.months.count > 1 {
                            Text(RecordDate.heading(month))
                                .font(.subheadline.weight(.semibold))
                                .foregroundStyle(BrandColor.secondaryText)
                                .accessibilityAddTraits(.isHeader)
                                .recordRowSurface()
                        }
                        ForEach(month.entries, id: \.event.id) { entry in
                            NavigationLink {
                                EventDetail(property: property, id: entry.event.id)
                            } label: {
                                EventRow(event: entry.event, property: property, attachment: documents[entry.event.id])
                            }
                            .accessibilityIdentifier("timeline-\(entry.event.id.rawValue)")
                            .recordRowSurface()
                        }
                    }
                } header: {
                    RecordSectionHeading(title: Text(String(year.year)))
                }
            }
            if count > limit {
                Button("Show older history") { limit += 100 }
            }
        }
        .recordList()
        .toolbar {
            ToolbarItem(placement: .primaryAction) {
                Menu("Filter timeline", systemImage: "line.3.horizontal.decrease") {
                    Picker("Kind", selection: $kind) {
                        Text("All kinds").tag("")
                        ForEach(kinds, id: \.self) { item in
                            Text(Vocabulary(item).map(EventEntry.label) ?? item).tag(item)
                        }
                    }
                    Picker("Subject", selection: $subject) {
                        Text("Everything").tag(SubjectChoice.everything)
                        Text("The property").tag(SubjectChoice.property)
                        ForEach(property.spaces) { space in Text(space.name).tag(SubjectChoice.space(space.id)) }
                        ForEach(property.systems) { system in Text(system.name).tag(SubjectChoice.system(system.id)) }
                        ForEach(property.components) { component in Text(component.name).tag(SubjectChoice.component(component.id)) }
                    }
                    if !activeFilters(property).isEmpty { Button("Clear filters", action: clearFilters) }
                }
                .accessibilityIdentifier("timelineFilters")
            }
            if property.canEdit {
                ToolbarItem(placement: .primaryAction) {
                    Button("Log an event", systemImage: "plus") { composing = true }
                        .accessibilityIdentifier("logEvent")
                        #if os(macOS)
                        .keyboardShortcut("l")
                        #endif
                }
            }
        }
        .onChange(of: kind) { limit = 100 }
        .onChange(of: subject) { limit = 100 }
        .sheet(isPresented: $composing) {
            EventForm(
                property: property,
                draft: property.newEventDraft(),
                title: "Log an event",
                attachingAfterSave: true,
                save: { try await property.logEvent($0) }
            )
        }
    }

    private func activeFilters(_ property: PropertyScreenModel) -> [String] {
        [kind.isEmpty ? nil : Vocabulary(kind).map(EventEntry.label) ?? kind, subject.ref.map(property.subjectTitle)]
            .compactMap { $0 }
    }

    private func clearFilters() {
        kind = ""
        subject = .everything
    }

    private func eventDocuments(_ attachments: [Attachment]) -> [EntityID: Attachment] {
        var result: [EntityID: Attachment] = [:]
        for attachment in attachments {
            for link in attachment.links {
                guard case .event(let id) = link.target else { continue }
                if result[id] == nil || (result[id]?.kind != .AttachmentKind.photo && attachment.kind == .AttachmentKind.photo) {
                    result[id] = attachment
                }
            }
        }
        return result
    }
}

struct HistorySection: View {
    let property: PropertyScreenModel
    var subject: SubjectRef
    @State private var composing = false

    var body: some View {
        let years = property.timeline(subject: subject)
        Section("History") {
            if years.isEmpty {
                Text("Nothing recorded yet.")
            }
            ForEach(years, id: \.year) { year in
                ForEach(year.months, id: \.heading) { month in
                    if month.undatedWithinYear {
                        Text(RecordDate.heading(month))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(month.entries, id: \.event.id) { entry in
                        NavigationLink {
                            EventDetail(property: property, id: entry.event.id)
                        } label: {
                            EventRow(event: entry.event, property: property, showSubject: false)
                        }
                    }
                }
            }
            if property.canEdit {
                Button("Log an event") { composing = true }
            }
        }
        .sheet(isPresented: $composing) {
            EventForm(
                property: property,
                draft: property.newEventDraft(subject: subject),
                title: "Log an event",
                attachingAfterSave: true,
                save: { try await property.logEvent($0) }
            )
        }
    }
}

struct EventEditor: View {
    let property: PropertyScreenModel
    var event: Event

    var body: some View {
        EventForm(
            property: property,
            draft: EventDraft.from(event, currency: property.snapshot?.property.currencyCode ?? ""),
            title: "Edit event",
            onDelete: { try await property.deleteEvent(event.id) }
        ) { draft in
            try await property.updateEvent(event.id, draft: draft)
            return event.id
        }
    }
}

struct EventForm: View {
    let property: PropertyScreenModel
    @State var draft: EventDraft
    var title: LocalizedStringKey
    var onDelete: (() async throws -> Void)?
    var attachingAfterSave = false
    var maintenanceRule: MaintenanceRule?
    var save: (EventDraft) async throws -> EntityID
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var confirmingDeletion = false
    @State private var savedEvent: EntityID?
    @FocusState private var titleFocused: Bool
    @State private var working = false

    var body: some View {
        NavigationStack {
            if let savedEvent {
                EventDetail(property: property, id: savedEvent)
                    .toolbar {
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                        }
                    }
            } else {
                editor
            }
        }
        .interactiveDismissDisabled(working)
    }

    private var editor: some View {
        Form {
            Section("What happened") {
                TextField("Title", text: $draft.title)
                    .focused($titleFocused)
                    .accessibilityIdentifier("eventTitle")
                if let maintenanceRule {
                    LabeledContent("Kind", value: EventEntry.label(maintenanceRule.eventKind))
                } else {
                    OpenVocabularyPicker("Kind", value: $draft.kind, choices: EventEntry.kinds,
                                         label: { Vocabulary($0).map(EventEntry.label) ?? $0 })
                }
                if maintenanceRule != nil || draft.ruleID != nil {
                    LabeledContent("Subject", value: property.subjectTitle(draft.subject))
                } else {
                    SubjectPicker(property: property, subject: $draft.subject)
                }
            }
            Section("Recorded date") {
                PartialDateFields(draft: $draft.date)
                if let maintenanceRule, let today = property.today() {
                    maintenancePreview(maintenanceRule, today: today)
                }
            }
            Section("Work details") {
                ContactPicker(property: property, selection: $draft.contactID)
                TextField("Amount", text: $draft.costAmount)
                    .numericEntry(decimal: true)
                    .accessibilityIdentifier("eventCost")
                TextField("Currency code", text: $draft.currency)
                TextField("Notes", text: $draft.notes, axis: .vertical)
            }
            if attachingAfterSave {
                Button("Save and attach document", systemImage: "paperclip") { commit(attach: true) }
                    .accessibilityIdentifier("saveAndAttachEvent")
            }
            if onDelete != nil {
                Button("Delete event…", role: .destructive) { confirmingDeletion = true }
            }
        }
        .recordForm()
        .disabled(working)
        .navigationTitle(title)
        .toolbar {
            ToolbarItem(placement: .cancellationAction) {
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .disabled(working)
            }
            ToolbarItem(placement: .confirmationAction) {
                Button("Save") { commit() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(working)
                    .accessibilityIdentifier("saveEvent")
            }
        }
        .alert("Could not save event", isPresented: $message.isPresent) {
            Button("OK", role: .cancel) {}
        } message: { Text(message ?? "") }
        .confirmationDialog("Delete this event from the record?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
            if let onDelete {
                Button("Delete event", role: .destructive) { perform { try await onDelete() } }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("This removes the event from the property history on this device.")
        }
        #if os(macOS)
        .onAppear { titleFocused = true }
        #endif
    }

    @ViewBuilder
    private func maintenancePreview(_ rule: MaintenanceRule, today: CivilDate) -> some View {
        if let date = draft.date.validDate {
            if let next = property.logPreview(ruleID: rule.id, on: date, today: today) {
                Text(MaintenancePhrasing.nextDue(next))
                    .accessibilityIdentifier("nextDuePreview")
            } else {
                Text("No next date is available for this rule.")
            }
        }
    }

    private func commit(attach: Bool = false) {
        do {
            _ = try EventEntry.partialDate(draft)
            _ = try EventEntry.cost(draft)
            _ = try required(draft.title)
            let submitted = draft
            perform(dismissAfter: !attach) {
                let id = try await save(submitted)
                if attach { savedEvent = id }
            }
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func perform(dismissAfter: Bool = true, _ operation: @escaping () async throws -> Void) {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await operation()
                if dismissAfter { dismiss() }
            } catch {
                message = Phrasing.message(for: error)
            }
        }
    }

    private func required(_ name: String) throws -> String {
        let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { throw FormError.emptyName }
        return trimmed
    }
}

private enum SubjectChoice: Hashable {
    case everything
    case property
    case space(EntityID)
    case system(EntityID)
    case component(EntityID)

    var ref: SubjectRef? {
        switch self {
        case .everything: nil
        case .property: .property
        case .space(let id): .space(id)
        case .system(let id): .system(id)
        case .component(let id): .component(id)
        }
    }
}

extension Event: @retroactive Identifiable {}
