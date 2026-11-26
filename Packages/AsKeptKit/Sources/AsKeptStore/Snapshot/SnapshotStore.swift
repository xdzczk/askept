import AsKeptCore
import Foundation
import GRDB

enum SnapshotReader {
    static func readProperty(_ database: Database) throws -> Property {
        guard let propertyRow = try Row.fetchOne(database, sql: "SELECT * FROM property") else {
            throw StoreError.corruptRecord("property")
        }
        return try property(propertyRow)
    }

    static func read(_ database: Database) throws -> RecordSnapshot {
        let property = try readProperty(database)
        var spaces = try Row.fetchAll(database, sql: "SELECT * FROM space").map(space)
        var systems = try Row.fetchAll(database, sql: "SELECT * FROM system").map(system)
        var components = try components(database)
        var contacts = try Row.fetchAll(database, sql: "SELECT * FROM contact").map(contact)
        var rules = try Row.fetchAll(database, sql: "SELECT * FROM maintenance_rule").map(rule)
        var events = try Row.fetchAll(database, sql: "SELECT * FROM event").map(event)
        var warranties = try Row.fetchAll(database, sql: "SELECT * FROM warranty").map(warranty)
        var attachments = try attachments(database)

        spaces.sort { $0.id < $1.id }
        systems.sort { $0.id < $1.id }
        components.sort { $0.id < $1.id }
        contacts.sort { $0.id < $1.id }
        rules.sort { $0.id < $1.id }
        events.sort { $0.id < $1.id }
        warranties.sort { $0.id < $1.id }
        attachments.sort { $0.id < $1.id }
        return RecordSnapshot(
            property: property,
            spaces: spaces,
            systems: systems,
            components: components,
            contacts: contacts,
            maintenanceRules: rules,
            events: events,
            warranties: warranties,
            attachments: attachments
        )
    }

    private static func components(_ database: Database) throws -> [Component] {
        let rows = try Row.fetchAll(database, sql: "SELECT * FROM component")
        let specs = try Row.fetchAll(database, sql: "SELECT * FROM component_spec")
        let spaces = try Row.fetchAll(database, sql: "SELECT * FROM component_space")
        let systems = try Row.fetchAll(database, sql: "SELECT * FROM component_system")
        return try rows.map { row in
            let id = try entity(row, "id")
            var component = try component(row)
            component.specs = try specs.filter { try entity($0, "component_id") == id }.map(spec)
            component.specs.sort { lhs, rhs in
                if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
                return lhs.id < rhs.id
            }
            component.spaceIDs = try spaces.compactMap { row in
                guard try entity(row, "component_id") == id else { return nil }
                return try entity(row, "space_id")
            }
            component.systemIDs = try systems.compactMap { row in
                guard try entity(row, "component_id") == id else { return nil }
                return try entity(row, "system_id")
            }
            component.spaceIDs.sort { $0 < $1 }
            component.systemIDs.sort { $0 < $1 }
            return component
        }
    }

    private static func attachments(_ database: Database) throws -> [Attachment] {
        let rows = try Row.fetchAll(database, sql: "SELECT * FROM attachment")
        let links = try Row.fetchAll(database, sql: "SELECT * FROM attachment_link")
        return try rows.map { row in
            let id = try entity(row, "id")
            var attachment = try attachment(row)
            attachment.links = try links.filter { try entity($0, "attachment_id") == id }.map(link)
            attachment.links.sort { $0.id < $1.id }
            return attachment
        }
    }
}

enum SnapshotWriter {
    static func replace(_ database: Database, with snapshot: RecordSnapshot, checkpoint: WriteCheckpoint?) throws {
        try clear(database)
        try checkpoint?.checkpoint("cleared")
        try insert(database, snapshot)
        try checkpoint?.checkpoint("inserted")
    }

