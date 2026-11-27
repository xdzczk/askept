public struct RecordValidationError: Error, Equatable, Sendable, CustomStringConvertible {
    public enum Code: Equatable, Sendable {
        /// The same identifier occurs twice. Identifiers are global, so this includes
        /// two entities of different kinds.
        case duplicateIdentifier(EntityID)
        /// `field` of `from` names an entity that is not in the record.
        case missingReference(from: EntityID, field: String, id: EntityID)
        /// A parent chain or a replacement chain returns to an entity already on it.
        case cycle(EntityID)
        /// One component lists the same space or system twice.
        case duplicateMembership(component: EntityID, id: EntityID)
        /// One attachment links the same target twice.
        case duplicateLink(AttachmentLink)
        case invalidBlobHash(EntityID)
        case negativeByteSize(EntityID)
        case invalidCurrency(String)
    }

    public let code: Code

    public init(code: Code) {
        self.code = code
    }

    public var description: String {
        switch code {
        case .duplicateIdentifier(let id):
            "duplicate identifier \(id.rawValue)"
        case .missingReference(let from, let field, let id):
            "\(from.rawValue) \(field) is missing \(id.rawValue)"
        case .cycle(let id):
            "cycle through \(id.rawValue)"
        case .duplicateMembership(let component, let id):
            "\(component.rawValue) repeats \(id.rawValue)"
        case .duplicateLink(let link):
            "duplicate link \(link.id.rawValue)"
        case .invalidBlobHash(let id):
            "invalid blob hash on \(id.rawValue)"
        case .negativeByteSize(let id):
            "negative byte size on \(id.rawValue)"
        case .invalidCurrency(let code):
            "invalid currency \(code)"
        }
    }
}

