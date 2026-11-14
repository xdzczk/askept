import AsKeptCore
import AsKeptFixtures
import AsKeptStore
@testable import AsKept
import Foundation
import Testing

@MainActor
@Test func aPropertySurvivesReopeningTheLibrary() async throws {
    let root = try temporaryRoot("reopen")
    let environment = try makeEnvironment(root: root)
    let library = LibraryScreenModel(environment: environment)
    var draft = PropertyDraft()
    draft.name = "Brīvības nams"
    draft.timeZone = "Europe/Riga"
    draft.currencyCode = "eur"
    draft.countryCode = "lv"
    draft.builtYear = "2023"
    let id = try await library.create(draft)

    let store = try environment.library.open(id)
    let property = PropertyScreenModel(store: store, identifiers: environment.identifiers, clock: environment.clock)
    await property.load()
    try await property.addSpace(name: "Kitchen", kind: "room")
    try await property.addSpace(name: "Terrace", kind: "outdoor")
    try await property.addSystem(name: "Water")
    try await property.addSystem(name: "Electrical")
    var component = ComponentDraft(name: "Dishwasher")
    component.spaceIDs = property.spaces.map(\.id)
    component.systemIDs = property.systems.map(\.id)
    component.specs = [SpecDraft(id: property.newID(), label: "Place settings", value: "14")]
    let componentID = try await property.addComponent(component)
    property.stop()

    let reopenedEnvironment = try makeEnvironment(root: root, start: 500)
    let reopenedLibrary = LibraryScreenModel(environment: reopenedEnvironment)
    await reopenedLibrary.reload()
    #expect(reopenedLibrary.records.map(\.name) == ["Brīvības nams"])
    reopenedLibrary.selectedID = id
    let reopenedStore = try #require(try await reopenedLibrary.openSelected())
    let reopened = PropertyScreenModel(
        store: reopenedStore,
        identifiers: reopenedEnvironment.identifiers,
        clock: reopenedEnvironment.clock
    )
    await reopened.load()
    let saved = try #require(reopened.components.first { $0.id == componentID })
    #expect(saved.spaceIDs.count == 2)
    #expect(saved.systemIDs.count == 2)
    #expect(saved.specs.map(\.label) == ["Place settings"])
    #expect(reopened.snapshot?.property.currencyCode == "EUR")
    #expect(reopened.snapshot?.property.countryCode == "LV")
    reopened.stop()
}

@MainActor
@Test func deletionPreviewCountsHistoryAndChildren() async throws {
    let opened = try await openSample("deletion-preview")
    let hrv = try #require(opened.property.components.first { $0.name == "HRV unit" })
    let filters = try #require(opened.property.components.first { $0.name == "HRV filters" })
    #expect(opened.property.componentDeletion(hrv.id).childCount == 1)
    #expect(opened.property.componentDeletion(filters.id).eventCount == 3)
    #expect(opened.property.componentDeletion(filters.id).isBlockedByChildren == false)
    let bathroom = try #require(opened.property.spaces.first { $0.name == "Upper bathroom" })
    #expect(opened.property.spaceDeletion(bathroom.id) == DeletionPreview(childCount: 0, eventCount: 0, ruleCount: 0, warrantyCount: 0))
    opened.property.stop()
}

@MainActor
@Test func retiringKeepsHistory() async throws {
    let opened = try await openSample("retire")
    let windows = try #require(opened.property.components.first { $0.name == "Windows" })
    let before = opened.property.snapshot?.events.count
    try await opened.property.retire(windows.id)
    let after = try #require(opened.property.components.first { $0.id == windows.id })
    #expect(after.status.rawValue == "retired")
    #expect(opened.property.snapshot?.events.count == before)
    opened.property.stop()
}

@MainActor
@Test func aRejectedPropertyIsNotCreated() async throws {
    let environment = try makeEnvironment(root: try temporaryRoot("reject"))
    let library = LibraryScreenModel(environment: environment)
    var draft = PropertyDraft()
    draft.name = "House"
    draft.currencyCode = "euros"
    await #expect(throws: FormError.currency) {
        try await library.create(draft)
    }
    await library.reload()
    #expect(library.records.isEmpty)
}

private struct Opened {
    var property: PropertyScreenModel
}

@MainActor
private func openSample(_ name: String) async throws -> Opened {
    let environment = try makeEnvironment(root: try temporaryRoot(name))
    let library = LibraryScreenModel(environment: environment)
    let id = try await library.loadSample()
    let store = try #require(try await library.openSelected())
    #expect(store.directory.lastPathComponent == id.rawValue)
    let property = PropertyScreenModel(store: store, identifiers: environment.identifiers, clock: environment.clock)
    await property.load()
    return Opened(property: property)
}

@MainActor
private func makeEnvironment(root: URL, start: UInt64 = 100) throws -> AppEnvironment {
    AppEnvironment(
        library: try RecordLibrary(root: root),
        clock: FixedClock(Instant(isoText: "2026-11-01T10:00:00.000Z")!),
        identifiers: SequentialIDGenerator(start: start),
        allowsSampleInSettings: true
    )
}

private func temporaryRoot(_ name: String) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("askept-app-\(name)", isDirectory: true)
    if FileManager.default.fileExists(atPath: root.path) {
        try FileManager.default.removeItem(at: root)
    }
    return root
}