    private static func clear(_ database: Database) throws {
        try database.execute(sql: "DELETE FROM attachment_link")
        try database.execute(sql: "DELETE FROM attachment")
        try database.execute(sql: "DELETE FROM event")
        try database.execute(sql: "DELETE FROM warranty")
        try database.execute(sql: "DELETE FROM maintenance_rule")
        try database.execute(sql: "DELETE FROM component_spec")
        try database.execute(sql: "DELETE FROM component_space")
        try database.execute(sql: "DELETE FROM component_system")
        try database.execute(sql: "UPDATE component SET parent_id = NULL, replaced_by_id = NULL")
        try database.execute(sql: "DELETE FROM component")
        try database.execute(sql: "DELETE FROM contact")
        try database.execute(sql: "UPDATE space SET parent_id = NULL")
        try database.execute(sql: "DELETE FROM space")
        try database.execute(sql: "UPDATE system SET parent_id = NULL")
        try database.execute(sql: "DELETE FROM system")
        try database.execute(sql: "DELETE FROM property")
    }

    private static func insert(_ database: Database, _ snapshot: RecordSnapshot) throws {
        let property = snapshot.property
        try database.execute(
            sql: """
            INSERT INTO property (
              id, name, kind, address, country_code, time_zone, currency_code, built_year, notes, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            """,
            arguments: [
                property.id.rawValue, property.name, property.kind, property.address, property.countryCode,
                property.timeZone, property.currencyCode, property.builtYear, property.notes,
                property.createdAt.isoText, property.updatedAt.isoText,
            ]
        )
        for space in snapshot.spaces {
            try database.execute(
                sql: """
                INSERT INTO space (id, parent_id, name, kind, sort_order, notes, created_at, updated_at)
                VALUES (?, NULL, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    space.id.rawValue, space.name, space.kind, space.sortOrder, space.notes,
                    space.createdAt.isoText, space.updatedAt.isoText,
                ]
            )
        }
        for space in snapshot.spaces {
            if let parent = space.parentID {
                try database.execute(
                    sql: "UPDATE space SET parent_id = ? WHERE id = ?",
                    arguments: [parent.rawValue, space.id.rawValue]
                )
            }
        }
        for system in snapshot.systems {
            try database.execute(
                sql: """
                INSERT INTO system (id, parent_id, name, kind, sort_order, notes, created_at, updated_at)
                VALUES (?, NULL, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    system.id.rawValue, system.name, system.kind, system.sortOrder, system.notes,
                    system.createdAt.isoText, system.updatedAt.isoText,
                ]
            )
        }
        for system in snapshot.systems {
            if let parent = system.parentID {
                try database.execute(
                    sql: "UPDATE system SET parent_id = ? WHERE id = ?",
                    arguments: [parent.rawValue, system.id.rawValue]
                )
            }
        }
        for contact in snapshot.contacts {
            try database.execute(
                sql: """
                INSERT INTO contact (
                  id, name, organization, role, phone, email, website, address, notes, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    contact.id.rawValue, contact.name, contact.organization, contact.role, contact.phone,
                    contact.email, contact.website, contact.address, contact.notes,
                    contact.createdAt.isoText, contact.updatedAt.isoText,
                ]
            )
        }
        for component in snapshot.components {
            try database.execute(
                sql: """
                INSERT INTO component (
                  id, parent_id, name, kind, manufacturer, model, serial_number, status, replaced_by_id,
                  notes, created_at, updated_at
                ) VALUES (?, NULL, ?, ?, ?, ?, ?, ?, NULL, ?, ?, ?)
                """,
                arguments: [
                    component.id.rawValue, component.name, component.kind.rawValue, component.manufacturer,
                    component.model, component.serialNumber, component.status.rawValue, component.notes,
                    component.createdAt.isoText, component.updatedAt.isoText,
                ]
            )
        }
        for component in snapshot.components {
            try database.execute(
                sql: "UPDATE component SET parent_id = ?, replaced_by_id = ? WHERE id = ?",
                arguments: [component.parentID?.rawValue, component.replacedByID?.rawValue, component.id.rawValue]
            )
            for space in component.spaceIDs {
                try database.execute(
                    sql: "INSERT INTO component_space (component_id, space_id) VALUES (?, ?)",
                    arguments: [component.id.rawValue, space.rawValue]
                )
            }
            for system in component.systemIDs {
                try database.execute(
                    sql: "INSERT INTO component_system (component_id, system_id) VALUES (?, ?)",
                    arguments: [component.id.rawValue, system.rawValue]
                )
            }
            for spec in component.specs {
                try database.execute(
                    sql: """
                    INSERT INTO component_spec (id, component_id, label, value, sort_order)
                    VALUES (?, ?, ?, ?, ?)
                    """,
                    arguments: [spec.id.rawValue, component.id.rawValue, spec.label, spec.value, spec.sortOrder]
                )
            }
        }
        for rule in snapshot.maintenanceRules {
            let subject = columns(rule.subject)
            try database.execute(
                sql: """
                INSERT INTO maintenance_rule (
                  id, component_id, system_id, space_id, title, event_kind, schedule, lead_days,
                  instructions, contact_id, is_active, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    rule.id.rawValue, subject.component, subject.system, subject.space, rule.title,
                    rule.eventKind.rawValue, rule.schedule, rule.leadDays, rule.instructions,
                    rule.contactID?.rawValue, rule.isActive ? 1 : 0, rule.createdAt.isoText, rule.updatedAt.isoText,
                ]
            )
        }
        for event in snapshot.events {
            let subject = columns(event.subject)
            try database.execute(
                sql: """
                INSERT INTO event (
                  id, kind, title, occurred_on, component_id, system_id, space_id, rule_id, contact_id,
                  cost_minor, cost_currency, notes, origin, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    event.id.rawValue, event.kind.rawValue, event.title, event.occurredOn.isoText,
                    subject.component, subject.system, subject.space, event.ruleID?.rawValue,
                    event.contactID?.rawValue, event.cost?.minorUnits, event.cost?.currencyCode,
                    event.notes, event.origin.rawValue, event.createdAt.isoText, event.updatedAt.isoText,
                ]
            )
        }
        for warranty in snapshot.warranties {
            try database.execute(
                sql: """
                INSERT INTO warranty (
                  id, component_id, provider, starts_on, ends_on, terms, contact_id, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    warranty.id.rawValue, warranty.componentID.rawValue, warranty.provider,
                    warranty.startsOn?.isoText, warranty.endsOn?.isoText, warranty.terms,
                    warranty.contactID?.rawValue, warranty.createdAt.isoText, warranty.updatedAt.isoText,
                ]
            )
        }
        for attachment in snapshot.attachments {
            try database.execute(
                sql: """
                INSERT INTO attachment (
                  id, sha256, byte_size, media_type, filename, title, kind, document_date, notes,
                  origin, created_at, updated_at
                ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
                """,
                arguments: [
                    attachment.id.rawValue, attachment.sha256, attachment.byteSize, attachment.mediaType,
                    attachment.filename, attachment.title, attachment.kind.rawValue, attachment.documentDate?.isoText,
                    attachment.notes, attachment.origin.rawValue, attachment.createdAt.isoText, attachment.updatedAt.isoText,
                ]
            )
            for link in attachment.links {
                let target = linkColumns(link.target)
                try database.execute(
                    sql: """
                    INSERT INTO attachment_link (
                      id, attachment_id, component_id, system_id, space_id, event_id
                    ) VALUES (?, ?, ?, ?, ?, ?)
                    """,
                    arguments: [
                        link.id.rawValue, attachment.id.rawValue, target.component, target.system,
                        target.space, target.event,
                    ]
                )
            }
        }
        try SearchIndex.rebuild(database, from: snapshot)
    }
}

