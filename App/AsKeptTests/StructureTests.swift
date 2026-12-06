import AsKeptArchive
import AsKeptCore
import AsKeptFixtures
import AsKeptStore
@testable import AsKept
import Foundation
import CoreGraphics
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
    #expect(opened.property.snapshot?.events.count == (before ?? 0) + 1)
    let removed = opened.property.snapshot?.events.filter { $0.kind.rawValue == "removed" && $0.subject == .component(windows.id) }
    #expect(removed?.count == 1)
    #expect(removed?.first?.title == "Windows retired")
    opened.property.stop()
}

@MainActor
@Test func aYearOnlyEventIsLabelledAsAYear() async throws {
    let opened = try await openSample("timeline")
    var draft = EventDraft(kind: "observation", title: "Painted the hall", precision: .year, year: "2023", currency: "EUR")
    try await opened.property.logEvent(draft)
    let years = opened.property.timeline()
    let year = try #require(years.first { $0.year == 2023 })
    let undated = try #require(year.months.first { $0.undatedWithinYear })
    let painted = try #require(undated.entries.first { $0.event.title == "Painted the hall" })
    #expect(painted.label == "2023")
    #expect(painted.label.contains("January") == false)
    let windows = opened.property.snapshot?.events.first { $0.title == "Windows installed" }
    let windowsEntry = year.months.flatMap(\.entries).first { $0.event.id == windows?.id }
    #expect(windowsEntry?.label == "2023")

    draft.title = "Painted the hall again"
    draft.precision = .month
    draft.month = "5"
    try await opened.property.updateEvent(painted.event.id, draft: draft)
    let updated = opened.property.timeline().flatMap(\.months).flatMap(\.entries).first { $0.event.id == painted.event.id }
    #expect(updated?.label == "May 2023")

    #expect(throws: FormError.cost) { try EventEntry.cost(EventDraft(costAmount: "12.345", currency: "EUR")) }
    #expect(try EventEntry.cost(EventDraft(costAmount: "186", currency: "eur"))?.minorUnits == 18600)
    #expect(try EventEntry.cost(EventDraft(costAmount: "", currency: "EUR")) == nil)

    try await opened.property.deleteEvent(painted.event.id)
    let gone = opened.property.snapshot?.events.contains { $0.id == painted.event.id }
    #expect(gone == false)
    opened.property.stop()
}

@Test func phrasingCoversEveryPhaseAndEachDatePrecision() {
    for phase in [RuleStatus.Phase.upcoming, .dueSoon, .due, .overdue, .notScheduled, .unsupported] {
        let one = MaintenancePhrasing.phase(phase, count: 1)
        let many = MaintenancePhrasing.phase(phase, count: 3)
        #expect(one != many)
        #expect(one.contains("1"))
    }
    #expect(MaintenancePhrasing.skipped("Winterize outdoor water") == "Winterize outdoor water was skipped. It was not done.")
    #expect(MaintenancePhrasing.lastDone(.year(2023)) == "Last recorded in 2023.")
    #expect(MaintenancePhrasing.lastDone(.month(year: 2024, month: 3)) == "Last done March 2024.")
    #expect(MaintenancePhrasing.lastDone(.day(CivilDate(year: 2024, month: 10, day: 20)!)) == "Last done 20 October 2024.")
}

@Test func aLateSkipAdvancesFromTheScheduledDate() throws {
    let schedule = Schedule.completion(every: Schedule.Interval(count: 12, unit: .month), start: nil)
    let done = PartialDate.day(CivilDate(year: 2026, month: 1, day: 15)!)
    let today = CivilDate(year: 2027, month: 7, day: 1)!
    let status = ScheduleEngine.status(schedule: schedule, leadDays: 14, resolutions: [Resolution(date: done, outcome: .done)], today: today)
    let scheduled = try #require(status.pending).opens
    let after = ScheduleEngine.status(
        schedule: schedule,
        leadDays: 14,
        resolutions: [Resolution(date: done, outcome: .done), Resolution(date: .day(scheduled), outcome: .skipped)],
        today: today
    )
    #expect(after.lastDone == done)
    #expect(after.pending?.opens == scheduled.adding(months: 12))
}

