import AsKeptCore
import SwiftUI

struct TimelineView: View {
    let property: PropertyScreenModel?
    @State private var kind = ""
    @State private var subject = SubjectChoice.property
    @State private var composing = false
    @State private var editing: Event?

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
                            Button {
                                editing = entry.event
                            } label: {
                                VStack(alignment: .leading, spacing: 2) {
                                    Text(entry.event.title)
                                    Text("\(entry.label) · \(entry.event.kind.rawValue)")
                                        .font(.subheadline)
                                        .foregroundStyle(.secondary)
                                }
                            }
                            .disabled(!property.canEdit)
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
                title: "Log an event"
            ) { draft in
                Task {
                    try? await property.logEvent(draft)
                    composing = false
                }
            }
        }
        .sheet(item: $editing) { event in
            EventEditor(property: property, event: event)
        }
    }
}

struct HistorySection: View {
    let property: PropertyScreenModel
    var subject: SubjectRef
    @State private var composing = false
    @State private var editing: Event?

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
                        Button {
                            editing = entry.event
                        } label: {
                            VStack(alignment: .leading) {
                                Text(entry.event.title)
                                Text(entry.label)
                                    .font(.subheadline)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .disabled(!property.canEdit)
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
                title: "Log an event"
            ) { draft in
                Task {
                    try? await property.logEvent(draft)
                    composing = false
                }
            }
        }
        .sheet(item: $editing) { event in
            EventEditor(property: property, event: event)
        }
    }
}

private struct EventEditor: View {
    let property: PropertyScreenModel
    var event: Event
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    var body: some View {
        EventForm(
            property: property,
            draft: EventDraft.from(event, currency: property.snapshot?.property.currencyCode ?? ""),
            title: "Edit event",
            onDelete: {
                Task {
                    do {
                        try await property.deleteEvent(event.id)
                        dismiss()
                    } catch {
                        message = Phrasing.message(for: error)
                    }
                }
            }
        ) { draft in
            Task {
                do {
                    try await property.updateEvent(event.id, draft: draft)
                    dismiss()
                } catch {
                    message = Phrasing.message(for: error)
                }
            }
        }
        .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }
}

struct EventForm: View {
    let property: PropertyScreenModel
    @State var draft: EventDraft
    var title: String
    var onDelete: (() -> Void)?
    var save: (EventDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?
    @State private var confirmingDeletion = false

    var body: some View {
        NavigationStack {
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
                if onDelete != nil {
                    Button("Delete event…", role: .destructive) { confirmingDeletion = true }
                }
            }
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { commit() }
                        .accessibilityIdentifier("saveEvent")
                }
            }
            .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
            .confirmationDialog("Delete this event from the record?", isPresented: $confirmingDeletion, titleVisibility: .visible) {
                Button("Delete Event", role: .destructive) { onDelete?() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("This removes the event from the property history on this device.")
            }
        }
    }

    private func commit() {
        do {
            _ = try EventEntry.partialDate(draft)
            _ = try EventEntry.cost(draft)
            _ = try required(draft.title)
            save(draft)
        } catch {
            message = Phrasing.message(for: error)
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