extension RecordSnapshot {
    /// Referential integrity, identifier uniqueness, and hierarchy cycles.
    /// Throws the first problem in a fixed order: identifiers, then references, then cycles.
    public func validate() throws {
        var seen = Set<EntityID>()
        func claim(_ id: EntityID) throws {
            guard seen.insert(id).inserted else {
                throw RecordValidationError(code: .duplicateIdentifier(id))
            }
        }

        try claim(property.id)
        for space in spaces { try claim(space.id) }
        for system in systems { try claim(system.id) }
        for component in components {
            try claim(component.id)
            for spec in component.specs { try claim(spec.id) }
        }
        for contact in contacts { try claim(contact.id) }
        for rule in maintenanceRules { try claim(rule.id) }
        for event in events { try claim(event.id) }
        for warranty in warranties { try claim(warranty.id) }
        for attachment in attachments {
            try claim(attachment.id)
            for link in attachment.links { try claim(link.id) }
        }

        let spaceIDs = Set(spaces.map(\.id))
        let systemIDs = Set(systems.map(\.id))
        let componentIDs = Set(components.map(\.id))
        let contactIDs = Set(contacts.map(\.id))
        let ruleIDs = Set(maintenanceRules.map(\.id))
        let eventIDs = Set(events.map(\.id))

        func require(_ id: EntityID, in set: Set<EntityID>, from: EntityID, field: String) throws {
            guard set.contains(id) else {
                throw RecordValidationError(code: .missingReference(from: from, field: field, id: id))
            }
        }

        func requireSubject(_ subject: SubjectRef, from: EntityID, field: String) throws {
            switch subject {
            case .property:
                break
            case .component(let id):
                try require(id, in: componentIDs, from: from, field: field)
            case .system(let id):
                try require(id, in: systemIDs, from: from, field: field)
            case .space(let id):
                try require(id, in: spaceIDs, from: from, field: field)
            }
        }

        var spaceParent: [EntityID: EntityID] = [:]
        for space in spaces {
            if let parent = space.parentID {
                try require(parent, in: spaceIDs, from: space.id, field: "parentID")
                spaceParent[space.id] = parent
            }
        }
        var systemParent: [EntityID: EntityID] = [:]
        for system in systems {
            if let parent = system.parentID {
                try require(parent, in: systemIDs, from: system.id, field: "parentID")
                systemParent[system.id] = parent
            }
        }
        var componentParent: [EntityID: EntityID] = [:]
        var replacedBy: [EntityID: EntityID] = [:]
        for component in components {
            if let parent = component.parentID {
                try require(parent, in: componentIDs, from: component.id, field: "parentID")
                componentParent[component.id] = parent
            }
            if let replacement = component.replacedByID {
                try require(replacement, in: componentIDs, from: component.id, field: "replacedByID")
                replacedBy[component.id] = replacement
            }
            var seenSpaces = Set<EntityID>()
            for spaceID in component.spaceIDs {
                try require(spaceID, in: spaceIDs, from: component.id, field: "spaceIDs")
                guard seenSpaces.insert(spaceID).inserted else {
                    throw RecordValidationError(code: .duplicateMembership(component: component.id, id: spaceID))
                }
            }
            var seenSystems = Set<EntityID>()
            for systemID in component.systemIDs {
                try require(systemID, in: systemIDs, from: component.id, field: "systemIDs")
                guard seenSystems.insert(systemID).inserted else {
                    throw RecordValidationError(code: .duplicateMembership(component: component.id, id: systemID))
                }
            }
        }

        for rule in maintenanceRules {
            try requireSubject(rule.subject, from: rule.id, field: "subject")
            if let contactID = rule.contactID {
                try require(contactID, in: contactIDs, from: rule.id, field: "contactID")
            }
        }
        for event in events {
            try requireSubject(event.subject, from: event.id, field: "subject")
            if let ruleID = event.ruleID {
                try require(ruleID, in: ruleIDs, from: event.id, field: "ruleID")
            }
            if let contactID = event.contactID {
                try require(contactID, in: contactIDs, from: event.id, field: "contactID")
            }
        }
        for warranty in warranties {
            try require(warranty.componentID, in: componentIDs, from: warranty.id, field: "componentID")
            if let contactID = warranty.contactID {
                try require(contactID, in: contactIDs, from: warranty.id, field: "contactID")
            }
        }
        for attachment in attachments {
            guard attachment.byteSize >= 0 else {
                throw RecordValidationError(code: .negativeByteSize(attachment.id))
            }
            guard Self.isSHA256(attachment.sha256) else {
                throw RecordValidationError(code: .invalidBlobHash(attachment.id))
            }
            var seenTargets = Set<AttachmentLinkTarget>()
            for link in attachment.links {
                switch link.target {
                case .component(let id):
                    try require(id, in: componentIDs, from: link.id, field: "componentID")
                case .system(let id):
                    try require(id, in: systemIDs, from: link.id, field: "systemID")
                case .space(let id):
                    try require(id, in: spaceIDs, from: link.id, field: "spaceID")
                case .event(let id):
                    try require(id, in: eventIDs, from: link.id, field: "eventID")
                }
                guard seenTargets.insert(link.target).inserted else {
                    throw RecordValidationError(code: .duplicateLink(link))
                }
            }
        }

        if !CurrencyCode.isValid(property.currencyCode) {
            throw RecordValidationError(code: .invalidCurrency(property.currencyCode))
        }

        try checkCycles(orderedIDs: spaces.map(\.id), parent: spaceParent)
        try checkCycles(orderedIDs: systems.map(\.id), parent: systemParent)
        try checkCycles(orderedIDs: components.map(\.id), parent: componentParent)
        try checkCycles(orderedIDs: components.map(\.id), parent: replacedBy)
    }

    private static func isSHA256(_ text: String) -> Bool {
        let bytes = Array(text.utf8)
        guard bytes.count == 64 else { return false }
        return bytes.allSatisfy { byte in
            (byte >= 48 && byte <= 57) || (byte >= 97 && byte <= 102)
        }
    }
}

private func checkCycles(orderedIDs: [EntityID], parent: [EntityID: EntityID]) throws {
    var checked = Set<EntityID>()
    for start in orderedIDs where !checked.contains(start) {
        var seen = Set<EntityID>()
        var current: EntityID? = start
        while let node = current, !checked.contains(node) {
            guard seen.insert(node).inserted else {
                throw RecordValidationError(code: .cycle(start))
            }
            current = parent[node]
        }
        checked.formUnion(seen)
    }
}