@Test func remindersMatchThePlannerAndStayOffWhenDisabled() {
    var ids = SequentialIDGenerator(start: 4)
    let record = ids.next()
    let rule = ids.next()
    let date = CivilDate(year: 2027, month: 1, day: 15)!
    let planned = [
        PlannedNotification(
            identifier: "\(record.rawValue)/\(rule.rawValue)/due/\(date.isoText)",
            recordID: record,
            ruleID: rule,
            date: date,
            kind: .due,
            sentence: "Filters are due on \(date.isoText)."
        )
    ]
    let on = ReminderSync.requests(from: planned, enabled: true, hour: 9, minute: 0)
    #expect(on.count == planned.count)
    #expect(on[0].identifier.hasPrefix(record.rawValue + "/"))
    #expect(on[0].year == 2027 && on[0].month == 1 && on[0].day == 15 && on[0].hour == 9)
    #expect(ReminderSync.requests(from: planned, enabled: false, hour: 9, minute: 0).isEmpty)
}

@MainActor
@Test func loggingAndSkippingMoveTheDemoWithoutARestart() async throws {
    let opened = try await openSample("maintenance")
    let snapshot = try #require(opened.property.snapshot)
    let today = try #require(opened.property.today())
    let smoke = try #require(snapshot.maintenanceRules.first { $0.title == "Test smoke detectors" })
    let winter = try #require(snapshot.maintenanceRules.first { $0.title == "Winterize outdoor water" })
    let before = try #require(opened.property.summaryForToday())
    #expect(before.needsAttention.contains { $0.ruleID == smoke.id })
    let lastDone = opened.property.ruleStatus(winter)?.lastDone
    let next = opened.property.skipPreview(ruleID: winter.id, on: today)?.statusAfterSave.pending?.opens
    #expect(next != nil)
    try await opened.property.logMaintenance(ruleID: smoke.id, on: .day(today), title: nil)
    try await opened.property.skip(ruleID: winter.id, today: today)
    let after = try #require(opened.property.summaryForToday())
    #expect(after.needsAttention.contains { $0.ruleID == smoke.id } == false)
    #expect(after.needsAttention.contains { $0.ruleID == winter.id } == false)
    let winterStatus = try #require(opened.property.ruleStatus(winter))
    #expect(winterStatus.lastDone == lastDone)
    #expect(winterStatus.pending?.opens == next)
    let logged = opened.property.snapshot?.events.contains { $0.ruleID == smoke.id && $0.occurredOn == .day(today) }
    #expect(logged == true)
    let skipped = opened.property.timeline().flatMap(\.months).flatMap(\.entries).contains { $0.event.kind.rawValue == "skipped" && $0.event.ruleID == winter.id }
    #expect(skipped)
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
private func makeEnvironment(root: URL, start: UInt64 = 1_000_000) throws -> AppEnvironment {
    AppEnvironment(
        library: try RecordLibrary(root: root),
        clock: FixedClock(Instant(isoText: "2026-11-01T10:00:00.000Z")!),
        identifiers: SequentialIDGenerator(start: start),
        allowsSampleInSettings: true,
        reminders: ReminderScheduler(center: RecordingReminderCenter())
    )
}

private func temporaryRoot(_ name: String) throws -> URL {
    let root = FileManager.default.temporaryDirectory.appendingPathComponent("askept-app-\(name)", isDirectory: true)
    if FileManager.default.fileExists(atPath: root.path) {
        try FileManager.default.removeItem(at: root)
    }
    return root
}

@MainActor
@Test func restoreRequiresAnExplicitCollisionChoice() async throws {
    let root = try temporaryRoot("restore-collision")
    let center = RecordingReminderCenter()
    let environment = try restoreEnvironment(root: root, center: center)
    let model = LibraryScreenModel(environment: environment)
    let baseline = try await model.loadSample()
    let original = try environment.library.open(baseline)
    let originalSnapshot = try original.snapshot()
    var updated = DemoProperty.make()
    updated.property.name = "Name in copy"
    let exportTime = try #require(Instant(isoText: "2027-01-01T00:00:00.000Z"))
    let file = try demoCopy(updated, folder: root, exportedAt: exportTime)

    await model.beginRestore(file)
    guard case .collision(let collision) = model.restoreStep else {
        Issue.record("Expected an explicit collision")
        return
    }
    #expect(collision.local.updatedAt == (try environment.library.summary(baseline))?.updatedAt)
    #expect(collision.incoming.exportedAt == exportTime)
    #expect(collision.incoming.exportedAt > collision.local.updatedAt)
    #expect(collision.incoming.snapshot.property.updatedAt == updated.property.updatedAt)
    #expect(collision.canReplace && collision.canKeepBoth)
    #expect(try original.snapshot() == originalSnapshot)
    await model.resolveRestore(.cancel)
    #expect(model.restoreStep == nil)
    #expect(try original.snapshot() == originalSnapshot)
    #expect(try environment.library.records().count == 1)

    await model.beginRestore(file)
    await model.resolveRestore(.keepBoth)
    let cloneID = try #require(model.selectedID)
    #expect(cloneID != baseline)
    #expect(try environment.library.open(cloneID).snapshot().property.name == updated.property.name)
    #expect(try original.snapshot() == originalSnapshot)

    await model.beginRestore(file)
    await model.resolveRestore(.replace)
    #expect(model.selectedID == baseline)
    #expect(try environment.library.open(baseline).snapshot().property.name == updated.property.name)
    #expect(try environment.library.records().count == 2)
}

@MainActor
@Test func anInterveningWriteRefreshesTheCollisionAndRequiresAnotherChoice() async throws {
    let root = try temporaryRoot("restore-revision")
    let environment = try restoreEnvironment(root: root, center: RecordingReminderCenter())
    let model = LibraryScreenModel(environment: environment)
    let id = try await model.loadSample()
    let store = try environment.library.open(id)
    var incoming = DemoProperty.make()
    incoming.property.name = "Earlier copy"
    let copy = try demoCopy(incoming, folder: root)
    await model.beginRestore(copy)
    var local = try store.snapshot().property
    local.name = "Intervening edit"
    try store.updateProperty(local)
    await model.resolveRestore(.replace)
    guard case .collision(let refreshed) = model.restoreStep else {
        Issue.record("Expected to review the changed local property again")
        return
    }
    #expect(refreshed.local.name == local.name)
    #expect(model.restoreError != nil)
    #expect(try store.snapshot().property == local)
    await model.resolveRestore(.cancel)
    #expect(try store.snapshot().property == local)
}

@MainActor
@Test func anOpenPropertyViewStopsShowingTheRetiredRecordAfterReplacement() async throws {
    let root = try temporaryRoot("retired-window")
    let environment = try restoreEnvironment(root: root, center: RecordingReminderCenter())
    let library = LibraryScreenModel(environment: environment)
    let id = try await library.loadSample()
    let store = try environment.library.open(id)
    let property = PropertyScreenModel(store: store, identifiers: environment.identifiers, clock: environment.clock)
    await property.load()
    defer { property.stop() }
    #expect(property.snapshot?.property.id == id)

    var snapshot = DemoProperty.make()
    snapshot.property.name = "New local copy"
    let copy = try demoCopy(snapshot, folder: root)
    await library.beginRestore(copy)
    await library.resolveRestore(.replace)

    for _ in 0..<100 where property.errorMessage == nil {
        try await Task.sleep(for: .milliseconds(20))
    }
    #expect(property.snapshot == nil)
    #expect(property.errorMessage == Phrasing.message(for: StoreError.recordChanged))
    #expect(try environment.library.open(id).snapshot().property.name == "New local copy")
}

@MainActor
@Test func aDamagedPropertyRemainsInTheListWhileAHealthyPropertyOpens() async throws {
    let root = try temporaryRoot("library-unavailable")
    let environment = try restoreEnvironment(root: root, center: RecordingReminderCenter())
    let model = LibraryScreenModel(environment: environment)
    let healthy = try await model.loadSample()
    let damaged = environment.identifiers.next()
    let folder = root.appendingPathComponent(damaged.rawValue)
    try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
    let database = folder.appendingPathComponent("record.sqlite")
    let bytes = Data("missing SQLite header".utf8)
    try bytes.write(to: database)
    await model.start()
    #expect(model.libraryReadError == nil)
    #expect(model.selectedID == healthy)
    #expect(model.records.first { $0.id == damaged }?.issue == .unreadable)
    #expect(try await model.openSelected()?.snapshot().property.id == healthy)
    model.selectedID = damaged
    #expect(try await model.openSelected() == nil)
    await model.retryAccess()
    #expect(try Data(contentsOf: database) == bytes)
    #expect(model.libraryReadError == nil)
    #expect(model.selectedRecord?.mode == .unavailable(.unreadable))
}

@MainActor
@Test func replacingWithAHeldArchiveRemovesOnlyItsOwnReminders() async throws {
    let root = try temporaryRoot("restore-held")
    let center = RecordingReminderCenter()
    let environment = try restoreEnvironment(root: root, center: center)
    let model = LibraryScreenModel(environment: environment)
    let id = try await model.loadSample()
    let other = environment.identifiers.next()
    let owned = staleReminder(id)
    let unrelated = staleReminder(other)
    center.pending = [owned, unrelated]
    let source = try AsKeptArchive.read(Data(contentsOf: demoCopy(DemoProperty.make(), folder: root)))
    var object = try #require(try JSONSerialization.jsonObject(with: source.recordJSON) as? [String: Any])
    object["future_collection"] = []
    let record = try JSONSerialization.data(withJSONObject: object, options: [.sortedKeys])
    var manifest = try #require(try JSONSerialization.jsonObject(with: source.manifestJSON) as? [String: Any])
    manifest["record"] = ["path": "record.json", "sha256": SHA256.hex(record), "bytes": record.count]
    let file = root.appendingPathComponent("held.askept")
    try AsKeptArchive.reexport(manifest: JSONSerialization.data(withJSONObject: manifest), record: record, blobs: source.blobs)
        .write(to: file)

    await model.beginRestore(file)
    guard case .collision(let collision) = model.restoreStep else {
        Issue.record("Expected an explicit collision")
        return
    }
    #expect(!collision.canKeepBoth)
    #expect(center.pending == [owned, unrelated])
    await model.resolveRestore(.replace)
    #expect(center.pending == [unrelated])
    #expect(center.added.isEmpty)
    let store = try environment.library.open(id)
    let property = PropertyScreenModel(store: store, identifiers: environment.identifiers, clock: environment.clock)
    await property.load()
    #expect(!property.canEdit)
    #expect(property.isHeld)
    let now = try #require(property.summaryForToday())
    #expect(now.isHeld && !now.isAllClear && now.needsAttention.isEmpty && now.comingUp.isEmpty)
    #expect(try store.notificationSources(at: environment.clock.now()).isEmpty)
    let exportFile = try await model.exportSelected(passphrase: nil)
    let exported = try AsKeptArchive.read(Data(contentsOf: exportFile.url))
    #expect(exported.recordJSON == record)
    #expect(exported.blobs == source.blobs)
    property.stop()
}

@MainActor
@Test(arguments: [false, true])
func launchLiftsAnUnderstoodHoldOnlyAfterVerification(failRebuild: Bool) async throws {
    let root = try temporaryRoot("lift-\(failRebuild)")
    let center = RecordingReminderCenter()
    let environment = try restoreEnvironment(root: root, center: center)
    let model = LibraryScreenModel(environment: environment)
    let original = DemoProperty.make()
    var retained = original
    if failRebuild {
        let linked = try #require(retained.events.firstIndex { $0.ruleID != nil })
        retained.events[linked].kind = .EventKind.observation
    }
    let read = try AsKeptArchive.read(Data(contentsOf: demoCopy(retained, folder: root)))
    let held = HeldDocuments(record: read.recordJSON, manifest: read.manifestJSON)
    try environment.library.install(original, destination: .newRecord, held: held) { directory in
        for bytes in read.blobs.values {
            _ = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: copyDate)
        }
    }
    let before = try environment.library.open(read.recordID)
    #expect(before.mode == .held)
    await model.start()
    let after = try environment.library.open(read.recordID)
    if failRebuild {
        #expect(after.mode == .held)
        #expect(try after.heldDocuments() == held)
        #expect(try after.snapshot() == before.snapshot())
        #expect(center.added.isEmpty)
        #expect(model.restoreNotice != nil)
        let exported = try await model.exportSelected(passphrase: nil)
        let roundTrip = try AsKeptArchive.read(Data(contentsOf: exported.url))
        #expect(roundTrip.manifestJSON == held.manifest)
        #expect(roundTrip.recordJSON == held.record)
    } else {
        #expect(after.mode == .editable)
        #expect(try after.heldDocuments() == nil)
        #expect(try sameRecord(after.snapshot(), read.snapshot))
        #expect(model.restoreNotice == nil)
        #expect(!center.added.isEmpty)
    }
}

