import AsKeptCore
import Foundation
import GRDB

/// Writes the rows that differ between two validated snapshots.
///
/// Import and first installation still replace the database. An ordinary edit validates the
/// whole record, then inserts, updates, and deletes only the affected rows and search entries.
enum SnapshotDiff {
    static func apply(_ database: Database, from previous: RecordSnapshot, to next: RecordSnapshot) throws {
        _ = try Int.fetchOne(database, sql: "PRAGMA defer_foreign_keys = ON")
        if previous.property != next.property {
            try updateProperty(database, next.property)
            try SearchIndex.replace(database, "property", next.property.id, [
                next.property.name, next.property.address, next.property.notes,
            ])
        }

        let spaces = try partition(previous.spaces, next.spaces, id: \.id)
        for space in spaces.changed {
            try upsertSpace(database, space)
            try SearchIndex.replace(database, "space", space.id, [space.name, space.notes])
        }
        let systems = try partition(previous.systems, next.systems, id: \.id)
        for system in systems.changed {
            try upsertSystem(database, system)
            try SearchIndex.replace(database, "system", system.id, [system.name, system.notes])
        }
        let contacts = try partition(previous.contacts, next.contacts, id: \.id)
        for contact in contacts.changed {
            try upsertContact(database, contact)
            try SearchIndex.replace(database, "contact", contact.id, contactParts(contact))
        }
        let components = try partition(previous.components, next.components, id: \.id)
        for component in components.changed {
            try upsertComponent(database, component)
            try SearchIndex.replace(database, "component", component.id, componentParts(component))
        }
        try syncMemberships(database, table: "component_space", column: "space_id",
                            previous: previous.components, next: next.components, ids: \.spaceIDs)
        try syncMemberships(database, table: "component_system", column: "system_id",
                            previous: previous.components, next: next.components, ids: \.systemIDs)
        let specs = try partition(specs(in: previous), specs(in: next), id: \.spec.id)
        for row in specs.changed { try upsertSpec(database, row) }

        let rules = try partition(previous.maintenanceRules, next.maintenanceRules, id: \.id)
        for rule in rules.changed { try upsertRule(database, rule) }
        let events = try partition(previous.events, next.events, id: \.id)
        for event in events.changed {
            try SnapshotWriter.saveEvent(database, event)
            try SearchIndex.replace(database, "event", event.id, [event.title, event.notes])
        }
        let warranties = try partition(previous.warranties, next.warranties, id: \.id)
        for warranty in warranties.changed { try upsertWarranty(database, warranty) }
        let attachments = try partition(previous.attachments, next.attachments, id: \.id)
        for attachment in attachments.changed {
            try upsertAttachment(database, attachment)
            try SearchIndex.replace(database, "attachment", attachment.id, [
                attachment.title, attachment.filename, attachment.notes,
            ])
        }
        let links = try partition(links(in: previous), links(in: next), id: \.link.id)
        for link in links.changed { try upsertLink(database, link) }

        try deleteIDs(database, "attachment_link", links.removed)
        try removeSearch(database, "attachment", attachments.removed)
        try deleteIDs(database, "attachment", attachments.removed)
        try removeSearch(database, "event", events.removed)
        try deleteIDs(database, "event", events.removed)
        try deleteIDs(database, "warranty", warranties.removed)
        try deleteIDs(database, "maintenance_rule", rules.removed)
        try deleteIDs(database, "component_spec", specs.removed)
        try removeSearch(database, "component", components.removed)
        try clearAndDelete(database, "component", components.removed, extra: ["parent_id", "replaced_by_id"])
        try removeSearch(database, "contact", contacts.removed)
        try deleteIDs(database, "contact", contacts.removed)
        try removeSearch(database, "system", systems.removed)
        try clearAndDelete(database, "system", systems.removed, extra: ["parent_id"])
        try removeSearch(database, "space", spaces.removed)
        try clearAndDelete(database, "space", spaces.removed, extra: ["parent_id"])
    }

