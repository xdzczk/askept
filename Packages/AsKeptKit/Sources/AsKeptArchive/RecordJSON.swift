import AsKeptCore
import CoreFoundation
import Foundation

enum RecordJSON {
    struct Decoded {
        let snapshot: RecordSnapshot
        let hasEquivalentNames: Bool

        func isFullyUnderstood(_ data: Data) throws -> Bool {
            guard !hasEquivalentNames else { return false }
            return JSONText.equal(data, try RecordJSON.encode(snapshot))
        }
    }

    static let topLevel: Set<String> = [
        "attachments", "components", "contacts", "events", "maintenance_rules", "property", "spaces", "systems", "warranties",
    ]

    static func encode(_ snapshot: RecordSnapshot) throws -> Data {
        let object: [String: Any] = [
            "property": property(snapshot.property),
            "spaces": snapshot.spaces.sorted { $0.id < $1.id }.map(space),
            "systems": snapshot.systems.sorted { $0.id < $1.id }.map(system),
            "components": snapshot.components.sorted { $0.id < $1.id }.map(component),
            "contacts": snapshot.contacts.sorted { $0.id < $1.id }.map(contact),
            "maintenance_rules": try snapshot.maintenanceRules.sorted { $0.id < $1.id }.map(rule),
            "events": snapshot.events.sorted { $0.id < $1.id }.map(event),
            "warranties": snapshot.warranties.sorted { $0.id < $1.id }.map(warranty),
            "attachments": snapshot.attachments.sorted { $0.id < $1.id }.map(attachment),
        ]
        return JSONText.data(from: object)
    }

    static func decode(_ data: Data) throws -> Decoded {
        let parsed = try JSONText.parseDocument(data)
        guard let object = dictionary(parsed.value) else {
            throw ArchiveError.truncated
        }
        let property = try property(dictionary(object["property"]) ?? [:])
        let snapshot = RecordSnapshot(
            property: property,
            spaces: try array(object["spaces"], space),
            systems: try array(object["systems"], system),
            components: try array(object["components"], component),
            contacts: try array(object["contacts"], contact),
            maintenanceRules: try array(object["maintenance_rules"], rule),
            events: try array(object["events"], event),
            warranties: try array(object["warranties"], warranty),
            attachments: try array(object["attachments"], attachment)
        )
        return Decoded(snapshot: snapshot, hasEquivalentNames: parsed.hasEquivalentNames)
    }

    private static func array<T>(_ value: Any?, _ decode: ([String: Any]) throws -> T) throws -> [T] {
        guard let value else { return [] }
        let rows: [Any]
        if let typed = value as? [Any] {
            rows = typed
        } else if let typed = value as? NSArray {
            rows = Array(typed)
        } else {
            throw ArchiveError.truncated
        }
        return try rows.map { row in
            guard let object = dictionary(row) else {
                throw ArchiveError.truncated
            }
            return try decode(object)
        }
    }

    private static func dictionary(_ value: Any?) -> [String: Any]? {
        if let object = value as? [String: Any] { return object }
        guard let object = value as? NSDictionary else { return nil }
        var converted: [String: Any] = [:]
        for (key, item) in object {
            guard let key = key as? String else { continue }
            converted[key] = item
        }
        return converted
    }

    private static func property(_ property: Property) -> [String: Any] {
        var object: [String: Any] = [
            "created_at": property.createdAt.isoText,
            "currency_code": property.currencyCode,
            "id": property.id.rawValue,
            "name": property.name,
            "time_zone": property.timeZone,
            "updated_at": property.updatedAt.isoText,
        ]
        put(&object, "address", property.address)
        put(&object, "built_year", property.builtYear)
        put(&object, "country_code", property.countryCode)
        put(&object, "kind", property.kind)
        put(&object, "notes", property.notes)
        return object
    }

    private static func property(_ object: [String: Any]) throws -> Property {
        Property(
            id: try id(object, "id"),
            name: try text(object, "name"),
            timeZone: try text(object, "time_zone"),
            currencyCode: try text(object, "currency_code"),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            kind: try optional(object, "kind"),
            address: try optional(object, "address"),
            countryCode: try optional(object, "country_code"),
            builtYear: try integer(object, "built_year"),
            notes: try optional(object, "notes")
        )
    }