@MainActor
private final class RecordingReminderCenter: ReminderCenter {
    var pending: [String] = []
    var added: [String] = []
    var permissionGranted = true
    func pendingIdentifiers() async -> [String] { pending }
    func remove(_ identifiers: [String]) { pending.removeAll { identifiers.contains($0) } }
    func requestPermission() async -> Bool { permissionGranted }
    func add(_ request: ReminderRequest, timeZone: String) async {
        pending.append(request.identifier)
        added.append(request.identifier)
    }
}

@MainActor
private func restoreEnvironment(root: URL, center: RecordingReminderCenter) throws -> AppEnvironment {
    let clock = FixedClock(Instant(isoText: "2026-11-01T10:00:00.000Z")!)
    return AppEnvironment(library: try RecordLibrary(root: root, clock: clock), clock: clock,
                   identifiers: SequentialIDGenerator(start: 1_000_000), allowsSampleInSettings: true,
                   reminders: ReminderScheduler(center: center))
}

private let copyDate = Instant(isoText: "2026-01-01T00:00:00.000Z")!

private func demoCopy(_ snapshot: RecordSnapshot, folder: URL, exportedAt: Instant = copyDate) throws -> URL {
    let file = folder.appendingPathComponent("copy.askept")
    try AsKeptArchive.export(snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: exportedAt).write(to: file)
    return file
}

