import AsKeptCore

struct SpecDraft: Equatable, Identifiable, Sendable {
    var id: EntityID
    var label: String
    var value: String
}

struct ComponentDraft: Equatable, Sendable {
    var name = ""
    var kind = Vocabulary.ComponentKind.equipment.rawValue
    var manufacturer = ""
    var model = ""
    var serialNumber = ""
    var notes = ""
    var parentID: EntityID?
    var spaceIDs: [EntityID] = []
    var systemIDs: [EntityID] = []
    var specs: [SpecDraft] = []

    static func from(_ component: Component) -> ComponentDraft {
        ComponentDraft(
            name: component.name,
            kind: component.kind.rawValue,
            manufacturer: component.manufacturer ?? "",
            model: component.model ?? "",
            serialNumber: component.serialNumber ?? "",
            notes: component.notes ?? "",
            parentID: component.parentID,
            spaceIDs: component.spaceIDs,
            systemIDs: component.systemIDs,
            specs: component.specs.map { SpecDraft(id: $0.id, label: $0.label, value: $0.value) }
        )
    }
}

struct ContactDraft: Equatable, Sendable {
    var name = ""
    var organization = ""
    var role = ""
    var phone = ""
    var email = ""
    var notes = ""

    static func from(_ contact: Contact) -> ContactDraft {
        ContactDraft(
            name: contact.name,
            organization: contact.organization ?? "",
            role: contact.role ?? "",
            phone: contact.phone ?? "",
            email: contact.email ?? "",
            notes: contact.notes ?? ""
        )
    }
}

struct DeletionPreview: Equatable, Sendable {
    var childCount: Int
    var eventCount: Int
    var ruleCount: Int
    var warrantyCount: Int

    var isBlockedByChildren: Bool { childCount > 0 }
}
