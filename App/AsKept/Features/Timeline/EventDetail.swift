import AsKeptCore
import SwiftUI

struct EventDetail: View {
    let property: PropertyScreenModel
    let id: EntityID
    @State private var editing = false

    var body: some View {
        if let event = property.snapshot?.events.first(where: { $0.id == id }) {
            List {
                RecordHeading(title: event.title) {
                    Text(RecordDate.label(event.occurredOn))
                }
                .recordHeadingRow()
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
            .recordList()
            #if os(iOS)
            .toolbarTitleDisplayMode(.inline)
            .toolbar(removing: .title)
            #endif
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
    var attachment: Attachment?

    var body: some View {
        HStack(alignment: .top, spacing: RecordSpacing.label) {
            Image(systemName: icon)
                .foregroundStyle(BrandColor.accent)
                .frame(minWidth: 20)
                .padding(.top, RecordSpacing.tight + 2)
                .accessibilityHidden(true)
            RecordRow(title: Text(event.title)) {
                Text(RecordDate.label(event.occurredOn))
                let kind = EventEntry.label(event.kind)
                Text(showSubject ? "\(kind) · \(property.subjectTitle(event.subject))" : kind)
                    .font(.caption).foregroundStyle(BrandColor.tertiaryText)
                if let attachment {
                    Text(attachment.title ?? attachment.filename)
                        .font(.caption).foregroundStyle(BrandColor.tertiaryText)
                }
            }
            if let attachment {
                Spacer(minLength: 0)
                RecordThumbnail(property: property, attachment: attachment)
            }
        }
        .accessibilityElement(children: .combine)
    }

    private var icon: String {
        switch event.kind {
        case .EventKind.serviced, .EventKind.repaired, .EventKind.refinished: "wrench"
        case .EventKind.installed, .EventKind.replaced, .EventKind.removed, .EventKind.modified: "shippingbox"
        case .EventKind.inspected: "checkmark.magnifyingglass"
        case .EventKind.warrantyClaim: "doc.text"
        case .EventKind.skipped: "forward.end"
        default: "text.alignleft"
        }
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