private func sameRecord(_ lhs: RecordSnapshot, _ rhs: RecordSnapshot) throws -> Bool {
    let left = try AsKeptArchive.export(snapshot: lhs, blobs: DemoProperty.blobs, exportedAt: copyDate)
    let right = try AsKeptArchive.export(snapshot: rhs, blobs: DemoProperty.blobs, exportedAt: copyDate)
    return try AsKeptArchive.read(left).recordJSON == AsKeptArchive.read(right).recordJSON
}

private func staleReminder(_ recordID: EntityID) -> String {
    "\(recordID.rawValue)/\(recordID.rawValue)/due/2027-01-02"
}

@MainActor
@Test(arguments: ["editable", "held", "unreadable", "newer", "wrong-property"])
func reminderRefreshIsolatesEachProperty(secondMode: String) async throws {
    let center = RecordingReminderCenter()
    let environment = try restoreEnvironment(root: temporaryRoot("reminder-isolation-\(secondMode)"), center: center)
    let first = DemoProperty.make()
    var generator = SequentialIDGenerator(start: 200_000)
    let second = try IdentifierRemap.clone(first, generator: &generator)
    let library = environment.library

    func install(_ snapshot: RecordSnapshot, in library: RecordLibrary, held: HeldDocuments? = nil) throws {
        try library.install(snapshot, destination: .newRecord, held: held) { directory in
            for bytes in DemoProperty.blobs.values {
                _ = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: copyDate)
            }
        }
    }

    try install(first, in: library)
    let held = secondMode == "held" ? HeldDocuments(record: Data(), manifest: Data()) : nil
    if secondMode == "unreadable" || secondMode == "wrong-property" {
        let directory = library.root.appendingPathComponent(second.property.id.rawValue)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
        let database = directory.appendingPathComponent("record.sqlite")
        if secondMode == "wrong-property" {
            let fixture = try RecordLibrary(root: directory.appendingPathComponent("fixture"))
            // A held installation finalizes SQLite in rollback journal mode,
            // so we can copy its database without needing WAL sidecar files.
            try install(first, in: fixture, held: HeldDocuments(record: Data(), manifest: Data()))
            let original = fixture.root.appendingPathComponent(first.property.id.rawValue)
                .appendingPathComponent("record.sqlite")
            try FileManager.default.copyItem(at: original, to: database)
            #expect(try library.summary(second.property.id)?.issue == .identityMismatch)
        } else {
            try Data(repeating: 42, count: 512).write(to: database)
        }
    } else {
        try install(second, in: library, held: held)
        if secondMode == "newer" {
            // SQLite stores user_version as a big-endian word at offset 60.
            let database = library.root.appendingPathComponent(second.property.id.rawValue)
                .appendingPathComponent("record.sqlite")
            let file = try FileHandle(forWritingTo: database)
            try file.seek(toOffset: 60)
            try file.write(contentsOf: Data([0, 0, 0, 99]))
            try file.close()
            #expect(try library.summary(second.property.id)?.mode == .newerDatabaseSchema)
        }
    }

    let now = environment.clock.now()
    var expected = try library.open(first.property.id).notificationSources(at: now)
    #expect(!expected.isEmpty)
    if secondMode == "editable" {
        let other = try library.open(second.property.id).notificationSources(at: now)
        #expect(!other.isEmpty)
        expected += other
    }
    let expectedIdentifiers = NotificationPlan.plan(sources: expected).map(\.identifier)
    let unrelated = "feature/\(first.property.id.rawValue)"
    let unrelatedUUIDPrefix = "\(first.property.id.rawValue)/a-different-feature"
    center.pending = [staleReminder(first.property.id), staleReminder(second.property.id), unrelated, unrelatedUUIDPrefix]

    await environment.reminders.refresh(library: library, now: now, enabled: true, hour: 9, minute: 0)
    #expect(center.added == expectedIdentifiers)
    #expect(Set(center.pending) == Set(expectedIdentifiers + [unrelated, unrelatedUUIDPrefix]))

    center.permissionGranted = false
    center.added = []
    await environment.reminders.refresh(library: library, now: now, enabled: true, hour: 9, minute: 0)
    #expect(center.added.isEmpty)
    #expect(Set(center.pending) == Set([unrelated, unrelatedUUIDPrefix]))

    center.permissionGranted = true
    await environment.reminders.refresh(library: library, now: now, enabled: true, hour: 9, minute: 0)
    #expect(center.added == expectedIdentifiers)
}