    private struct Change<T> {
        var changed: [T]
        var removed: [EntityID]
    }

    private struct OwnedSpec: Equatable {
        var owner: EntityID
        var spec: ComponentSpec
    }

    private struct OwnedLink: Equatable {
        var attachment: EntityID
        var link: AttachmentLink
    }

    private struct Pair: Hashable {
        var owner: String
        var member: String
    }

    private static func partition<T: Equatable>(
        _ previous: [T], _ next: [T], id: (T) -> EntityID
    ) throws -> Change<T> {
        let before = try indexed(previous, id: id)
        var seen = Set<EntityID>()
        var changed: [T] = []
        for item in next {
            let key = id(item)
            guard seen.insert(key).inserted else { throw StoreError.corruptRecord("duplicate identifier") }
            if before[key] != item { changed.append(item) }
        }
        return Change(changed: changed, removed: before.keys.filter { !seen.contains($0) })
    }

    private static func indexed<T>(_ items: [T], id: (T) -> EntityID) throws -> [EntityID: T] {
        var result: [EntityID: T] = [:]
        result.reserveCapacity(items.count)
        for item in items {
            guard result.updateValue(item, forKey: id(item)) == nil else {
                throw StoreError.corruptRecord("duplicate identifier")
            }
        }
        return result
    }

    private static func specs(in snapshot: RecordSnapshot) -> [OwnedSpec] {
        snapshot.components.flatMap { component in
            component.specs.map { OwnedSpec(owner: component.id, spec: $0) }
        }
    }

    private static func links(in snapshot: RecordSnapshot) -> [OwnedLink] {
        snapshot.attachments.flatMap { attachment in
            attachment.links.map { OwnedLink(attachment: attachment.id, link: $0) }
        }
    }

    private static func syncMemberships(
        _ database: Database, table: String, column: String,
        previous: [Component], next: [Component], ids: KeyPath<Component, [EntityID]>
    ) throws {
        func pairs(_ components: [Component]) -> Set<Pair> {
            var set = Set<Pair>()
            for component in components {
                for member in component[keyPath: ids] {
                    set.insert(Pair(owner: component.id.rawValue, member: member.rawValue))
                }
            }
            return set
        }
        let before = pairs(previous)
        let after = pairs(next)
        for pair in after.subtracting(before) {
            try database.execute(
                sql: "INSERT INTO \(table) (component_id, \(column)) VALUES (?, ?)",
                arguments: [pair.owner, pair.member]
            )
        }
        for pair in before.subtracting(after) {
            try database.execute(
                sql: "DELETE FROM \(table) WHERE component_id = ? AND \(column) = ?",
                arguments: [pair.owner, pair.member]
            )
        }
    }

    private static func deleteIDs(_ database: Database, _ table: String, _ ids: [EntityID]) throws {
        for id in ids {
            try database.execute(sql: "DELETE FROM \(table) WHERE id = ?", arguments: [id.rawValue])
        }
    }

    /// Clears self-references first so a deleted parent and its deleted child can leave together.
    private static func clearAndDelete(
        _ database: Database, _ table: String, _ ids: [EntityID], extra: [String]
    ) throws {
        let assignments = extra.map { "\($0) = NULL" }.joined(separator: ", ")
        for id in ids {
            try database.execute(
                sql: "UPDATE \(table) SET \(assignments) WHERE id = ?",
                arguments: [id.rawValue]
            )
        }
        try deleteIDs(database, table, ids)
    }

    private static func removeSearch(_ database: Database, _ kind: String, _ ids: [EntityID]) throws {
        for id in ids { try SearchIndex.remove(database, kind, id) }
    }

    private static func contactParts(_ contact: Contact) -> [String?] {
        [
            contact.name, contact.organization, contact.role, contact.phone, contact.email,
            contact.website, contact.address, contact.notes,
        ]
    }

