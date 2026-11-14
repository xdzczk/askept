/// One property record, in memory. The database and the `.askept` document are
/// both conversions of this value.
public struct RecordSnapshot: Hashable, Sendable {
    public var property: Property
    public var spaces: [Space]
    public var systems: [System]
    public var components: [Component]
    public var contacts: [Contact]
    public var maintenanceRules: [MaintenanceRule]
    public var events: [Event]
    public var warranties: [Warranty]
    public var attachments: [Attachment]

    public init(
        property: Property,
        spaces: [Space] = [],
        systems: [System] = [],
        components: [Component] = [],
        contacts: [Contact] = [],
        maintenanceRules: [MaintenanceRule] = [],
        events: [Event] = [],
        warranties: [Warranty] = [],
        attachments: [Attachment] = []
    ) {
        self.property = property
        self.spaces = spaces
        self.systems = systems
        self.components = components
        self.contacts = contacts
        self.maintenanceRules = maintenanceRules
        self.events = events
        self.warranties = warranties
        self.attachments = attachments
    }
}