@MainActor
@Test func deletingTheLocalRecordCancelsOnlyItsReminders() async throws {
    let center = RecordingReminderCenter()
    let environment = try restoreEnvironment(root: temporaryRoot("delete-notification"), center: center)
    let model = LibraryScreenModel(environment: environment)
    let id = try await model.loadSample()
    let another = environment.identifiers.next()
    center.pending = [staleReminder(id), staleReminder(another), id.rawValue + "/other-feature"]
    try await model.delete(id)
    #expect(center.pending == [staleReminder(another), id.rawValue + "/other-feature"])
    #expect(model.records.isEmpty && model.selectedID == nil)
}

@MainActor
@Test func aSharedInvoiceUsesOwnedBytesAndSurvivesUnlinkingAndDeletion() async throws {
    let workspace = try ArchiveWorkspace()
    let url = workspace.url.appendingPathComponent("contractor.pdf")
    var page = CGRect(x: 0, y: 0, width: 200, height: 300)
    let writer = try #require(CGContext(url as CFURL, mediaBox: &page, nil))
    writer.beginPDFPage(nil)
    writer.fill(CGRect(x: 40, y: 40, width: 60, height: 90))
    writer.endPDFPage()
    writer.closePDF()
    let original = try Data(contentsOf: url)

    let environment = try makeEnvironment(root: try temporaryRoot("shared-invoice"))
    let library = LibraryScreenModel(environment: environment)
    let recordID = try await library.create(PropertyDraft(name: "House"))
    let store = try environment.library.open(recordID)
    let model = PropertyScreenModel(store: store, identifiers: environment.identifiers, clock: environment.clock)
    await model.load()
    defer { model.stop() }

    let first = try await model.addComponent(ComponentDraft(name: "Boiler"))
    let second = try await model.addComponent(ComponentDraft(name: "Radiator"))
    let event = try await model.logEvent(EventDraft(kind: "serviced", title: "Annual service", precision: .year, year: "2023"))
    try await model.attach(from: url, filename: "contractor.pdf", mediaType: "application/pdf", target: .event(event))
    try FileManager.default.removeItem(at: url)

    let attached = try #require(model.snapshot?.attachments.first)
    try await model.linkDocument(attached.id, to: .component(first))
    try await model.linkDocument(attached.id, to: .component(second))
    var draft = DocumentDraft(attached)
    draft.title = "Shared service invoice"
    draft.kind = "invoice"
    draft.date = PartialDateDraft(.month(year: 2023, month: 5))
    draft.notes = "One invoice for both components."
    try await model.updateDocument(attached.id, draft: draft)

    let updated = try #require(try store.snapshot().attachments.first)
    #expect(updated.filename == "contractor.pdf")
    #expect(updated.sha256 == SHA256.hex(original))
    #expect(updated.documentDate == .month(year: 2023, month: 5))
    #expect(Set(updated.links.map(\.target)) == [.event(event), .component(first), .component(second)])

    let preview = try await model.documentFile(updated)
    #expect(preview.url != url)
    #expect(preview.url.pathExtension == "pdf")
    #expect(try Data(contentsOf: preview.url) == original)
    #expect(CGPDFDocument(preview.url as CFURL)?.numberOfPages == 1)
    let cache = workspace.url.appendingPathComponent("thumbnails", isDirectory: true)
    let cacheFile = DocumentThumbnail.cacheFile(for: updated, in: cache)
    #expect(try await DocumentThumbnail.load(updated, property: model, in: cache) != nil)
    try FileManager.default.removeItem(at: cacheFile)
    #expect(try await DocumentThumbnail.load(updated, property: model, in: cache) != nil)
    #expect(FileManager.default.fileExists(atPath: cacheFile.path))

    let link = try #require(updated.links.first { $0.target == .component(second) })
    try await model.unlinkDocument(link.id)
    let unlinked = try #require(try store.snapshot().attachments.first)
    #expect(Set(unlinked.links.map(\.target)) == [.event(event), .component(first)])
    try await model.deleteComponent(first, includingHistory: false)
    let remaining = try #require(try store.snapshot().attachments.first)
    #expect(remaining.links.map(\.target) == [.event(event)])
    #expect(remaining.sha256 == updated.sha256)

    let owned = BlobStore.location(recordDirectory: store.directory, sha256: updated.sha256)
    try Data("damaged".utf8).write(to: owned)
    #expect(try store.verify().damagedTitles == ["Shared service invoice"])
    await #expect(throws: StoreError.self) { try await model.documentFile(remaining) }
}