    private static func componentParts(_ component: Component) -> [String?] {
        [
            component.name, component.manufacturer, component.model, component.serialNumber, component.notes,
        ] + component.specs.flatMap { [$0.label, $0.value] }
    }

    private static func updateProperty(_ database: Database, _ property: Property) throws {
        try database.execute(
            sql: """
            UPDATE property SET
              name = ?, kind = ?, address = ?, country_code = ?, time_zone = ?, currency_code = ?,
              built_year = ?, notes = ?, created_at = ?, updated_at = ?
            WHERE id = ?
            """,
            arguments: [
                property.name, property.kind, property.address, property.countryCode, property.timeZone,
                property.currencyCode, property.builtYear, property.notes,
                property.createdAt.isoText, property.updatedAt.isoText, property.id.rawValue,
            ]
        )
        guard database.changesCount == 1 else { throw StoreError.corruptRecord("property") }
    }

    private static func upsertSpace(_ database: Database, _ space: Space) throws {
        try database.execute(
            sql: """
            INSERT INTO space (id, parent_id, name, kind, sort_order, notes, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              parent_id = excluded.parent_id, name = excluded.name, kind = excluded.kind,
              sort_order = excluded.sort_order, notes = excluded.notes,
              created_at = excluded.created_at, updated_at = excluded.updated_at
            """,
            arguments: [
                space.id.rawValue, space.parentID?.rawValue, space.name, space.kind, space.sortOrder, space.notes,
                space.createdAt.isoText, space.updatedAt.isoText,
            ]
        )
    }

    private static func upsertSystem(_ database: Database, _ system: System) throws {
        try database.execute(
            sql: """
            INSERT INTO system (id, parent_id, name, kind, sort_order, notes, created_at, updated_at)
            VALUES (?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              parent_id = excluded.parent_id, name = excluded.name, kind = excluded.kind,
              sort_order = excluded.sort_order, notes = excluded.notes,
              created_at = excluded.created_at, updated_at = excluded.updated_at
            """,
            arguments: [
                system.id.rawValue, system.parentID?.rawValue, system.name, system.kind, system.sortOrder,
                system.notes, system.createdAt.isoText, system.updatedAt.isoText,
            ]
        )
    }

    private static func upsertContact(_ database: Database, _ contact: Contact) throws {
        try database.execute(
            sql: """
            INSERT INTO contact (
              id, name, organization, role, phone, email, website, address, notes, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              name = excluded.name, organization = excluded.organization, role = excluded.role,
              phone = excluded.phone, email = excluded.email, website = excluded.website,
              address = excluded.address, notes = excluded.notes,
              created_at = excluded.created_at, updated_at = excluded.updated_at
            """,
            arguments: [
                contact.id.rawValue, contact.name, contact.organization, contact.role, contact.phone,
                contact.email, contact.website, contact.address, contact.notes,
                contact.createdAt.isoText, contact.updatedAt.isoText,
            ]
        )
    }

    private static func upsertComponent(_ database: Database, _ component: Component) throws {
        try database.execute(
            sql: """
            INSERT INTO component (
              id, parent_id, name, kind, manufacturer, model, serial_number, status, replaced_by_id,
              notes, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              parent_id = excluded.parent_id, name = excluded.name, kind = excluded.kind,
              manufacturer = excluded.manufacturer, model = excluded.model, serial_number = excluded.serial_number,
              status = excluded.status, replaced_by_id = excluded.replaced_by_id, notes = excluded.notes,
              created_at = excluded.created_at, updated_at = excluded.updated_at
            """,
            arguments: [
                component.id.rawValue, component.parentID?.rawValue, component.name, component.kind.rawValue,
                component.manufacturer, component.model, component.serialNumber, component.status.rawValue,
                component.replacedByID?.rawValue, component.notes, component.createdAt.isoText, component.updatedAt.isoText,
            ]
        )
    }

