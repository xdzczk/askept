import AsKeptCore
import SwiftUI

struct WarrantyDraft {
    var provider: String
    var start: PartialDateDraft
    var end: PartialDateDraft
    var terms: String
    var contactID: EntityID?

    init(_ warranty: Warranty? = nil) {
        provider = warranty?.provider ?? ""
        start = PartialDateDraft(warranty?.startsOn)
        end = PartialDateDraft(warranty?.endsOn)
        terms = warranty?.terms ?? ""
        contactID = warranty?.contactID
    }

    func make(id: EntityID, componentID: EntityID, createdAt: Instant, updatedAt: Instant) throws -> Warranty {
        let startsOn = try start.optionalDate()
        let endsOn = try end.optionalDate()
        if let startsOn, let endsOn, startsOn.earliest > endsOn.latest {
            throw FormError.warrantyDates
        }
        return Warranty(
            id: id, componentID: componentID, createdAt: createdAt, updatedAt: updatedAt,
            provider: PropertyDraft.blank(provider), startsOn: startsOn, endsOn: endsOn,
            terms: PropertyDraft.blank(terms), contactID: contactID
        )
    }
}

struct WarrantySection: View {
    let property: PropertyScreenModel
    let componentID: EntityID
    @State private var adding = false

    var body: some View {
        let warranties = property.snapshot?.warranties.filter { $0.componentID == componentID } ?? []
        if !warranties.isEmpty || property.canEdit {
            Section("Warranties") {
                ForEach(warranties, id: \.id) { warranty in
                    NavigationLink {
                        WarrantyDetail(property: property, id: warranty.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(warranty.provider ?? String(localized: "Warranty"))
                            if let end = warranty.endsOn {
                                Text("Ends \(RecordDate.label(end))")
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if property.canEdit {
                    Button("Add warranty", systemImage: "plus") { adding = true }
                        .accessibilityIdentifier("addWarranty")
                }
            }
            .sheet(isPresented: $adding) {
                WarrantyForm(property: property, draft: WarrantyDraft(), title: "New warranty") {
                    try await property.saveWarranty($0, for: componentID)
                }
            }
        }
        if warranties.isEmpty {
            // A warranty document can be present before a warranty has been entered.
            RelatedDocuments(property: property, target: .component(componentID), kind: .AttachmentKind.warranty,
                             allowsAdding: false)
        }
    }
}

struct WarrantyDetail: View {
    let property: PropertyScreenModel
    let id: EntityID
    @State private var editing = false
    @State private var deleting = false
    @State private var working = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let snapshot = property.snapshot, let warranty = snapshot.warranties.first(where: { $0.id == id }) {
            List {
                Section {
                    LabeledContent("Component", value: property.subjectTitle(.component(warranty.componentID)))
                    if let start = warranty.startsOn { LabeledContent("Starts", value: RecordDate.label(start)) }
                    if let end = warranty.endsOn { LabeledContent("Ends", value: RecordDate.label(end)) }
                    if let contact = snapshot.contacts.first(where: { $0.id == warranty.contactID }) {
                        NavigationLink {
                            ContactDetail(property: property, id: contact.id)
                        } label: { LabeledContent("Contact", value: contact.name) }
                    }
                    if let terms = warranty.terms {
                        LabeledContent("Terms", value: terms)
                    }
                }
                RelatedDocuments(property: property, target: .component(warranty.componentID), kind: .AttachmentKind.warranty)
                if property.canEdit {
                    Section {
                        Button("Delete warranty…", role: .destructive) { deleting = true }
                    }
                }
            }
            .recordList()
            .disabled(working)
            .navigationTitle(warranty.provider ?? String(localized: "Warranty"))
            .toolbar {
                if property.canEdit { Button("Edit warranty") { editing = true }.disabled(working) }
            }
            .sheet(isPresented: $editing) {
                WarrantyForm(property: property, draft: WarrantyDraft(warranty), title: "Edit warranty") {
                    try await property.saveWarranty($0, for: warranty.componentID, id: id)
                }
            }
            .confirmationDialog("Delete this warranty?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete warranty", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("Warranty documents stay linked to the component.")
            }
            .alert("Could not delete warranty", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        } else {
            ContentUnavailableView("Warranty unavailable", systemImage: "checkmark.shield")
        }
    }

    private func delete() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await property.deleteWarranty(id)
                dismiss()
            } catch { message = Phrasing.message(for: error) }
        }
    }
}

private struct WarrantyForm: View {
    let property: PropertyScreenModel
    @State var draft: WarrantyDraft
    var title: LocalizedStringKey
    var save: (WarrantyDraft) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Provider", text: $draft.provider)
                Picker("Contact", selection: $draft.contactID) {
                    Text("No contact").tag(EntityID?.none)
                    ForEach(property.contacts) { Text($0.name).tag(Optional($0.id)) }
                }
                TextField("Terms", text: $draft.terms, axis: .vertical)
                Section("Start date (optional)") { PartialDateFields(draft: $draft.start) }
                Section("End date (optional)") { PartialDateFields(draft: $draft.end) }
            }
            .recordForm()
            .disabled(working)
            .navigationTitle(title)
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { commit() }.keyboardShortcut(.defaultAction).disabled(working)
                }
            }
            .alert("Could not save warranty", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        }
        .interactiveDismissDisabled(working)
    }

    private func commit() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await save(draft)
                dismiss()
            } catch { message = Phrasing.message(for: error) }
        }
    }
}