@MainActor
@Test func contractorFieldsRoundTripAndHistoryPreventsDeletion() async throws {
    let opened = try await openSample("contact-fields")
    let property = opened.property
    defer { property.stop() }
    var draft = ContactDraft(name: "Gads Heating", organization: "Gads Ltd", role: "Installer",
                             phone: "+37123456789", email: "heat@example.test", website: "https://example.test",
                             address: "5 Oak Lane", notes: "Call in the morning.")
    try await property.addContact(draft)
    let saved = try #require(property.contacts.first { $0.name == draft.name })
    #expect(ContactDraft.from(saved) == draft)
    draft.website = "https://gads.example.test"
    draft.address = "7 Oak Lane"
    try await property.updateContact(saved.id, draft: draft)
    #expect(property.contacts.first { $0.id == saved.id }.map(ContactDraft.from) == draft)

    var event = EventDraft(kind: "serviced", title: "Boiler service", precision: .year, year: "2026")
    event.contactID = saved.id
    let eventID = try await property.logEvent(event)
    await #expect(throws: StoreError.contactBlocksDeletion) { try await property.deleteContact(saved.id) }
    try await property.deleteEvent(eventID)
    try await property.deleteContact(saved.id)
    #expect(!property.contacts.contains { $0.id == saved.id })
}