private func columns(_ subject: SubjectRef) -> (component: String?, system: String?, space: String?) {
    switch subject {
    case .property:
        return (nil, nil, nil)
    case .component(let id):
        return (id.rawValue, nil, nil)
    case .system(let id):
        return (nil, id.rawValue, nil)
    case .space(let id):
        return (nil, nil, id.rawValue)
    }
}

private func linkColumns(_ target: AttachmentLinkTarget) -> (component: String?, system: String?, space: String?, event: String?) {
    switch target {
    case .component(let id):
        return (id.rawValue, nil, nil, nil)
    case .system(let id):
        return (nil, id.rawValue, nil, nil)
    case .space(let id):
        return (nil, nil, id.rawValue, nil)
    case .event(let id):
        return (nil, nil, nil, id.rawValue)
    }
}

private func entity(_ row: Row, _ column: String) throws -> EntityID {
    let text: String = try required(row, column)
    guard let id = EntityID(text) else { throw StoreError.corruptRecord(column) }
    return id
}

private func required(_ row: Row, _ column: String) throws -> String {
    guard let text = row[column] as String? else { throw StoreError.corruptRecord(column) }
    return text
}

private func optionalText(_ row: Row, _ column: String) -> String? {
    row[column] as String?
}

private func instant(_ row: Row, _ column: String) throws -> Instant {
    let text = try required(row, column)
    guard let value = Instant(isoText: text) else { throw StoreError.corruptRecord(column) }
    return value
}

