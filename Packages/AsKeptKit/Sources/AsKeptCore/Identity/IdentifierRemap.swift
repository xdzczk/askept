import Foundation

public enum CloneError: Error, Equatable {
    case invalidIdentifiers
    case unmappedReference(EntityID)
}

/// Gives a record and every entity a new identifier, and rewrites every reference.
/// Blob hashes are not identifiers and stay as they are.
public enum IdentifierRemap {
    public static func count(in snapshot: RecordSnapshot) -> Int {
        identifiers(in: snapshot).count
    }

    public static func clone(_ snapshot: RecordSnapshot, generator: inout some IDGenerator) throws -> RecordSnapshot {
        let count = identifiers(in: snapshot).count
        var generated: [EntityID] = []
        generated.reserveCapacity(count)
        for _ in 0..<count { generated.append(generator.next()) }
        return try clone(snapshot, newIdentifiers: generated)
    }

    public static func clone(_ snapshot: RecordSnapshot, newIdentifiers: [EntityID]) throws -> RecordSnapshot {
        let existing = identifiers(in: snapshot).sorted()
        let oldIDs = Set(existing)
        let newIDs = Set(newIdentifiers)
        guard newIdentifiers.count == existing.count, oldIDs.count == existing.count,
              newIDs.count == existing.count, oldIDs.isDisjoint(with: newIDs)
        else { throw CloneError.invalidIdentifiers }
        let mapping = Dictionary(uniqueKeysWithValues: zip(existing, newIdentifiers.sorted()))
        func map(_ id: EntityID) throws -> EntityID {
            guard let mapped = mapping[id] else { throw CloneError.unmappedReference(id) }
            return mapped
        }
        func mapOptional(_ id: EntityID?) throws -> EntityID? {
            guard let id else { return nil }
            return try map(id)
        }
        func mapSubject(_ subject: SubjectRef) throws -> SubjectRef {
            switch subject {
            case .property: return .property
            case .space(let id): return .space(try map(id))
            case .system(let id): return .system(try map(id))
            case .component(let id): return .component(try map(id))
            }
        }
        let property = Property(
            id: try map(snapshot.property.id),
            name: snapshot.property.name,
            timeZone: snapshot.property.timeZone,
            currencyCode: snapshot.property.currencyCode,
            createdAt: snapshot.property.createdAt,
            updatedAt: snapshot.property.updatedAt,
            kind: snapshot.property.kind,
            address: snapshot.property.address,
            countryCode: snapshot.property.countryCode,
            builtYear: snapshot.property.builtYear,
            notes: snapshot.property.notes
        )
        let spaces = try snapshot.spaces.map { space in
            Space(
                id: try map(space.id),
                name: space.name,
                createdAt: space.createdAt,
                updatedAt: space.updatedAt,
                parentID: try mapOptional(space.parentID),
                kind: space.kind,
                sortOrder: space.sortOrder,
                notes: space.notes
            )
        }
        let systems = try snapshot.systems.map { system in
            System(
                id: try map(system.id),
                name: system.name,
                createdAt: system.createdAt,
                updatedAt: system.updatedAt,
                parentID: try mapOptional(system.parentID),
                kind: system.kind,
                sortOrder: system.sortOrder,
                notes: system.notes
            )
        }
        let components = try snapshot.components.map { component in
            Component(
                id: try map(component.id),
                name: component.name,
                createdAt: component.createdAt,
                updatedAt: component.updatedAt,
                kind: component.kind,
                status: component.status,
                parentID: try mapOptional(component.parentID),
                manufacturer: component.manufacturer,
                model: component.model,
                serialNumber: component.serialNumber,
                replacedByID: try mapOptional(component.replacedByID),
                notes: component.notes,
                spaceIDs: try component.spaceIDs.map(map),
                systemIDs: try component.systemIDs.map(map),
                specs: try component.specs.map { spec in
                    ComponentSpec(id: try map(spec.id), label: spec.label, value: spec.value, sortOrder: spec.sortOrder)
                }
            )
        }
        let contacts = try snapshot.contacts.map { contact in
            Contact(
                id: try map(contact.id),
                name: contact.name,
                createdAt: contact.createdAt,
                updatedAt: contact.updatedAt,
                organization: contact.organization,
                role: contact.role,
                phone: contact.phone,
                email: contact.email,
                website: contact.website,
                address: contact.address,
                notes: contact.notes
            )
        }
        let rules = try snapshot.maintenanceRules.map { rule in
            MaintenanceRule(
                id: try map(rule.id),
                subject: try mapSubject(rule.subject),
                title: rule.title,
                schedule: rule.schedule,
                createdAt: rule.createdAt,
                updatedAt: rule.updatedAt,
                eventKind: rule.eventKind,
                leadDays: rule.leadDays,
                instructions: rule.instructions,
                contactID: try mapOptional(rule.contactID),
                isActive: rule.isActive
            )
        }
        let events = try snapshot.events.map { event in
            Event(
                id: try map(event.id),
                kind: event.kind,
                title: event.title,
                occurredOn: event.occurredOn,
                subject: try mapSubject(event.subject),
                createdAt: event.createdAt,
                updatedAt: event.updatedAt,
                ruleID: try mapOptional(event.ruleID),
                contactID: try mapOptional(event.contactID),
                cost: event.cost,
                notes: event.notes,
                origin: event.origin
            )
        }
        let warranties = try snapshot.warranties.map { warranty in
            Warranty(
                id: try map(warranty.id),
                componentID: try map(warranty.componentID),
                createdAt: warranty.createdAt,
                updatedAt: warranty.updatedAt,
                provider: warranty.provider,
                startsOn: warranty.startsOn,
                endsOn: warranty.endsOn,
                terms: warranty.terms,
                contactID: try mapOptional(warranty.contactID)
            )
        }
        let attachments = try snapshot.attachments.map { attachment in
            Attachment(
                id: try map(attachment.id),
                sha256: attachment.sha256,
                byteSize: attachment.byteSize,
                mediaType: attachment.mediaType,
                filename: attachment.filename,
                createdAt: attachment.createdAt,
                updatedAt: attachment.updatedAt,
                kind: attachment.kind,
                origin: attachment.origin,
                title: attachment.title,
                documentDate: attachment.documentDate,
                notes: attachment.notes,
                links: try attachment.links.map { link in
                    let target: AttachmentLinkTarget
                    switch link.target {
                    case .component(let id): target = .component(try map(id))
                    case .system(let id): target = .system(try map(id))
                    case .space(let id): target = .space(try map(id))
                    case .event(let id): target = .event(try map(id))
                    }
                    return AttachmentLink(id: try map(link.id), target: target)
                }
            )
        }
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

    private static func identifiers(in snapshot: RecordSnapshot) -> [EntityID] {
        var ids = [snapshot.property.id]
        ids += snapshot.spaces.map(\.id)
        ids += snapshot.systems.map(\.id)
        for component in snapshot.components {
            ids.append(component.id)
            ids += component.specs.map(\.id)
        }
        ids += snapshot.contacts.map(\.id)
        ids += snapshot.maintenanceRules.map(\.id)
        ids += snapshot.events.map(\.id)
        ids += snapshot.warranties.map(\.id)
        for attachment in snapshot.attachments {
            ids.append(attachment.id)
            ids += attachment.links.map(\.id)
        }
        return ids
    }
}
