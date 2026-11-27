import AsKeptCore
import SwiftUI

struct ContactList: View {
    let property: PropertyScreenModel
    @State private var adding = false

    var body: some View {
        List {
            if property.contacts.isEmpty {
                ContentUnavailableView(
                    "No contacts yet", systemImage: "person.2",
                    description: Text("Keep the details of contractors, installers, and suppliers here.")
                )
            }
            ForEach(property.contacts) { contact in
                NavigationLink {
                    ContactDetail(property: property, id: contact.id)
                } label: {
                    VStack(alignment: .leading) {
                        Text(contact.name)
                        if let context = contact.organization ?? contact.role {
                            Text(context).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
            if property.canEdit {
                Button("Add contact", systemImage: "plus") { adding = true }
                    .accessibilityIdentifier("addContact")
            }
        }
        .recordList()
        .navigationTitle("Contacts")
        .sheet(isPresented: $adding) {
            ContactForm(draft: ContactDraft(), title: "New contact", save: property.addContact)
        }
    }
}

struct ContactDetail: View {
    let property: PropertyScreenModel
    let id: EntityID
    @State private var editing = false
    @State private var deleting = false
    @State private var working = false
    @State private var message: String?
    @Environment(\.dismiss) private var dismiss

    var body: some View {
        if let snapshot = property.snapshot, let contact = snapshot.contacts.first(where: { $0.id == id }) {
            List {
                Section("Contact details") {
                    if let organization = contact.organization { LabeledContent("Organization", value: organization) }
                    if let role = contact.role { LabeledContent("Role", value: role) }
                    if let phone = contact.phone { contactField("Phone", phone, url: contactURL(scheme: "tel", value: phone)) }
                    if let email = contact.email { contactField("Email", email, url: contactURL(scheme: "mailto", value: email)) }
                    if let website = contact.website { contactField("Website", website, url: websiteURL(website)) }
                    if let address = contact.address { LabeledContent("Address", value: address) }
                    if let notes = contact.notes { Text(notes) }
                    if [contact.organization, contact.role, contact.phone, contact.email, contact.website, contact.address, contact.notes].allSatisfy({ $0 == nil }) {
                        Text("No contact details recorded.").foregroundStyle(.secondary)
                    }
                }
                relationships(snapshot)
                if property.canEdit {
                    Section {
                        if property.contactEventCount(id) == 0 {
                            Button("Delete contact…", role: .destructive) { deleting = true }
                        } else {
                            Text("This contact is named in the property history.")
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }
            .recordList()
            .disabled(working)
            .navigationTitle(contact.name)
            .toolbar {
                if property.canEdit { Button("Edit contact") { editing = true }.disabled(working) }
            }
            .sheet(isPresented: $editing) {
                ContactForm(draft: ContactDraft.from(contact), title: "Edit contact") {
                    try await property.updateContact(id, draft: $0)
                }
            }
            .confirmationDialog("Delete this contact?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete contact", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            } message: {
                Text("The contact will also be removed from any linked maintenance rules and warranties.")
            }
            .alert("Could not delete contact", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        } else {
            ContentUnavailableView("Contact unavailable", systemImage: "person.crop.circle")
        }
    }

    @ViewBuilder
    private func relationships(_ snapshot: RecordSnapshot) -> some View {
        let events = Timeline.group(snapshot.events.filter { $0.contactID == id }).flatMap(\.months).flatMap(\.entries).map(\.event)
        let rules = snapshot.maintenanceRules.filter { $0.contactID == id }
        let warranties = snapshot.warranties.filter { $0.contactID == id }

        if !events.isEmpty {
            Section("History") {
                ForEach(events) { event in
                    NavigationLink {
                        EventDetail(property: property, id: event.id)
                    } label: { EventRow(event: event, property: property) }
                }
            }
        }
        if !rules.isEmpty {
            Section("Maintenance") {
                ForEach(rules) { rule in
                    NavigationLink {
                        RuleDetail(property: property, id: rule.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(rule.title)
                            Text(property.subjectTitle(rule.subject)).font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
        if !warranties.isEmpty {
            Section("Warranties") {
                ForEach(warranties, id: \.id) { warranty in
                    NavigationLink {
                        WarrantyDetail(property: property, id: warranty.id)
                    } label: {
                        VStack(alignment: .leading) {
                            Text(warranty.provider ?? String(localized: "Warranty"))
                            Text(property.subjectTitle(.component(warranty.componentID)))
                                .font(.subheadline).foregroundStyle(.secondary)
                        }
                    }
                }
            }
        }
    }

    private func contactField(_ title: LocalizedStringKey, _ value: String, url: URL?) -> some View {
        LabeledContent(title) {
            if let url { Link(value, destination: url) } else { Text(value) }
        }
    }

    private func contactURL(scheme: String, value: String) -> URL? {
        var parts = URLComponents()
        parts.scheme = scheme
        parts.path = value
        return parts.url
    }

    private func websiteURL(_ value: String) -> URL? {
        let text = value.contains("://") ? value : "https://\(value)"
        guard let url = URL(string: text), let scheme = url.scheme?.lowercased(),
              ["https", "http"].contains(scheme), url.host() != nil else { return nil }
        return url
    }

    private func delete() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await property.deleteContact(id)
                dismiss()
            } catch { message = Phrasing.message(for: error) }
        }
    }
}

struct ContactForm: View {
    @State var draft: ContactDraft
    var title: LocalizedStringKey
    var save: (ContactDraft) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @FocusState private var nameFocused: Bool
    @State private var working = false
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                Section("Identity") {
                    TextField("Name", text: $draft.name)
                        .focused($nameFocused)
                        .accessibilityIdentifier("contactName")
                    TextField("Organization", text: $draft.organization)
                    TextField("Role", text: $draft.role)
                }
                Section("How to reach them") {
                    #if os(iOS)
                    TextField("Phone", text: $draft.phone).keyboardType(.phonePad)
                    TextField("Email", text: $draft.email).keyboardType(.emailAddress).textInputAutocapitalization(.never)
                    TextField("Website", text: $draft.website).keyboardType(.URL).textInputAutocapitalization(.never)
                    #else
                    TextField("Phone", text: $draft.phone)
                    TextField("Email", text: $draft.email)
                    TextField("Website", text: $draft.website)
                    #endif
                    TextField("Address", text: $draft.address, axis: .vertical)
                }
                TextField("Notes", text: $draft.notes, axis: .vertical)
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
            .alert("Could not save contact", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
            #if os(macOS)
            .onAppear { nameFocused = true }
            #endif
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