    private static func space(_ space: Space) -> [String: Any] {
        var object: [String: Any] = [
            "created_at": space.createdAt.isoText,
            "id": space.id.rawValue,
            "name": space.name,
            "sort_order": space.sortOrder,
            "updated_at": space.updatedAt.isoText,
        ]
        put(&object, "kind", space.kind)
        put(&object, "notes", space.notes)
        put(&object, "parent_id", space.parentID?.rawValue)
        return object
    }

    private static func space(_ object: [String: Any]) throws -> Space {
        Space(
            id: try id(object, "id"),
            name: try text(object, "name"),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            parentID: try optionalID(object, "parent_id"),
            kind: try optional(object, "kind"),
            sortOrder: try integer(object, "sort_order") ?? 0,
            notes: try optional(object, "notes")
        )
    }

    private static func system(_ system: System) -> [String: Any] {
        var object: [String: Any] = [
            "created_at": system.createdAt.isoText,
            "id": system.id.rawValue,
            "name": system.name,
            "sort_order": system.sortOrder,
            "updated_at": system.updatedAt.isoText,
        ]
        put(&object, "kind", system.kind)
        put(&object, "notes", system.notes)
        put(&object, "parent_id", system.parentID?.rawValue)
        return object
    }

    private static func system(_ object: [String: Any]) throws -> System {
        System(
            id: try id(object, "id"),
            name: try text(object, "name"),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            parentID: try optionalID(object, "parent_id"),
            kind: try optional(object, "kind"),
            sortOrder: try integer(object, "sort_order") ?? 0,
            notes: try optional(object, "notes")
        )
    }

    private static func component(_ component: Component) -> [String: Any] {
        var object: [String: Any] = [
            "created_at": component.createdAt.isoText,
            "id": component.id.rawValue,
            "kind": component.kind.rawValue,
            "name": component.name,
            "space_ids": component.spaceIDs.sorted().map(\.rawValue),
            "specs": component.specs.sorted { lhs, rhs in
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.id < rhs.id
            }.map(spec),
            "status": component.status.rawValue,
            "system_ids": component.systemIDs.sorted().map(\.rawValue),
            "updated_at": component.updatedAt.isoText,
        ]
        put(&object, "manufacturer", component.manufacturer)
        put(&object, "model", component.model)
        put(&object, "notes", component.notes)
        put(&object, "parent_id", component.parentID?.rawValue)
        put(&object, "replaced_by_id", component.replacedByID?.rawValue)
        put(&object, "serial_number", component.serialNumber)
        return object
    }

    private static func component(_ object: [String: Any]) throws -> Component {
        let specs = try array(object["specs"], spec)
        return Component(
            id: try id(object, "id"),
            name: try text(object, "name"),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            kind: try vocabulary(object, "kind"),
            status: try vocabulary(object, "status"),
            parentID: try optionalID(object, "parent_id"),
            manufacturer: try optional(object, "manufacturer"),
            model: try optional(object, "model"),
            serialNumber: try optional(object, "serial_number"),
            replacedByID: try optionalID(object, "replaced_by_id"),
            notes: try optional(object, "notes"),
            spaceIDs: try identifiers(object["space_ids"]),
            systemIDs: try identifiers(object["system_ids"]),
            specs: specs
        )
    }

    private static func spec(_ spec: ComponentSpec) -> [String: Any] {
        ["id": spec.id.rawValue, "label": spec.label, "sort_order": spec.sortOrder, "value": spec.value]
    }

    private static func spec(_ object: [String: Any]) throws -> ComponentSpec {
        ComponentSpec(
            id: try id(object, "id"),
            label: try text(object, "label"),
            value: try text(object, "value"),
            sortOrder: try integer(object, "sort_order") ?? 0
        )
    }

