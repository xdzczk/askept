import AsKeptCore
import Foundation

/// The fictional Riga townhouse used by tests, previews, and the sample record.
///
/// Every date is fixed. "Today" for this record is 1 November 2026.
public enum DemoProperty {
    public static let referenceToday = CivilDate(year: 2026, month: 11, day: 1)!

    public static func make() -> RecordSnapshot {
        var builder = Builder()
        return builder.make()
    }

    public static let blobs: [String: Data] = {
        let payloads = [
            "%PDF-1.1\n1 0 obj<</Type/Catalog>>endobj\ntrailer<</Root 1 0 R>>\n%%EOF\nAsKept demo invoice\n",
            "AsKept demo HRV manual\n",
            "AsKept demo air conditioner manual\n",
            "AsKept demo terrace photo\n",
            "AsKept demo kitchen photo\n",
            "AsKept demo oven warranty\n",
            "AsKept demo window specification\n",
            "AsKept demo softener invoice\n",
            "AsKept demo switchboard photo\n",
            "AsKept demo dishwasher manual\n",
        ]
        let hashes = [
            "8710d1adbf682a9da2461d70b8b7bf6d9b6455d09b755cdf63bb2ee7690e0135",
            "3d2f31f6299ae3f024036b2dd6172e5aca871864cca40fdccf711ea08bd4d758",
            "f366371dc9cdc12758f963145cf55d64deaf042f47e3990983e2f9f70c33459b",
            "26146b5e7346872c1b79016166c00c9e6ae0a794cdd7992bf6eab97150002950",
            "48fb6a1457b068d3f942331249d88bf4a9eb250fa4e73736d113b1b8a101e4cc",
            "1a50808af084938da79e417605d38a64fa358a4d9911043516790c84d0f7d051",
            "1df00cf8978a798f9f09163c327c49d08c88440217cf1e56163fada764b061d0",
            "f2496060d43b680e6f3288b3ac2e422b41b308474794185937ff43ec0a967569",
            "463a0224cf8664807e2cae04f4552c6fd9c50336892e8cf67159cc91b36bf9b5",
            "31a0e8ab09b41bfd418d1a4e8d7cfc6e38e26b737f44250392937d121f8209a2",
        ]
        var blobs: [String: Data] = [:]
        for (hash, text) in zip(hashes, payloads) {
            blobs[hash] = Data(text.utf8)
        }
        return blobs
    }()
}

private struct Builder {
    var ids = SequentialIDGenerator(start: 1)
    var milliseconds: Int64 = Instant(isoText: "2023-06-01T08:00:00.000Z")!.millisecondsSinceUnixEpoch
    var spaces: [Space] = []
    var systems: [System] = []
    var components: [Component] = []
    var contacts: [Contact] = []
    var rules: [MaintenanceRule] = []
    var events: [Event] = []
    var warranties: [Warranty] = []
    var attachments: [Attachment] = []