@MainActor
@Test func warrantyEditsKeepPrecisionAndUpdateNow() async throws {
    let opened = try await openSample("warranty-edit")
    let property = opened.property
    defer { property.stop() }
    let component = try #require(property.components.first)
    var draft = WarrantyDraft()
    draft.provider = "Builder"
    draft.start = PartialDateDraft(.year(2023))
    draft.end = PartialDateDraft(.month(year: 2026, month: 12))
    draft.contactID = property.contacts.first?.id
    try await property.saveWarranty(draft, for: component.id)
    let warranty = try #require(property.snapshot?.warranties.first { $0.provider == "Builder" })
    #expect(warranty.startsOn == .year(2023))
    #expect(warranty.endsOn == .month(year: 2026, month: 12))
    #expect(warranty.contactID == draft.contactID)
    #expect(property.summaryForToday()?.expiringWarranties.contains { $0.warrantyID == warranty.id } == true)

    draft.terms = "Parts and labor"
    draft.end = PartialDateDraft(.year(2028))
    try await property.saveWarranty(draft, for: component.id, id: warranty.id)
    #expect(property.snapshot?.warranties.first { $0.id == warranty.id }?.terms == draft.terms)
    #expect(property.summaryForToday()?.expiringWarranties.contains { $0.warrantyID == warranty.id } == false)
    try await property.deleteWarranty(warranty.id)
    #expect(property.snapshot?.warranties.contains { $0.id == warranty.id } == false)
}

@MainActor
@Test func appCopiesRestoreIntoAnIndependentLibrary() async throws {
    let sourceEnvironment = try makeEnvironment(root: try temporaryRoot("copy-source"))
    let source = LibraryScreenModel(environment: sourceEnvironment)
    let id = try await source.loadSample()
    let expected = try sourceEnvironment.library.open(id).snapshot()
    let plain = try await source.exportSelected(passphrase: nil)
    let destinationEnvironment = try makeEnvironment(root: try temporaryRoot("copy-destination"))
    let destination = LibraryScreenModel(environment: destinationEnvironment)
    await destination.beginRestore(plain.url)
    #expect(destination.restoreError == nil)
    #expect(destination.selectedID == id)
    let installed = try destinationEnvironment.library.open(id)
    #expect(try installed.snapshot() == expected)
    #expect(try installed.verify().damagedTitles.isEmpty)
    let again = try await destination.exportSelected(passphrase: nil)
    let first = try AsKeptArchive.read(Data(contentsOf: plain.url))
    let second = try AsKeptArchive.read(Data(contentsOf: again.url))
    #expect(first.recordJSON == second.recordJSON)
    #expect(first.blobs == second.blobs)
}