    private static func contact(_ contact: Contact) -> [String: Any] {
        var object: [String: Any] = [
            "created_at": contact.createdAt.isoText,
            "id": contact.id.rawValue,
            "name": contact.name,
            "updated_at": contact.updatedAt.isoText,
        ]
        put(&object, "address", contact.address)
        put(&object, "email", contact.email)
        put(&object, "notes", contact.notes)
        put(&object, "organization", contact.organization)
        put(&object, "phone", contact.phone)
        put(&object, "role", contact.role)
        put(&object, "website", contact.website)
        return object
    }

    private static func contact(_ object: [String: Any]) throws -> Contact {
        Contact(
            id: try id(object, "id"),
            name: try text(object, "name"),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            organization: try optional(object, "organization"),
            role: try optional(object, "role"),
            phone: try optional(object, "phone"),
            email: try optional(object, "email"),
            website: try optional(object, "website"),
            address: try optional(object, "address"),
            notes: try optional(object, "notes")
        )
    }

    private static func rule(_ rule: MaintenanceRule) throws -> [String: Any] {
        var object: [String: Any] = [
            "created_at": rule.createdAt.isoText,
            "event_kind": rule.eventKind.rawValue,
            "id": rule.id.rawValue,
            "is_active": rule.isActive,
            "lead_days": rule.leadDays,
            "schedule": try schedule(rule.schedule),
            "subject": subject(rule.subject),
            "title": rule.title,
            "updated_at": rule.updatedAt.isoText,
        ]
        put(&object, "contact_id", rule.contactID?.rawValue)
        put(&object, "instructions", rule.instructions)
        return object
    }

    private static func rule(_ object: [String: Any]) throws -> MaintenanceRule {
        MaintenanceRule(
            id: try id(object, "id"),
            subject: try subject(object["subject"]),
            title: try text(object, "title"),
            schedule: try scheduleText(object["schedule"]),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            eventKind: try vocabulary(object, "event_kind"),
            leadDays: try integer(object, "lead_days") ?? 0,
            instructions: try optional(object, "instructions"),
            contactID: try optionalID(object, "contact_id"),
            isActive: try active(object["is_active"])
        )
    }

    private static func event(_ event: Event) -> [String: Any] {
        var object: [String: Any] = [
            "created_at": event.createdAt.isoText,
            "id": event.id.rawValue,
            "kind": event.kind.rawValue,
            "occurred_on": event.occurredOn.isoText,
            "origin": event.origin.rawValue,
            "subject": subject(event.subject),
            "title": event.title,
            "updated_at": event.updatedAt.isoText,
        ]
        if let cost = event.cost {
            object["cost"] = ["currency_code": cost.currencyCode, "minor_units": cost.minorUnits]
        }
        put(&object, "contact_id", event.contactID?.rawValue)
        put(&object, "notes", event.notes)
        put(&object, "rule_id", event.ruleID?.rawValue)
        return object
    }

    private static func event(_ object: [String: Any]) throws -> Event {
        var cost: Money?
        if let value = object["cost"] {
            guard let money = dictionary(value), let minor = exactInteger(money["minor_units"]),
                  let code = money["currency_code"] as? String,
                  let decoded = Money(minorUnits: minor, currencyCode: code)
            else { throw ArchiveError.invalidRecord }
            cost = decoded
        }
        return Event(
            id: try id(object, "id"),
            kind: try vocabulary(object, "kind"),
            title: try text(object, "title"),
            occurredOn: try partial(object, "occurred_on"),
            subject: try subject(object["subject"]),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            ruleID: try optionalID(object, "rule_id"),
            contactID: try optionalID(object, "contact_id"),
            cost: cost,
            notes: try optional(object, "notes"),
            origin: try origin(object)
        )
    }

    private static func warranty(_ warranty: Warranty) -> [String: Any] {
        var object: [String: Any] = [
            "component_id": warranty.componentID.rawValue,
            "created_at": warranty.createdAt.isoText,
            "id": warranty.id.rawValue,
            "updated_at": warranty.updatedAt.isoText,
        ]
        put(&object, "contact_id", warranty.contactID?.rawValue)
        put(&object, "ends_on", warranty.endsOn?.isoText)
        put(&object, "provider", warranty.provider)
        put(&object, "starts_on", warranty.startsOn?.isoText)
        put(&object, "terms", warranty.terms)
        return object
    }

