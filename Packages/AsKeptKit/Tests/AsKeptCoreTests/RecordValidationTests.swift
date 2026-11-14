import AsKeptCore
import Testing

@Test func aCompleteRecordValidates() throws {
    let sample = Sample()
    try sample.snapshot.validate()

    var propertySubject = sample.snapshot
    propertySubject.events[0].subject = .property
    try propertySubject.validate()

    var unlinked = sample.snapshot
    unlinked.attachments[0].links = []
    try unlinked.validate()

    var unknownKind = sample.snapshot
    unknownKind.events[0].kind = try #require(Vocabulary("future-kind"))
    try unknownKind.validate()
}

@Test func validationRejectsEachBrokenReference() throws {
    let sample = Sample()

    try expect(sample, .duplicateIdentifier(sample.spaceA)) { snapshot in
        snapshot.contacts[0].id = sample.spaceA
    }
    try expect(sample, .duplicateIdentifier(sample.componentA)) { snapshot in
        snapshot.components[0].specs[0].id = sample.componentA
    }
    try expect(sample, .missingReference(from: sample.spaceB, field: "parentID", id: sample.missing)) { snapshot in
        snapshot.spaces[1].parentID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.systemA, field: "parentID", id: sample.missing)) { snapshot in
        snapshot.systems[0].parentID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.componentA, field: "parentID", id: sample.missing)) { snapshot in
        snapshot.components[0].parentID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.componentA, field: "replacedByID", id: sample.missing)) { snapshot in
        snapshot.components[0].replacedByID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.componentA, field: "spaceIDs", id: sample.missing)) { snapshot in
        snapshot.components[0].spaceIDs = [sample.missing]
    }
    try expect(sample, .missingReference(from: sample.componentA, field: "systemIDs", id: sample.missing)) { snapshot in
        snapshot.components[0].systemIDs = [sample.missing]
    }
    try expect(sample, .duplicateMembership(component: sample.componentA, id: sample.spaceA)) { snapshot in
        snapshot.components[0].spaceIDs = [sample.spaceA, sample.spaceA]
    }
    try expect(sample, .duplicateMembership(component: sample.componentA, id: sample.systemA)) { snapshot in
        snapshot.components[0].systemIDs = [sample.systemA, sample.systemA]
    }
    try expect(sample, .missingReference(from: sample.rule, field: "subject", id: sample.missing)) { snapshot in
        snapshot.maintenanceRules[0].subject = .component(sample.missing)
    }
    try expect(sample, .missingReference(from: sample.rule, field: "subject", id: sample.missing)) { snapshot in
        snapshot.maintenanceRules[0].subject = .system(sample.missing)
    }
    try expect(sample, .missingReference(from: sample.rule, field: "subject", id: sample.missing)) { snapshot in
        snapshot.maintenanceRules[0].subject = .space(sample.missing)
    }
    try expect(sample, .missingReference(from: sample.rule, field: "contactID", id: sample.missing)) { snapshot in
        snapshot.maintenanceRules[0].contactID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.event, field: "subject", id: sample.missing)) { snapshot in
        snapshot.events[0].subject = .component(sample.missing)
    }
    try expect(sample, .missingReference(from: sample.event, field: "ruleID", id: sample.missing)) { snapshot in
        snapshot.events[0].ruleID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.event, field: "contactID", id: sample.missing)) { snapshot in
        snapshot.events[0].contactID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.warranty, field: "componentID", id: sample.missing)) { snapshot in
        snapshot.warranties[0].componentID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.warranty, field: "contactID", id: sample.missing)) { snapshot in
        snapshot.warranties[0].contactID = sample.missing
    }
    try expect(sample, .missingReference(from: sample.link, field: "componentID", id: sample.missing)) { snapshot in
        snapshot.attachments[0].links[0].target = .component(sample.missing)
    }
    try expect(sample, .missingReference(from: sample.link, field: "systemID", id: sample.missing)) { snapshot in
        snapshot.attachments[0].links[0].target = .system(sample.missing)
    }
    try expect(sample, .missingReference(from: sample.link, field: "spaceID", id: sample.missing)) { snapshot in
        snapshot.attachments[0].links[0].target = .space(sample.missing)
    }
    try expect(sample, .missingReference(from: sample.link, field: "eventID", id: sample.missing)) { snapshot in
        snapshot.attachments[0].links[0].target = .event(sample.missing)
    }

    let repeated = AttachmentLink(id: sample.missing, target: .component(sample.componentA))
    try expect(sample, .duplicateLink(repeated)) { snapshot in
        snapshot.attachments[0].links.append(repeated)
    }
    try expect(sample, .invalidBlobHash(sample.attachment)) { snapshot in
        snapshot.attachments[0].sha256 = "AB"
    }
    try expect(sample, .negativeByteSize(sample.attachment)) { snapshot in
        snapshot.attachments[0].byteSize = -1
    }
    try expect(sample, .invalidCurrency("eur")) { snapshot in
        snapshot.property.currencyCode = "eur"
    }
}