    mutating func make() -> RecordSnapshot {
        let propertyNow = stamp()
        let property = Property(
            id: ids.next(),
            name: "Brīvības nams",
            timeZone: "Europe/Riga",
            currencyCode: "EUR",
            createdAt: propertyNow,
            updatedAt: propertyNow,
            kind: "townhouse",
            address: "Liepu iela 4, Piņķi",
            countryCode: "LV",
            builtYear: 2023,
            notes: "Fictional three-storey townhouse. Nothing here is a real address or a real person."
        )

        let kitchen = space("Kitchen", kind: "room")
        let upperBath = space("Upper bathroom", kind: "room")
        let lowerBath = space("Lower bathroom", kind: "room")
        let technical = space("Technical room", kind: "room")
        let terrace = space("Terrace", kind: "outdoor")
        let garden = space("Garden", kind: "outdoor")
        let living = space("Living room", kind: "room")
        let hall = space("Hall", kind: "room")

        let hvac = system("HVAC")
        let water = system("Water")
        let electrical = system("Electrical")
        let exterior = system("Exterior")
        let drainage = system("Drainage")
        let gardenSystem = system("Garden")
        let safety = system("Safety")

        let contractor = contact(
            "Andris Kalniņš",
            organization: "Siltums SIA",
            role: "Heating contractor",
            email: "info@example.com",
            phone: "+371 20000000"
        )

        let hrv = component("HRV unit", kind: .ComponentKind.equipment, spaces: [technical], systems: [hvac], manufacturer: "Zehnder", model: "ComfoAir Q350", serial: "SN-HRV-2023-0142", specs: [("Airflow", "350 m³/h"), ("Ducts", "160 mm")])
        let filters = component("HRV filters", kind: .ComponentKind.equipment, spaces: [technical], systems: [hvac], parent: hrv, manufacturer: "Zehnder", model: "G4/F7")
        let acIndoor = component("Air conditioner, indoor", spaces: [living], systems: [hvac], manufacturer: "Daikin", model: "FTXM35R", serial: "SN-AC-IN-4401")
        let acOutdoor = component("Air conditioner, outdoor", spaces: [terrace], systems: [hvac, exterior], manufacturer: "Daikin", model: "RXM35R", serial: "SN-AC-OUT-4402")
        let softener = component("Water softener", spaces: [technical], systems: [water], manufacturer: "Ecowater", model: "ESM42", serial: "SN-SOFT-118")
        let carbon = component("Carbon filter", spaces: [technical], systems: [water], manufacturer: "Pentair", model: "PCFE-20")
        let outdoorWater = component("Outdoor water line", spaces: [garden, terrace], systems: [water, gardenSystem])
        let decking = component("Terrace decking", kind: .ComponentKind.finish, spaces: [terrace], systems: [exterior], manufacturer: "Thermory", model: "Benchmark ash")
        let windows = component("Windows", kind: .ComponentKind.structure, spaces: [living], systems: [exterior], manufacturer: "Rehau", model: "SYNEGO")
        let hob = component("Induction hob", spaces: [kitchen], systems: [electrical], manufacturer: "Bosch", model: "PXY675DC1E", serial: "SN-HOB-775")
        let extractor = component("Extractor", spaces: [kitchen], systems: [hvac, electrical], manufacturer: "Bosch", model: "DWK87EM60", serial: "SN-EXT-320")
        let oven = component("Oven", spaces: [kitchen], systems: [electrical], manufacturer: "Bosch", model: "HBG675BS1", serial: "SN-OVEN-908")
        let dishwasher = component("Dishwasher", spaces: [kitchen], systems: [water, electrical], manufacturer: "Miele", model: "G 5210", serial: "SN-DW-221")
        let detectors = component("Smoke detectors", spaces: [hall], systems: [safety], manufacturer: "FireAngel", model: "ST-622")
        let drains = component("Garden drain", spaces: [garden], systems: [drainage])
        let heater = component("Water heater", spaces: [technical], systems: [water], manufacturer: "Ariston", model: "Velis Evo 80", serial: "SN-WH-2024-019")
        let oldBoiler = component("Old boiler", spaces: [technical], systems: [water], status: .ComponentStatus.retired, replacedBy: heater, manufacturer: "Junkers", model: "Cerapur")
        let switchboard = component("Switchboard", spaces: [hall], systems: [electrical], manufacturer: "Hager", model: "Volta")

        let filterRule = rule("Replace HRV filters", subject: .component(filters), kind: .EventKind.replaced, schedule: completion(6, .month), lead: 14, contact: contractor, instructions: "Use the G4 and F7 pair. Write the date on the frame.")
        let smokeRule = rule("Test smoke detectors", subject: .component(detectors), kind: .EventKind.inspected, schedule: calendar(1, .year, start: "2024-10-01", early: 14), lead: 7, instructions: "Press the test button on each detector.")
        let winterRule = rule("Winterize outdoor water", subject: .component(outdoorWater), kind: .EventKind.serviced, schedule: seasonal(from: "10-01", to: "11-15", start: "2023-09-01", early: 36), lead: 14, instructions: "Shut the indoor valve, open the outdoor tap, and drain the line.")
        let acRule = rule("Service air conditioner", subject: .component(acIndoor), kind: .EventKind.serviced, schedule: calendar(1, .year, start: "2024-12-15", early: 20), lead: 14)
        let softenerRule = rule("Refill water softener", subject: .component(softener), kind: .EventKind.serviced, schedule: completion(4, .month), lead: 7)
        let carbonRule = rule("Replace carbon filter", subject: .component(carbon), kind: .EventKind.replaced, schedule: calendar(1, .year, start: "2024-06-01", early: 14), lead: 14)
        let terraceRule = rule("Oil the terrace", subject: .component(decking), kind: .EventKind.refinished, schedule: calendar(1, .year, start: "2024-05-01", early: 14), lead: 14)
        let dishwasherRule = rule("Clean dishwasher filter", subject: .component(dishwasher), kind: .EventKind.serviced, schedule: completion(12, .month), lead: 14)
        let ovenRule = rule("Inspect the oven", subject: .component(oven), kind: .EventKind.inspected, schedule: calendar(1, .year, start: "2024-02-15", early: 14), lead: 14)
        let drainRule = rule("Clear the drains", subject: .component(drains), kind: .EventKind.serviced, schedule: seasonal(from: "09-01", to: "10-15", start: "2023-08-01", early: 14), lead: 7)
        let boardRule = rule("Inspect the switchboard", subject: .component(switchboard), kind: .EventKind.inspected, schedule: completion(24, .month), lead: 30)
        let extractorRule = rule("Clean the extractor", subject: .component(extractor), kind: .EventKind.serviced, schedule: completion(6, .month), lead: 7)

        let installs: [(EntityID, String)] = [
            (hrv, "2023-08-12"), (filters, "2023-08-12"), (acIndoor, "2023-07-02"), (acOutdoor, "2023-07-02"),
            (softener, "2023"), (carbon, "2024-03"), (outdoorWater, "2023-05-20"), (decking, "2023-06-18"),
            (windows, "2023"), (hob, "2023-09-01"), (extractor, "2023-09-01"), (oven, "2023-09-01"),
            (dishwasher, "2023-09-04"), (detectors, "2023-08-01"), (drains, "2023-05-20"),
            (heater, "2024-11-02"), (oldBoiler, "2023-04-15"), (switchboard, "2023-04-15"),
        ]
        for (item, date) in installs {
            let name = components.first { $0.id == item }!.name
            log(.EventKind.installed, title: "\(name) installed", on: date, subject: .component(item))
        }
        log(.EventKind.replaced, title: "Old boiler replaced", on: "2024-11-02", subject: .component(oldBoiler), notes: "Replaced by the Ariston water heater.")

        log(.EventKind.replaced, title: "HRV filters replaced", on: "2025-11-09", subject: .component(filters), rule: filterRule)
        log(.EventKind.replaced, title: "HRV filters replaced", on: "2026-05-09", subject: .component(filters), rule: filterRule)
        log(.EventKind.inspected, title: "Smoke detectors tested", on: "2024-10-15", subject: .component(detectors), rule: smokeRule)
        log(.EventKind.serviced, title: "Outdoor water winterized", on: "2024-10-20", subject: .component(outdoorWater), rule: winterRule)
        log(.EventKind.skipped, title: "Winterize outdoor water", on: "2025-11-01", subject: .component(outdoorWater), rule: winterRule, notes: "Left the line in service through a mild November.")
        log(.EventKind.serviced, title: "Air conditioner serviced", on: "2024-12-15", subject: .component(acIndoor), rule: acRule)
        log(.EventKind.serviced, title: "Air conditioner serviced", on: "2025-12-15", subject: .component(acIndoor), rule: acRule)
        log(.EventKind.serviced, title: "Water softener refilled", on: "2026-06-01", subject: .component(softener), rule: softenerRule)
        log(.EventKind.serviced, title: "Water softener refilled", on: "2026-10-01", subject: .component(softener), rule: softenerRule)
        log(.EventKind.replaced, title: "Carbon filter replaced", on: "2025-06-01", subject: .component(carbon), rule: carbonRule)
        log(.EventKind.replaced, title: "Carbon filter replaced", on: "2026-06-01", subject: .component(carbon), rule: carbonRule)
        log(.EventKind.refinished, title: "Terrace oiled", on: "2025-05-10", subject: .component(decking), rule: terraceRule)
        log(.EventKind.refinished, title: "Terrace oiled", on: "2026-05-10", subject: .component(decking), rule: terraceRule)
        log(.EventKind.serviced, title: "Dishwasher filter cleaned", on: "2025-03-01", subject: .component(dishwasher), rule: dishwasherRule)
        log(.EventKind.serviced, title: "Dishwasher filter cleaned", on: "2026-03-01", subject: .component(dishwasher), rule: dishwasherRule)
        log(.EventKind.inspected, title: "Oven inspected", on: "2025-02-15", subject: .component(oven), rule: ovenRule)
        log(.EventKind.inspected, title: "Oven inspected", on: "2026-02-15", subject: .component(oven), rule: ovenRule)
        log(.EventKind.serviced, title: "Drains cleared", on: "2025-09-15", subject: .component(drains), rule: drainRule)
        log(.EventKind.serviced, title: "Drains cleared", on: "2026-09-20", subject: .component(drains), rule: drainRule)
        log(.EventKind.inspected, title: "Switchboard inspected", on: "2024-01-10", subject: .component(switchboard), rule: boardRule)
        log(.EventKind.inspected, title: "Switchboard inspected", on: "2026-01-10", subject: .component(switchboard), rule: boardRule)
        log(.EventKind.serviced, title: "Extractor cleaned", on: "2026-02-20", subject: .component(extractor), rule: extractorRule)
        log(.EventKind.serviced, title: "Extractor cleaned", on: "2026-08-20", subject: .component(extractor), rule: extractorRule)

        let visitHRV = log(.EventKind.serviced, title: "HRV checked during the service visit", on: "2025-04-02", subject: .component(hrv), contact: contractor, cost: Money(minorUnits: 18600, currencyCode: "EUR"), notes: "Whole invoice. Not split across the three jobs.")
        let visitAC = log(.EventKind.inspected, title: "Air conditioner checked during the service visit", on: "2025-04-02", subject: .component(acOutdoor), contact: contractor)
        let visitExtractor = log(.EventKind.serviced, title: "Extractor checked during the service visit", on: "2025-04-02", subject: .component(extractor), contact: contractor)
        log(.EventKind.warrantyClaim, title: "Oven door hinge replaced under warranty", on: "2025-01-18", subject: .component(oven), contact: contractor)
        log(.EventKind.observation, title: "Hairline crack in one terrace board", on: "2026-05-10", subject: .component(decking), notes: "Watched, not repaired.")

        let ovenWarranty = warranty(oven, provider: "Bosch", starts: "2023-09-01", ends: "2026-12-15", terms: "Parts only.")
        _ = warranty(hrv, provider: "Zehnder", starts: "2023-08-12", ends: "2028-06-01", terms: "Heat exchanger.")
        _ = ovenWarranty

        let invoice = document("invoice.pdf", title: "Siltums service visit", kind: .AttachmentKind.invoice, date: "2025-04-02", hashIndex: 0, links: [.event(visitHRV), .event(visitAC), .event(visitExtractor)])
        _ = invoice
        _ = document("hrv-manual.pdf", title: "HRV manual", kind: .AttachmentKind.manual, hashIndex: 1, links: [.component(hrv)])
        _ = document("ac-manual.pdf", title: "Air conditioner manual", kind: .AttachmentKind.manual, hashIndex: 2, links: [.component(acIndoor), .component(acOutdoor)])
        _ = document("terrace.jpg", title: "Terrace after oiling", kind: .AttachmentKind.photo, date: "2026-05-10", hashIndex: 3, links: [.component(decking)])
        _ = document("kitchen.jpg", title: "Kitchen", kind: .AttachmentKind.photo, hashIndex: 4, links: [.space(kitchen)])
        _ = document("oven-warranty.pdf", title: "Oven warranty", kind: .AttachmentKind.warranty, hashIndex: 5, links: [.component(oven)])
        _ = document("windows.pdf", title: "Window specification", kind: .AttachmentKind.specification, hashIndex: 6, links: [.component(windows)])
        _ = document("softener.pdf", title: "Softener invoice", kind: .AttachmentKind.invoice, date: "2023", hashIndex: 7, links: [.component(softener)])
        _ = document("switchboard.jpg", title: "Switchboard", kind: .AttachmentKind.photo, hashIndex: 8, links: [.component(switchboard)])
        _ = document("dishwasher.pdf", title: "Dishwasher manual", kind: .AttachmentKind.manual, hashIndex: 9, links: [.component(dishwasher)])

        _ = upperBath
        _ = lowerBath
        _ = living
        _ = hall
        _ = water
        _ = electrical
        _ = gardenSystem
        _ = safety
        _ = hob
        _ = acOutdoor

        var snapshot = RecordSnapshot(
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
        sort(&snapshot)
        return snapshot
    }

    private mutating func stamp() -> Instant {
        let value = Instant(millisecondsSinceUnixEpoch: milliseconds)!
        milliseconds += 1000
        return value
    }

    private mutating func space(_ name: String, kind: String) -> EntityID {
        let now = stamp()
        let id = ids.next()
        spaces.append(Space(id: id, name: name, createdAt: now, updatedAt: now, kind: kind, sortOrder: spaces.count))
        return id
    }

    private mutating func system(_ name: String) -> EntityID {
        let now = stamp()
        let id = ids.next()
        systems.append(System(id: id, name: name, createdAt: now, updatedAt: now, sortOrder: systems.count))
        return id
    }

    private mutating func contact(
        _ name: String,
        organization: String,
        role: String,
        email: String,
        phone: String
    ) -> EntityID {
        let now = stamp()
        let id = ids.next()
        contacts.append(Contact(
            id: id, name: name, createdAt: now, updatedAt: now,
            organization: organization, role: role, phone: phone, email: email
        ))
        return id
    }

    private mutating func component(
        _ name: String,
        kind: Vocabulary = .ComponentKind.equipment,
        spaces spaceIDs: [EntityID],
        systems systemIDs: [EntityID],
        parent: EntityID? = nil,
        status: Vocabulary = .ComponentStatus.active,
        replacedBy: EntityID? = nil,
        manufacturer: String? = nil,
        model: String? = nil,
        serial: String? = nil,
        specs: [(String, String)] = []
    ) -> EntityID {
        let now = stamp()
        let id = ids.next()
        let specValues = specs.enumerated().map { index, pair in
            ComponentSpec(id: ids.next(), label: pair.0, value: pair.1, sortOrder: index)
        }
        components.append(Component(
            id: id, name: name, createdAt: now, updatedAt: now, kind: kind, status: status,
            parentID: parent, manufacturer: manufacturer, model: model, serialNumber: serial,
            replacedByID: replacedBy, spaceIDs: spaceIDs, systemIDs: systemIDs, specs: specValues
        ))
        return id
    }

    private mutating func rule(
        _ title: String,
        subject: SubjectRef,
        kind: Vocabulary,
        schedule: String,
        lead: Int,
        contact: EntityID? = nil,
        instructions: String? = nil
    ) -> EntityID {
        let now = stamp()
        let id = ids.next()
        rules.append(MaintenanceRule(
            id: id, subject: subject, title: title, schedule: schedule, createdAt: now, updatedAt: now,
            eventKind: kind, leadDays: lead, instructions: instructions, contactID: contact
        ))
        return id
    }

    @discardableResult
    private mutating func log(
        _ kind: Vocabulary,
        title: String,
        on date: String,
        subject: SubjectRef,
        rule: EntityID? = nil,
        contact: EntityID? = nil,
        cost: Money? = nil,
        notes: String? = nil
    ) -> EntityID {
        let now = stamp()
        let id = ids.next()
        guard let occurred = PartialDate(isoText: date) else { preconditionFailure(date) }
        events.append(Event(
            id: id, kind: kind, title: title, occurredOn: occurred, subject: subject,
            createdAt: now, updatedAt: now, ruleID: rule, contactID: contact, cost: cost, notes: notes
        ))
        return id
    }

    private mutating func warranty(
        _ component: EntityID,
        provider: String,
        starts: String,
        ends: String,
        terms: String
    ) -> EntityID {
        let now = stamp()
        let id = ids.next()
        warranties.append(Warranty(
            id: id, componentID: component, createdAt: now, updatedAt: now, provider: provider,
            startsOn: PartialDate(isoText: starts), endsOn: PartialDate(isoText: ends), terms: terms
        ))
        return id
    }

    private mutating func document(
        _ filename: String,
        title: String,
        kind: Vocabulary,
        date: String? = nil,
        hashIndex: Int,
        links targets: [AttachmentLinkTarget]
    ) -> EntityID {
        let hashes = [
            "8710d1adbf682a9da2461d70b8b7bf6d9b6455d09b755cdf63bb2ee7690e0135",
            "3d2f31f6299ae3f024036b2dd6172e5aca871864cca40fdccf711ea08bd4d758",
            "f366371dc9cdc12758f963145cf55d64deaf042f47e3990983e2f9f70c33459b",
            "26146b5e7346872c1b79016166c00c9e6ae0a794cdd7992bf6eab97150002950",
            "48fb6a1457b068d3f942331249d88bf4a9eb250fa4e73736d113b1b8a101e4cc",
            "1a50808af084938da79e417605d38a64fa358a4d9911043516790c84d0f7d051",
            "1df00cf8978a798f9f09163c327c49d08c88440217cf1e56163fada764b061d0",
            "f2496060d43b680e6f3288b3ac2e422b41b308474794185937ff43ec0a967569",
            "463a0224cf8664807e2cae04f4552c6fd9c50336892e8cf67159cc91b36bf9b5",
            "31a0e8ab09b41bfd418d1a4e8d7cfc6e38e26b737f44250392937d121f8209a2",
        ]
        let now = stamp()
        let id = ids.next()
        let data = DemoProperty.blobs[hashes[hashIndex]]!
        let links = targets.map { AttachmentLink(id: ids.next(), target: $0) }
        attachments.append(Attachment(
            id: id, sha256: hashes[hashIndex], byteSize: Int64(data.count), mediaType: mediaType(filename),
            filename: filename, createdAt: now, updatedAt: now, kind: kind, title: title,
            documentDate: date.flatMap(PartialDate.init(isoText:)), links: links
        ))
        return id
    }

    private func mediaType(_ filename: String) -> String {
        filename.hasSuffix(".jpg") ? "image/jpeg" : "application/pdf"
    }

    private func completion(_ count: Int, _ unit: Schedule.Interval.Unit) -> String {
        Schedule.completion(every: Schedule.Interval(count: count, unit: unit), start: nil).jsonText
    }

    private func calendar(_ count: Int, _ unit: Schedule.Interval.Unit, start: String, early: Int) -> String {
        Schedule.calendar(
            every: Schedule.Interval(count: count, unit: unit),
            start: CivilDate(isoText: start)!,
            earlyDays: early
        ).jsonText
    }

    private func seasonal(from: String, to: String, start: String, early: Int) -> String {
        Schedule.seasonal(
            window: Schedule.SeasonalWindow(from: MonthDay(isoText: from)!, to: MonthDay(isoText: to)!),
            start: CivilDate(isoText: start)!,
            earlyDays: early
        ).jsonText
    }
}

private func sort(_ snapshot: inout RecordSnapshot) {
    snapshot.spaces.sort { $0.id < $1.id }
    snapshot.systems.sort { $0.id < $1.id }
    snapshot.components.sort { $0.id < $1.id }
    for index in snapshot.components.indices {
        snapshot.components[index].spaceIDs.sort { $0 < $1 }
        snapshot.components[index].systemIDs.sort { $0 < $1 }
        snapshot.components[index].specs.sort { lhs, rhs in
            if lhs.sortOrder != rhs.sortOrder { return lhs.sortOrder < rhs.sortOrder }
            return lhs.id < rhs.id
        }
    }
    snapshot.contacts.sort { $0.id < $1.id }
    snapshot.maintenanceRules.sort { $0.id < $1.id }
    snapshot.events.sort { $0.id < $1.id }
    snapshot.warranties.sort { $0.id < $1.id }
    snapshot.attachments.sort { $0.id < $1.id }
    for index in snapshot.attachments.indices {
        snapshot.attachments[index].links.sort { $0.id < $1.id }
    }
}
