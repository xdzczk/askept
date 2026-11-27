import AsKeptCore

struct ContactDraft: Equatable, Sendable {
    var name = ""
    var organization = ""
    var role = ""
    var phone = ""
    var email = ""
    var website = ""
    var address = ""
    var notes = ""

    static func from(_ contact: Contact) -> ContactDraft {
        ContactDraft(
            name: contact.name,
            organization: contact.organization ?? "",
            role: contact.role ?? "",
            phone: contact.phone ?? "",
            email: contact.email ?? "",
            website: contact.website ?? "",
            address: contact.address ?? "",
            notes: contact.notes ?? ""
        )
    }
}