@Test func validationRejectsHierarchyCycles() throws {
    let sample = Sample()

    try expect(sample, .cycle(sample.spaceA)) { snapshot in
        snapshot.spaces[0].parentID = sample.spaceB
        snapshot.spaces[1].parentID = sample.spaceA
    }
    try expect(sample, .cycle(sample.systemA)) { snapshot in
        snapshot.systems[0].parentID = sample.systemA
    }
    try expect(sample, .cycle(sample.componentA)) { snapshot in
        snapshot.components[0].parentID = sample.componentB
        snapshot.components[1].parentID = sample.componentA
    }
    try expect(sample, .cycle(sample.componentA)) { snapshot in
        snapshot.components[1].replacedByID = sample.componentA
    }
}

private func expect(
    _ sample: Sample,
    _ code: RecordValidationError.Code,
    mutate: (inout RecordSnapshot) -> Void
) throws {
    var snapshot = sample.snapshot
    mutate(&snapshot)
    #expect(throws: RecordValidationError(code: code)) {
        try snapshot.validate()
    }
}

private struct Sample {
    var snapshot: RecordSnapshot
    var spaceA, spaceB, systemA, componentA, componentB, contact, rule, event, warranty, attachment, link, missing: EntityID

    init() {
        let instant = Instant(isoText: "2026-11-14T13:51:09.123Z")!
        let day = PartialDate(isoText: "2026-11-14")!
        var ids = SequentialIDGenerator()
        func next() -> EntityID { ids.next() }

        let propertyID = next()
        spaceA = next()
        spaceB = next()
        systemA = next()
        componentA = next()
        let spec = next()
        contact = next()
        rule = next()
        event = next()
        warranty = next()
        attachment = next()
        link = next()
        componentB = next()
        missing = next()

        let hash = String(repeating: "ab", count: 32)
        snapshot = RecordSnapshot(
            property: Property(
                id: propertyID,
                name: "Townhouse",
                timeZone: "Europe/Riga",
                currencyCode: "EUR",
                createdAt: instant,
                updatedAt: instant
            ),
            spaces: [
                Space(id: spaceA, name: "Kitchen", createdAt: instant, updatedAt: instant),
                Space(id: spaceB, name: "Terrace", createdAt: instant, updatedAt: instant, parentID: spaceA),
            ],
            systems: [
                System(id: systemA, name: "Water", createdAt: instant, updatedAt: instant),
            ],
            components: [
                Component(
                    id: componentA,
                    name: "Filter",
                    createdAt: instant,
                    updatedAt: instant,
                    replacedByID: componentB,
                    spaceIDs: [spaceA],
                    systemIDs: [systemA],
                    specs: [ComponentSpec(id: spec, label: "Class", value: "F7")]
                ),
                Component(id: componentB, name: "New filter", createdAt: instant, updatedAt: instant),
            ],
            contacts: [
                Contact(id: contact, name: "Ada", createdAt: instant, updatedAt: instant),
            ],
            maintenanceRules: [
                MaintenanceRule(
                    id: rule,
                    subject: .component(componentA),
                    title: "Replace filters",
                    schedule: "{\"type\":\"interval\"}",
                    createdAt: instant,
                    updatedAt: instant,
                    contactID: contact
                ),
            ],
            events: [
                Event(
                    id: event,
                    kind: .EventKind.replaced,
                    title: "Filter replaced",
                    occurredOn: day,
                    subject: .component(componentA),
                    createdAt: instant,
                    updatedAt: instant,
                    ruleID: rule,
                    contactID: contact,
                    cost: Money(minorUnits: 34000, currencyCode: "EUR")
                ),
            ],
            warranties: [
                Warranty(id: warranty, componentID: componentA, createdAt: instant, updatedAt: instant, contactID: contact),
            ],
            attachments: [
                Attachment(
                    id: attachment,
                    sha256: hash,
                    byteSize: 12,
                    mediaType: "application/pdf",
                    filename: "invoice.pdf",
                    createdAt: instant,
                    updatedAt: instant,
                    links: [AttachmentLink(id: link, target: .component(componentA))]
                ),
            ]
        )
    }
}