private func vocabulary(_ row: Row, _ column: String) throws -> Vocabulary {
    let text = try required(row, column)
    guard let value = Vocabulary(text) else { throw StoreError.corruptRecord(column) }
    return value
}

private func partial(_ text: String?, column: String) throws -> PartialDate? {
    guard let text else { return nil }
    guard let value = PartialDate(isoText: text) else { throw StoreError.corruptRecord(column) }
    return value
}

private func property(_ row: Row) throws -> Property {
    try Property(
        id: entity(row, "id"),
        name: required(row, "name"),
        timeZone: required(row, "time_zone"),
        currencyCode: required(row, "currency_code"),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        kind: optionalText(row, "kind"),
        address: optionalText(row, "address"),
        countryCode: optionalText(row, "country_code"),
        builtYear: row["built_year"] as Int?,
        notes: optionalText(row, "notes")
    )
}

private func space(_ row: Row) throws -> Space {
    try Space(
        id: entity(row, "id"),
        name: required(row, "name"),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        parentID: optionalEntity(row, "parent_id"),
        kind: optionalText(row, "kind"),
        sortOrder: row["sort_order"] as Int? ?? 0,
        notes: optionalText(row, "notes")
    )
}

private func system(_ row: Row) throws -> System {
    try Space(
        id: entity(row, "id"),
        name: required(row, "name"),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        parentID: optionalEntity(row, "parent_id"),
        kind: optionalText(row, "kind"),
        sortOrder: row["sort_order"] as Int? ?? 0,
        notes: optionalText(row, "notes")
    ).asSystem
}

private extension Space {
    var asSystem: System {
        System(
            id: id, name: name, createdAt: createdAt, updatedAt: updatedAt,
            parentID: parentID, kind: kind, sortOrder: sortOrder, notes: notes
        )
    }
}

private func optionalEntity(_ row: Row, _ column: String) throws -> EntityID? {
    guard let text = row[column] as String? else { return nil }
    guard let id = EntityID(text) else { throw StoreError.corruptRecord(column) }
    return id
}

private func component(_ row: Row) throws -> Component {
    try Component(
        id: entity(row, "id"),
        name: required(row, "name"),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        kind: vocabulary(row, "kind"),
        status: vocabulary(row, "status"),
        parentID: optionalEntity(row, "parent_id"),
        manufacturer: optionalText(row, "manufacturer"),
        model: optionalText(row, "model"),
        serialNumber: optionalText(row, "serial_number"),
        replacedByID: optionalEntity(row, "replaced_by_id"),
        notes: optionalText(row, "notes")
    )
}

private func spec(_ row: Row) throws -> ComponentSpec {
    try ComponentSpec(
        id: entity(row, "id"),
        label: required(row, "label"),
        value: required(row, "value"),
        sortOrder: row["sort_order"] as Int? ?? 0
    )
}

