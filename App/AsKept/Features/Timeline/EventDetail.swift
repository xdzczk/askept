import AsKeptCore
import SwiftUI

struct EventDetail: View {
    let property: PropertyScreenModel
    let id: EntityID
    @State private var editing = false

    var body: some View {
        if let event = property.snapshot?.events.first(where: { $0.id == id }) {
            List {
                Section {
                    LabeledContent("Kind", value: EventEntry.label(event.kind))
                    LabeledContent("Date", value: RecordDate.label(event.occurredOn))
                    LabeledContent("Subject", value: property.subjectTitle(event.subject))
                    if let contact = property.snapshot?.contacts.first(where: { $0.id == event.contactID }) {
                        NavigationLink {
                            ContactDetail(property: property, id: contact.id)
                        } label: { LabeledContent("Contact", value: contact.name) }
                    }
                    if let cost = event.cost { LabeledContent("Cost", value: MoneyEntry.label(cost)) }
                    if let notes = event.notes { Text(notes) }
                }
                RelatedDocuments(property: property, target: .event(id))
            }
            .navigationTitle(event.title)
            .accessibilityIdentifier("eventDetail")
            .modifier(DocumentDrop(property: property, target: .event(id)))
            .toolbar {
                if property.canEdit { Button("Edit event") { editing = true } }
            }
            .sheet(isPresented: $editing) { EventEditor(property: property, event: event) }
        } else {
            ContentUnavailableView("Event unavailable", systemImage: "clock")
        }
    }
}

struct EventRow: View {
    let event: Event
    let property: PropertyScreenModel
    var showSubject = true

    var body: some View {
        VStack(alignment: .leading, spacing: 3) {
            Text(event.title)
            Text("\(RecordDate.label(event.occurredOn)) · \(EventEntry.label(event.kind))")
                .font(.subheadline)
                .foregroundStyle(.secondary)
            if showSubject {
                Text(property.subjectTitle(event.subject))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .accessibilityElement(children: .combine)
    }
}

extension PropertyScreenModel {
    func newEventDraft(subject: SubjectRef = .property) -> EventDraft {
        var draft = EventDraft(subject: subject, currency: snapshot?.property.currencyCode ?? "")
        if let today = today() { draft.date = PartialDateDraft(.day(today)) }
        return draft
    }

    func subjectTitle(_ subject: SubjectRef) -> String {
        switch subject {
        case .property: snapshot?.property.name ?? String(localized: "Property")
        case .component(let id): linkTitle(.component(id))
        case .system(let id): linkTitle(.system(id))
        case .space(let id): linkTitle(.space(id))
        }
    }
}
