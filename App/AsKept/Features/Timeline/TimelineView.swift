import AsKeptCore
import SwiftUI

struct TimelineView: View {
    let property: PropertyScreenModel?
    @State private var kind = ""
    @State private var subject = SubjectChoice.property
    @State private var composing = false

    var body: some View {
        Group {
            if let property {
                list(property)
            } else {
                ProgressView("Opening the record")
            }
        }
        .navigationTitle("Timeline")
        .accessibilityIdentifier("timeline")
    }

    private func list(_ property: PropertyScreenModel) -> some View {
        let years = property.timeline(kinds: kind.isEmpty ? [] : [kind], subject: subject.ref)
        return List {
            Section {
                Picker("Kind", selection: $kind) {
                    Text("All kinds").tag("")
                    ForEach(EventEntry.kinds, id: \.self) { item in
                        Text(item).tag(item)
                    }
                }
                Picker("Subject", selection: $subject) {
                    Text("Everything").tag(SubjectChoice.property)
                    ForEach(property.spaces) { space in
                        Text(space.name).tag(SubjectChoice.space(space.id))
                    }
                    ForEach(property.systems) { system in
                        Text(system.name).tag(SubjectChoice.system(system.id))
                    }
                    ForEach(property.components) { component in
                        Text(component.name).tag(SubjectChoice.component(component.id))
                    }
                }
                if property.canEdit {
                    Button("Log an event") { composing = true }
                        .accessibilityIdentifier("logEvent")
                }
            }
            if years.isEmpty {
                Section {
                    Text("Nothing is recorded for this filter.")
                }
            }
            ForEach(years, id: \.year) { year in
                Section(String(year.year)) {
                    ForEach(year.months, id: \.heading) { month in
                        if month.undatedWithinYear {
                            Text(month.heading)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        } else if year.months.count > 1 || month.undatedWithinYear {
                            Text(month.heading)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                        }
                        ForEach(month.entries, id: \.event.id) { entry in
                            NavigationLink {
                                EventDetail(property: property, id: entry.event.id)
                            } label: {
                                EventRow(event: entry.event, property: property)
                            }
                            .accessibilityIdentifier("timeline-\(entry.event.id.rawValue)")
                        }
                    }
                }
            }
        }
        .sheet(isPresented: $composing) {
            EventForm(
                property: property,
                draft: EventDraft(currency: property.snapshot?.property.currencyCode ?? ""),
                title: "Log an event",
                attachingAfterSave: true,
                save: { try await property.logEvent($0) }
            )
        }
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
                        Text(month.heading)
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
                draft: EventDraft(subject: subject, currency: property.snapshot?.property.currencyCode ?? ""),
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
    var title: String
    var onDelete: (() async throws -> Void)?
    var attachingAfterSave = false
    var save: (EventDraft) async throws -> EntityID
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var confirmingDeletion = false
    @State private var savedEvent: EntityID?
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
                Picker("Kind", selection: $draft.kind) {
                    ForEach(EventEntry.kinds, id: \.self) { Text($0).tag($0) }
                }
                TextField("Title", text: $draft.title)
                    .accessibilityIdentifier("eventTitle")
                Picker("Precision", selection: $draft.precision) {
                    Text("Year").tag(DatePrecision.year)
                    Text("Month").tag(DatePrecision.month)
                    Text("Day").tag(DatePrecision.day)
                }
                TextField("Year", text: $draft.year)
                    .accessibilityIdentifier("eventYear")
                if draft.precision != .year {
                    TextField("Month", text: $draft.month)
                }
                if draft.precision == .day {
                    TextField("Day", text: $draft.day)
                }
                Picker("Subject", selection: $draft.subject) {
                    Text("The property").tag(SubjectRef.property)
                    ForEach(property.spaces) { space in
                        Text(space.name).tag(SubjectRef.space(space.id))
                    }
                    ForEach(property.systems) { system in
                        Text(system.name).tag(SubjectRef.system(system.id))
                    }
                    ForEach(property.components) { component in
                        Text(component.name).tag(SubjectRef.component(component.id))
                    }
                }
                Picker("Contact", selection: $draft.contactID) {
                    Text("None").tag(EntityID?.none)
                    ForEach(property.snapshot?.contacts ?? []) { contact in
                        Text(contact.name).tag(Optional(contact.id))
                    }
                }
                TextField("Cost in minor units", text: $draft.costMinor)
                    .accessibilityIdentifier("eventCost")
                TextField("Currency", text: $draft.currency)
                TextField("Notes", text: $draft.notes, axis: .vertical)
                if attachingAfterSave {
                    Button("Save and attach document", systemImage: "paperclip") { commit(attach: true) }
                        .accessibilityIdentifier("saveAndAttachEvent")
                }
                if onDelete != nil {
                    Button("Delete event…", role: .destructive) { confirmingDeletion = true }
                }
            }
            .disabled(working)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                        .disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { commit() }
                        .disabled(working)
                        .accessibilityIdentifier("saveEvent")
                }
            }
            .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
            .confirmationDialog("Delete this event from the record?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
                if let onDelete {
                    Button("Delete Event", role: .destructive) { perform { try await onDelete() } }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the event from the property history on this device.")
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
    case property
    case space(EntityID)
    case system(EntityID)
    case component(EntityID)

    var ref: SubjectRef? {
        switch self {
        case .property: nil
        case .space(let id): .space(id)
        case .system(let id): .system(id)
        case .component(let id): .component(id)
        }
    }
}

extension Event: Identifiable {}