private func contact(_ row: Row) throws -> Contact {
    try Contact(
        id: entity(row, "id"),
        name: required(row, "name"),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        organization: optionalText(row, "organization"),
        role: optionalText(row, "role"),
        phone: optionalText(row, "phone"),
        email: optionalText(row, "email"),
        website: optionalText(row, "website"),
        address: optionalText(row, "address"),
        notes: optionalText(row, "notes")
    )
}

private func rule(_ row: Row) throws -> MaintenanceRule {
    try MaintenanceRule(
        id: entity(row, "id"),
        subject: subject(row),
        title: required(row, "title"),
        schedule: required(row, "schedule"),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        eventKind: vocabulary(row, "event_kind"),
        leadDays: row["lead_days"] as Int? ?? 14,
        instructions: optionalText(row, "instructions"),
        contactID: optionalEntity(row, "contact_id"),
        isActive: (row["is_active"] as Int? ?? 1) != 0
    )
}

private func event(_ row: Row) throws -> Event {
    let occurred = try required(row, "occurred_on")
    guard let date = PartialDate(isoText: occurred) else { throw StoreError.corruptRecord("occurred_on") }
    let minor = row["cost_minor"] as Int64?
    let currency = row["cost_currency"] as String?
    let cost: Money?
    if let minor, let currency {
        guard let money = Money(minorUnits: minor, currencyCode: currency) else {
            throw StoreError.corruptRecord("cost")
        }
        cost = money
    } else {
        cost = nil
    }
    return try Event(
        id: entity(row, "id"),
        kind: vocabulary(row, "kind"),
        title: required(row, "title"),
        occurredOn: date,
        subject: subject(row),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        ruleID: optionalEntity(row, "rule_id"),
        contactID: optionalEntity(row, "contact_id"),
        cost: cost,
        notes: optionalText(row, "notes"),
        origin: vocabulary(row, "origin")
    )
}

private func warranty(_ row: Row) throws -> Warranty {
    try Warranty(
        id: entity(row, "id"),
        componentID: entity(row, "component_id"),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        provider: optionalText(row, "provider"),
        startsOn: partial(optionalText(row, "starts_on"), column: "starts_on"),
        endsOn: partial(optionalText(row, "ends_on"), column: "ends_on"),
        terms: optionalText(row, "terms"),
        contactID: optionalEntity(row, "contact_id")
    )
}

private func attachment(_ row: Row) throws -> Attachment {
    try Attachment(
        id: entity(row, "id"),
        sha256: required(row, "sha256"),
        byteSize: row["byte_size"] as Int64? ?? -1,
        mediaType: required(row, "media_type"),
        filename: required(row, "filename"),
        createdAt: instant(row, "created_at"),
        updatedAt: instant(row, "updated_at"),
        kind: vocabulary(row, "kind"),
        origin: vocabulary(row, "origin"),
        title: optionalText(row, "title"),
        documentDate: partial(optionalText(row, "document_date"), column: "document_date"),
        notes: optionalText(row, "notes")
    )
}

private func link(_ row: Row) throws -> AttachmentLink {
    let target: AttachmentLinkTarget
    if let id = try optionalEntity(row, "component_id") {
        target = .component(id)
    } else if let id = try optionalEntity(row, "system_id") {
        target = .system(id)
    } else if let id = try optionalEntity(row, "space_id") {
        target = .space(id)
    } else if let id = try optionalEntity(row, "event_id") {
        target = .event(id)
    } else {
        throw StoreError.corruptRecord("attachment_link")
    }
    return try AttachmentLink(id: entity(row, "id"), target: target)
}

private func subject(_ row: Row) throws -> SubjectRef {
    let component = try optionalEntity(row, "component_id")
    let system = try optionalEntity(row, "system_id")
    let space = try optionalEntity(row, "space_id")
    switch (component, system, space) {
    case (nil, nil, nil):
        return .property
    case (let id?, nil, nil):
        return .component(id)
    case (nil, let id?, nil):
        return .system(id)
    case (nil, nil, let id?):
        return .space(id)
    default:
        throw StoreError.corruptRecord("subject")
    }
}