    private static func warranty(_ object: [String: Any]) throws -> Warranty {
        Warranty(
            id: try id(object, "id"),
            componentID: try id(object, "component_id"),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            provider: try optional(object, "provider"),
            startsOn: try optionalPartial(object, "starts_on"),
            endsOn: try optionalPartial(object, "ends_on"),
            terms: try optional(object, "terms"),
            contactID: try optionalID(object, "contact_id")
        )
    }

    private static func attachment(_ attachment: Attachment) -> [String: Any] {
        var object: [String: Any] = [
            "byte_size": attachment.byteSize,
            "created_at": attachment.createdAt.isoText,
            "filename": attachment.filename,
            "id": attachment.id.rawValue,
            "kind": attachment.kind.rawValue,
            "links": attachment.links.sorted { $0.id < $1.id }.map(link),
            "media_type": attachment.mediaType,
            "origin": attachment.origin.rawValue,
            "sha256": attachment.sha256,
            "updated_at": attachment.updatedAt.isoText,
        ]
        put(&object, "document_date", attachment.documentDate?.isoText)
        put(&object, "notes", attachment.notes)
        put(&object, "title", attachment.title)
        return object
    }

    private static func attachment(_ object: [String: Any]) throws -> Attachment {
        guard let byteSize = exactInteger(object["byte_size"]), byteSize >= 0 else { throw ArchiveError.invalidRecord }
        return Attachment(
            id: try id(object, "id"),
            sha256: try text(object, "sha256"),
            byteSize: byteSize,
            mediaType: try text(object, "media_type"),
            filename: try text(object, "filename"),
            createdAt: try instant(object, "created_at"),
            updatedAt: try instant(object, "updated_at"),
            kind: try vocabulary(object, "kind"),
            origin: try origin(object),
            title: try optional(object, "title"),
            documentDate: try optionalPartial(object, "document_date"),
            notes: try optional(object, "notes"),
            links: try array(object["links"], link)
        )
    }

    private static func link(_ link: AttachmentLink) -> [String: Any] {
        ["id": link.id.rawValue, "target": linkTarget(link.target)]
    }

    private static func link(_ object: [String: Any]) throws -> AttachmentLink {
        guard let targetObject = dictionary(object["target"]) else { throw ArchiveError.truncated }
        return AttachmentLink(id: try id(object, "id"), target: try target(targetObject))
    }

    private static func linkTarget(_ target: AttachmentLinkTarget) -> [String: Any] {
        switch target {
        case .component(let id):
            return ["id": id.rawValue, "type": "component"]
        case .system(let id):
            return ["id": id.rawValue, "type": "system"]
        case .space(let id):
            return ["id": id.rawValue, "type": "space"]
        case .event(let id):
            return ["id": id.rawValue, "type": "event"]
        }
    }

    private static func subject(_ subject: SubjectRef) -> [String: Any] {
        switch subject {
        case .property:
            return ["type": "property"]
        case .space(let id):
            return ["id": id.rawValue, "type": "space"]
        case .system(let id):
            return ["id": id.rawValue, "type": "system"]
        case .component(let id):
            return ["id": id.rawValue, "type": "component"]
        }
    }

    private static func subject(_ value: Any?) throws -> SubjectRef {
        guard let object = dictionary(value), let type = object["type"] as? String else {
            throw ArchiveError.truncated
        }
        switch type {
        case "property":
            return .property
        case "space":
            return .space(try id(object, "id"))
        case "system":
            return .system(try id(object, "id"))
        case "component":
            return .component(try id(object, "id"))
        default:
            throw ArchiveError.truncated
        }
    }

    private static func target(_ object: [String: Any]) throws -> AttachmentLinkTarget {
        guard let type = object["type"] as? String else { throw ArchiveError.truncated }
        switch type {
        case "component": return .component(try id(object, "id"))
        case "system": return .system(try id(object, "id"))
        case "space": return .space(try id(object, "id"))
        case "event": return .event(try id(object, "id"))
        default: throw ArchiveError.truncated
        }
    }

