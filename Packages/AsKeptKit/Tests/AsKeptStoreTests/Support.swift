import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation

enum TestLibrary {
    static func make(_ name: String, clock: any Clock = FixedClock(fixedNow())) throws -> RecordLibrary {
        let root = FileManager.default.temporaryDirectory
            .appendingPathComponent("askept-\(name)", isDirectory: true)
        if FileManager.default.fileExists(atPath: root.path) {
            try FileManager.default.removeItem(at: root)
        }
        return try RecordLibrary(root: root, clock: clock)
    }
}

func repositoryRoot(from file: String = #filePath) -> URL {
    URL(fileURLWithPath: file)
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
        .deletingLastPathComponent()
}

func fixedNow() -> Instant {
    Instant(isoText: "2026-01-01T00:00:00.000Z")!
}

func sampleProperty(_ ids: inout SequentialIDGenerator, name: String = "House") -> Property {
    let now = fixedNow()
    return Property(
        id: ids.next(),
        name: name,
        timeZone: "Europe/Riga",
        currencyCode: "EUR",
        createdAt: now,
        updatedAt: now
    )
}

func sampleSpace(_ ids: inout SequentialIDGenerator, name: String, parent: EntityID? = nil) -> Space {
    let now = fixedNow()
    return Space(id: ids.next(), name: name, createdAt: now, updatedAt: now, parentID: parent)
}

func sampleSystem(_ ids: inout SequentialIDGenerator, name: String, parent: EntityID? = nil) -> System {
    let now = fixedNow()
    return System(id: ids.next(), name: name, createdAt: now, updatedAt: now, parentID: parent)
}

func sampleComponent(
    _ ids: inout SequentialIDGenerator,
    name: String,
    parent: EntityID? = nil,
    spaces: [EntityID] = [],
    systems: [EntityID] = []
) -> Component {
    let now = fixedNow()
    return Component(
        id: ids.next(),
        name: name,
        createdAt: now,
        updatedAt: now,
        parentID: parent,
        spaceIDs: spaces,
        systemIDs: systems
    )
}

func sampleContact(_ ids: inout SequentialIDGenerator, name: String = "Ada") -> Contact {
    let now = fixedNow()
    return Contact(id: ids.next(), name: name, createdAt: now, updatedAt: now)
}

func sampleEvent(
    _ ids: inout SequentialIDGenerator,
    title: String,
    subject: SubjectRef,
    kind: Vocabulary = .EventKind.serviced,
    rule: EntityID? = nil,
    contact: EntityID? = nil,
    on text: String = "2026-01-02"
) -> Event {
    let now = fixedNow()
    return Event(
        id: ids.next(),
        kind: kind,
        title: title,
        occurredOn: PartialDate(isoText: text)!,
        subject: subject,
        createdAt: now,
        updatedAt: now,
        ruleID: rule,
        contactID: contact
    )
}

func sampleRule(
    _ ids: inout SequentialIDGenerator,
    title: String,
    subject: SubjectRef,
    kind: Vocabulary = .EventKind.serviced,
    schedule: String? = nil
) -> MaintenanceRule {
    let now = fixedNow()
    let text = schedule ?? Schedule.completion(
        every: Schedule.Interval(count: 1, unit: .year),
        start: nil
    ).jsonText
    return MaintenanceRule(
        id: ids.next(),
        subject: subject,
        title: title,
        schedule: text,
        createdAt: now,
        updatedAt: now,
        eventKind: kind
    )
}

func openDemo(named name: String) throws -> (library: RecordLibrary, store: RecordStore, snapshot: RecordSnapshot) {
    let snapshot = DemoProperty.make()
    try snapshot.validate()
    let library = try TestLibrary.make(name)
    let store = try library.create(snapshot.property)
    try store.importSnapshot(snapshot)
    return (library, store, snapshot)
}

struct Halt: Error, Equatable {}

struct HaltAt: WriteCheckpoint {
    var name: String
    func checkpoint(_ name: String) throws {
        if name == self.name { throw Halt() }
    }
}
