/// The one property a record describes. Its identifier is the record identifier.
public struct Property: Hashable, Sendable {
    public var id: EntityID
    public var name: String
    public var kind: String?
    public var address: String?
    public var countryCode: String?
    public var timeZone: String
    public var currencyCode: String
    public var builtYear: Int?
    public var notes: String?
    public var createdAt: Instant
    public var updatedAt: Instant

    public init(
        id: EntityID,
        name: String,
        timeZone: String,
        currencyCode: String,
        createdAt: Instant,
        updatedAt: Instant,
        kind: String? = nil,
        address: String? = nil,
        countryCode: String? = nil,
        builtYear: Int? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.name = name
        self.kind = kind
        self.address = address
        self.countryCode = countryCode
        self.timeZone = timeZone
        self.currencyCode = currencyCode
        self.builtYear = builtYear
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct Space: Hashable, Sendable {
    public var id: EntityID
    public var parentID: EntityID?
    public var name: String
    public var kind: String?
    public var sortOrder: Int
    public var notes: String?
    public var createdAt: Instant
    public var updatedAt: Instant

    public init(
        id: EntityID,
        name: String,
        createdAt: Instant,
        updatedAt: Instant,
        parentID: EntityID? = nil,
        kind: String? = nil,
        sortOrder: Int = 0,
        notes: String? = nil
    ) {
        self.id = id
        self.parentID = parentID
        self.name = name
        self.kind = kind
        self.sortOrder = sortOrder
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct System: Hashable, Sendable {
    public var id: EntityID
    public var parentID: EntityID?
    public var name: String
    public var kind: String?
    public var sortOrder: Int
    public var notes: String?
    public var createdAt: Instant
    public var updatedAt: Instant

    public init(
        id: EntityID,
        name: String,
        createdAt: Instant,
        updatedAt: Instant,
        parentID: EntityID? = nil,
        kind: String? = nil,
        sortOrder: Int = 0,
        notes: String? = nil
    ) {
        self.id = id
        self.parentID = parentID
        self.name = name
        self.kind = kind
        self.sortOrder = sortOrder
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct ComponentSpec: Hashable, Sendable {
    public var id: EntityID
    public var label: String
    public var value: String
    public var sortOrder: Int

    public init(id: EntityID, label: String, value: String, sortOrder: Int = 0) {
        self.id = id
        self.label = label
        self.value = value
        self.sortOrder = sortOrder
    }
}

public struct Component: Hashable, Sendable {
    public var id: EntityID
    public var parentID: EntityID?
    public var name: String
    public var kind: Vocabulary
    public var manufacturer: String?
    public var model: String?
    public var serialNumber: String?
    public var status: Vocabulary
    public var replacedByID: EntityID?
    public var notes: String?
    public var createdAt: Instant
    public var updatedAt: Instant
    public var spaceIDs: [EntityID]
    public var systemIDs: [EntityID]
    public var specs: [ComponentSpec]

    public init(
        id: EntityID,
        name: String,
        createdAt: Instant,
        updatedAt: Instant,
        kind: Vocabulary = .ComponentKind.equipment,
        status: Vocabulary = .ComponentStatus.active,
        parentID: EntityID? = nil,
        manufacturer: String? = nil,
        model: String? = nil,
        serialNumber: String? = nil,
        replacedByID: EntityID? = nil,
        notes: String? = nil,
        spaceIDs: [EntityID] = [],
        systemIDs: [EntityID] = [],
        specs: [ComponentSpec] = []
    ) {
        self.id = id
        self.parentID = parentID
        self.name = name
        self.kind = kind
        self.manufacturer = manufacturer
        self.model = model
        self.serialNumber = serialNumber
        self.status = status
        self.replacedByID = replacedByID
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.spaceIDs = spaceIDs
        self.systemIDs = systemIDs
        self.specs = specs
    }
}

public struct Contact: Hashable, Sendable {
    public var id: EntityID
    public var name: String
    public var organization: String?
    public var role: String?
    public var phone: String?
    public var email: String?
    public var website: String?
    public var address: String?
    public var notes: String?
    public var createdAt: Instant
    public var updatedAt: Instant

    public init(
        id: EntityID,
        name: String,
        createdAt: Instant,
        updatedAt: Instant,
        organization: String? = nil,
        role: String? = nil,
        phone: String? = nil,
        email: String? = nil,
        website: String? = nil,
        address: String? = nil,
        notes: String? = nil
    ) {
        self.id = id
        self.name = name
        self.organization = organization
        self.role = role
        self.phone = phone
        self.email = email
        self.website = website
        self.address = address
        self.notes = notes
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct MaintenanceRule: Hashable, Sendable {
    public var id: EntityID
    public var subject: SubjectRef
    public var title: String
    public var eventKind: Vocabulary
    /// The schedule document, kept as written. The maintenance engine interprets it.
    public var schedule: String
    public var leadDays: Int
    public var instructions: String?
    public var contactID: EntityID?
    public var isActive: Bool
    public var createdAt: Instant
    public var updatedAt: Instant

    public init(
        id: EntityID,
        subject: SubjectRef,
        title: String,
        schedule: String,
        createdAt: Instant,
        updatedAt: Instant,
        eventKind: Vocabulary = .EventKind.serviced,
        leadDays: Int = 14,
        instructions: String? = nil,
        contactID: EntityID? = nil,
        isActive: Bool = true
    ) {
        self.id = id
        self.subject = subject
        self.title = title
        self.eventKind = eventKind
        self.schedule = schedule
        self.leadDays = leadDays
        self.instructions = instructions
        self.contactID = contactID
        self.isActive = isActive
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct Event: Hashable, Sendable {
    public var id: EntityID
    public var kind: Vocabulary
    public var title: String
    public var occurredOn: PartialDate
    public var subject: SubjectRef
    public var ruleID: EntityID?
    public var contactID: EntityID?
    public var cost: Money?
    public var notes: String?
    public var origin: Vocabulary
    public var createdAt: Instant
    public var updatedAt: Instant

    public init(
        id: EntityID,
        kind: Vocabulary,
        title: String,
        occurredOn: PartialDate,
        subject: SubjectRef,
        createdAt: Instant,
        updatedAt: Instant,
        ruleID: EntityID? = nil,
        contactID: EntityID? = nil,
        cost: Money? = nil,
        notes: String? = nil,
        origin: Vocabulary = .Origin.manual
    ) {
        self.id = id
        self.kind = kind
        self.title = title
        self.occurredOn = occurredOn
        self.subject = subject
        self.ruleID = ruleID
        self.contactID = contactID
        self.cost = cost
        self.notes = notes
        self.origin = origin
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public struct Warranty: Hashable, Sendable {
    public var id: EntityID
    public var componentID: EntityID
    public var provider: String?
    public var startsOn: PartialDate?
    public var endsOn: PartialDate?
    public var terms: String?
    public var contactID: EntityID?
    public var createdAt: Instant
    public var updatedAt: Instant

    public init(
        id: EntityID,
        componentID: EntityID,
        createdAt: Instant,
        updatedAt: Instant,
        provider: String? = nil,
        startsOn: PartialDate? = nil,
        endsOn: PartialDate? = nil,
        terms: String? = nil,
        contactID: EntityID? = nil
    ) {
        self.id = id
        self.componentID = componentID
        self.provider = provider
        self.startsOn = startsOn
        self.endsOn = endsOn
        self.terms = terms
        self.contactID = contactID
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }
}

public enum AttachmentLinkTarget: Hashable, Sendable {
    case component(EntityID)
    case system(EntityID)
    case space(EntityID)
    case event(EntityID)
}

public struct AttachmentLink: Hashable, Sendable {
    public var id: EntityID
    public var target: AttachmentLinkTarget

    public init(id: EntityID, target: AttachmentLinkTarget) {
        self.id = id
        self.target = target
    }
}

public struct Attachment: Hashable, Sendable {
    public var id: EntityID
    public var sha256: String
    public var byteSize: Int64
    public var mediaType: String
    public var filename: String
    public var title: String?
    public var kind: Vocabulary
    public var documentDate: PartialDate?
    public var notes: String?
    public var origin: Vocabulary
    public var createdAt: Instant
    public var updatedAt: Instant
    public var links: [AttachmentLink]

    public init(
        id: EntityID,
        sha256: String,
        byteSize: Int64,
        mediaType: String,
        filename: String,
        createdAt: Instant,
        updatedAt: Instant,
        kind: Vocabulary = .AttachmentKind.other,
        origin: Vocabulary = .Origin.manual,
        title: String? = nil,
        documentDate: PartialDate? = nil,
        notes: String? = nil,
        links: [AttachmentLink] = []
    ) {
        self.id = id
        self.sha256 = sha256
        self.byteSize = byteSize
        self.mediaType = mediaType
        self.filename = filename
        self.title = title
        self.kind = kind
        self.documentDate = documentDate
        self.notes = notes
        self.origin = origin
        self.createdAt = createdAt
        self.updatedAt = updatedAt
        self.links = links
    }
}