    private static func schedule(_ text: String) throws -> [String: Any] {
        let parsed = try JSONText.parseDocument(Data(text.utf8))
        guard !parsed.hasEquivalentNames, let schedule = dictionary(parsed.value),
              let type = schedule["type"] as? String, !type.isEmpty else {
            throw ArchiveError.invalidRecord
        }
        return schedule
    }

    private static func scheduleText(_ value: Any?) throws -> String {
        guard let value = dictionary(value), let type = value["type"] as? String, !type.isEmpty else {
            throw ArchiveError.invalidRecord
        }
        let data = try JSONSerialization.data(withJSONObject: value, options: [.sortedKeys])
        let parsed = Schedule(jsonText: String(decoding: data, as: UTF8.self))
        return parsed.jsonText
    }

    private static func put(_ object: inout [String: Any], _ key: String, _ value: String?) {
        if let value { object[key] = value }
    }

    private static func put(_ object: inout [String: Any], _ key: String, _ value: Int?) {
        if let value { object[key] = value }
    }

    private static func text(_ object: [String: Any], _ key: String) throws -> String {
        guard let value = object[key] as? String else {
            throw ArchiveError.truncated
        }
        return value
    }

    private static func optional(_ object: [String: Any], _ key: String) throws -> String? {
        guard object[key] != nil else { return nil }
        return try text(object, key)
    }

    private static func id(_ object: [String: Any], _ key: String) throws -> EntityID {
        guard let value = EntityID(try text(object, key)) else { throw ArchiveError.truncated }
        return value
    }

    private static func optionalID(_ object: [String: Any], _ key: String) throws -> EntityID? {
        guard object[key] != nil else { return nil }
        return try id(object, key)
    }

    private static func instant(_ object: [String: Any], _ key: String) throws -> Instant {
        guard let value = Instant(isoText: try text(object, key)) else {
            throw ArchiveError.truncated
        }
        return value
    }

    private static func partial(_ object: [String: Any], _ key: String) throws -> PartialDate {
        guard let value = PartialDate(isoText: try text(object, key)) else {
            throw ArchiveError.truncated
        }
        return value
    }

    private static func optionalPartial(_ object: [String: Any], _ key: String) throws -> PartialDate? {
        guard object[key] != nil else { return nil }
        return try partial(object, key)
    }

    private static func vocabulary(_ object: [String: Any], _ key: String) throws -> Vocabulary {
        guard let value = Vocabulary(try text(object, key)) else {
            throw ArchiveError.truncated
        }
        return value
    }

    private static func integer(_ object: [String: Any], _ key: String) throws -> Int? {
        guard let value = object[key] else { return nil }
        guard let integer = exactInteger(value), let result = Int(exactly: integer) else {
            throw ArchiveError.invalidRecord
        }
        return result
    }

    private static func exactInteger(_ value: Any?) -> Int64? {
        guard let number = value as? NSNumber, CFGetTypeID(number) != CFBooleanGetTypeID(),
              !["f", "d"].contains(String(cString: number.objCType)) else { return nil }
        return Int64(number.stringValue)
    }

    private static func active(_ value: Any?) throws -> Bool {
        guard let value else { return true }
        guard let number = value as? NSNumber, CFGetTypeID(number) == CFBooleanGetTypeID() else {
            throw ArchiveError.invalidRecord
        }
        return number.boolValue
    }

    private static func origin(_ object: [String: Any]) throws -> Vocabulary {
        guard object["origin"] != nil else { return .Origin.manual }
        return try vocabulary(object, "origin")
    }

    private static func identifiers(_ value: Any?) throws -> [EntityID] {
        guard let value else { return [] }
        guard let values = value as? [String] else { throw ArchiveError.invalidRecord }
        return try values.map {
            guard let id = EntityID($0) else { throw ArchiveError.invalidRecord }
            return id
        }
    }
}