@MainActor
@Test func allScheduleDraftsPreviewWhatTheySave() async throws {
    let opened = try await openSample("rule-drafts")
    let property = opened.property
    defer { property.stop() }
    let today = try #require(property.today())
    for form in ScheduleForm.allCases {
        var draft = RuleDraft(today: today)
        draft.form = form
        draft.title = "Preview \(form.rawValue)"
        draft.lastDone = PartialDateDraft(.month(year: 2025, month: 4))
        let preview = try draft.preview(today: today, pastEvents: [])
        try await property.addRule(draft)
        let rule = try #require(property.snapshot?.maintenanceRules.first { $0.title == draft.title })
        #expect(property.ruleStatus(rule) == preview)
        #expect(property.snapshot?.events.first { $0.ruleID == rule.id }?.occurredOn == .month(year: 2025, month: 4))
    }
}

@MainActor
@Test func photoAndCaptureAdaptersPreserveTheProviderBytes() async throws {
    let opened = try await openSample("photo-ingest")
    let property = opened.property
    defer { property.stop() }
    let workspace = try ArchiveWorkspace()
    let fixture = try #require(DemoProperty.make().attachments.first { $0.kind == .AttachmentKind.photo })
    let bytes = try #require(DemoProperty.blobs[fixture.sha256])
    let source = workspace.url.appendingPathComponent(fixture.filename)
    try bytes.write(to: source)
    let photo = try PickedPhoto(copying: source)
    let captured = try PickedPhoto(captured: bytes, filename: "capture.bmp")
    try FileManager.default.removeItem(at: source)
    for file in [photo, captured] {
        try await property.attach(from: file.url, filename: file.filename, mediaType: "image/bmp", kind: .AttachmentKind.photo)
        let attachment = try #require(property.snapshot?.attachments.first {
            $0.filename == file.filename && $0.createdAt.isoText == "2026-11-01T10:00:00.000Z"
        })
        #expect(attachment.sha256 == fixture.sha256)
        let preview = try await property.documentFile(attachment)
        #expect(try Data(contentsOf: preview.url) == bytes)
    }
}

@MainActor
@Test func anEncryptedAppCopyCanBeRetriedAfterAnIncorrectPassphrase() async throws {
    let source = LibraryScreenModel(environment: try makeEnvironment(root: try temporaryRoot("encrypted-source")))
    let id = try await source.loadSample()
    let file = try await source.exportSelected(passphrase: "test property passphrase")
    #expect(try AgeFile.isEncrypted(at: file.url))
    let environment = try makeEnvironment(root: try temporaryRoot("encrypted-destination"))
    let destination = LibraryScreenModel(environment: environment)
    await destination.beginRestore(file.url)
    await destination.finishRestore(passphrase: "incorrect passphrase")
    #expect(destination.restoreError == Phrasing.message(for: AgeError.passphrase))
    #expect(destination.records.isEmpty)
    await destination.finishRestore(passphrase: "test property passphrase")
    #expect(destination.restoreError == nil)
    #expect(destination.selectedID == id)
    #expect(try environment.library.open(id).snapshot() == DemoProperty.make())
}

@MainActor
@Test func installingAndReplacingKeepWorkWithTheOriginalComponent() async throws {
    let opened = try await openSample("replace-lifecycle")
    let property = opened.property
    defer { property.stop() }
    let original = try #require(property.components.first { $0.name == "HRV filters" })
    let rule = try #require(property.transferableRules(for: original.id).first)
    let history = try #require(property.snapshot).events.filter { $0.ruleID == rule.id }
    #expect(!history.isEmpty)

    var draft = ComponentDraft(name: "Replacement filters", carryRules: true)
    draft.spaceIDs = original.spaceIDs
    draft.systemIDs = original.systemIDs
    draft.installation = PartialDateDraft(.year(2026))
    let replacementID = try await property.replace(original.id, with: draft)
    let updated = try #require(property.snapshot)
    #expect(updated.components.first { $0.id == original.id }?.status == .ComponentStatus.retired)
    #expect(updated.components.first { $0.id == original.id }?.replacedByID == replacementID)
    #expect(updated.events.filter { $0.ruleID == rule.id } == history)
    #expect(updated.maintenanceRules.first { $0.id == rule.id }?.isActive == false)
    let newRule = try #require(updated.maintenanceRules.first { $0.subject == .component(replacementID) })
    #expect(newRule.id != rule.id && newRule.isActive)
    #expect(property.ruleStatus(newRule)?.lastDone == nil)
    #expect(updated.events.first { $0.subject == .component(replacementID) }?.occurredOn == .year(2026))

    let second = try await property.addComponent(draft)
    #expect(property.snapshot?.events.first { $0.subject == .component(second) }?.kind == .EventKind.installed)
}