    private static func upsertSpec(_ database: Database, _ row: OwnedSpec) throws {
        try database.execute(
            sql: """
            INSERT INTO component_spec (id, component_id, label, value, sort_order)
            VALUES (?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              component_id = excluded.component_id, label = excluded.label,
              value = excluded.value, sort_order = excluded.sort_order
            """,
            arguments: [row.spec.id.rawValue, row.owner.rawValue, row.spec.label, row.spec.value, row.spec.sortOrder]
        )
    }

    private static func upsertRule(_ database: Database, _ rule: MaintenanceRule) throws {
        let subject = columns(rule.subject)
        try database.execute(
            sql: """
            INSERT INTO maintenance_rule (
              id, component_id, system_id, space_id, title, event_kind, schedule, lead_days,
              instructions, contact_id, is_active, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              component_id = excluded.component_id, system_id = excluded.system_id, space_id = excluded.space_id,
              title = excluded.title, event_kind = excluded.event_kind, schedule = excluded.schedule,
              lead_days = excluded.lead_days, instructions = excluded.instructions, contact_id = excluded.contact_id,
              is_active = excluded.is_active, created_at = excluded.created_at, updated_at = excluded.updated_at
            """,
            arguments: [
                rule.id.rawValue, subject.component, subject.system, subject.space, rule.title,
                rule.eventKind.rawValue, rule.schedule, rule.leadDays, rule.instructions,
                rule.contactID?.rawValue, rule.isActive ? 1 : 0, rule.createdAt.isoText, rule.updatedAt.isoText,
            ]
        )
    }

    private static func upsertWarranty(_ database: Database, _ warranty: Warranty) throws {
        try database.execute(
            sql: """
            INSERT INTO warranty (
              id, component_id, provider, starts_on, ends_on, terms, contact_id, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              component_id = excluded.component_id, provider = excluded.provider,
              starts_on = excluded.starts_on, ends_on = excluded.ends_on, terms = excluded.terms,
              contact_id = excluded.contact_id, created_at = excluded.created_at, updated_at = excluded.updated_at
            """,
            arguments: [
                warranty.id.rawValue, warranty.componentID.rawValue, warranty.provider,
                warranty.startsOn?.isoText, warranty.endsOn?.isoText, warranty.terms,
                warranty.contactID?.rawValue, warranty.createdAt.isoText, warranty.updatedAt.isoText,
            ]
        )
    }

    private static func upsertAttachment(_ database: Database, _ attachment: Attachment) throws {
        try database.execute(
            sql: """
            INSERT INTO attachment (
              id, sha256, byte_size, media_type, filename, title, kind, document_date, notes,
              origin, created_at, updated_at
            ) VALUES (?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              sha256 = excluded.sha256, byte_size = excluded.byte_size, media_type = excluded.media_type,
              filename = excluded.filename, title = excluded.title, kind = excluded.kind,
              document_date = excluded.document_date, notes = excluded.notes, origin = excluded.origin,
              created_at = excluded.created_at, updated_at = excluded.updated_at
            """,
            arguments: [
                attachment.id.rawValue, attachment.sha256, attachment.byteSize, attachment.mediaType,
                attachment.filename, attachment.title, attachment.kind.rawValue, attachment.documentDate?.isoText,
                attachment.notes, attachment.origin.rawValue, attachment.createdAt.isoText, attachment.updatedAt.isoText,
            ]
        )
    }

    private static func upsertLink(_ database: Database, _ row: OwnedLink) throws {
        let target = linkColumns(row.link.target)
        try database.execute(
            sql: """
            INSERT INTO attachment_link (
              id, attachment_id, component_id, system_id, space_id, event_id
            ) VALUES (?, ?, ?, ?, ?, ?)
            ON CONFLICT(id) DO UPDATE SET
              attachment_id = excluded.attachment_id, component_id = excluded.component_id,
              system_id = excluded.system_id, space_id = excluded.space_id, event_id = excluded.event_id
            """,
            arguments: [
                row.link.id.rawValue, row.attachment.rawValue, target.component, target.system, target.space, target.event,
            ]
        )
    }
}
