import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation
import GRDB
import Testing

@Test func theDemoPropertyRoundTrips() throws {
    let opened = try openDemo(named: "demo-round-trip")
    let loaded = try opened.store.snapshot()
    #expect(loaded == opened.snapshot)
    #expect(loaded.spaces.count == 8)
    #expect(loaded.systems.count == 7)
    #expect(loaded.components.count == 18)
    #expect(loaded.maintenanceRules.count == 12)
    #expect(loaded.attachments.count == 10)
    #expect(loaded.property.name == "Brīvības nams")
    let violations = try opened.store.queue.read { database in
        try Row.fetchAll(database, sql: "PRAGMA foreign_key_check")
    }
    #expect(violations.isEmpty)
    let shared = try #require(loaded.attachments.first { $0.title == "Siltums service visit" })
    #expect(shared.links.count == 3)
    let outdoor = try #require(loaded.components.first { $0.name == "Outdoor water line" })
    #expect(outdoor.spaceIDs.count == 2)
    #expect(outdoor.systemIDs.count == 2)
}

@Test func theDemoNowSummaryOnTheReferenceDay() throws {
    let opened = try openDemo(named: "demo-now")
    let summary = try opened.store.nowSummary(today: DemoProperty.referenceToday)
    #expect(summary.isHeld == false)
    #expect(summary.hasUnsupportedRule == false)
    #expect(summary.isAllClear == false)
    #expect(summary.needsAttention.map(\.title) == ["Test smoke detectors", "Winterize outdoor water"])
    #expect(summary.needsAttention.map(\.phase) == [.overdue, .due])
    #expect(summary.comingUp.map(\.title) == ["Replace HRV filters", "Service air conditioner"])
    #expect(summary.comingUp.map(\.phase) == [.dueSoon, .upcoming])
    #expect(summary.expiringWarranties.map(\.title) == ["Bosch"])
    #expect(summary.expiringWarranties.map(\.endsOn.isoText) == ["2026-12-15"])

    let winter = try #require(opened.snapshot.maintenanceRules.first { $0.title == "Winterize outdoor water" })
    let status = try opened.store.ruleStatus(winter.id, today: DemoProperty.referenceToday)
    #expect(status.currentOccurrenceIsDone == false)
    #expect(status.lastDone?.isoText == "2024-10-20")
    #expect(status.pending?.opens.isoText == "2026-10-01")
    #expect(status.pending?.closes.isoText == "2026-11-15")
}

@Test func anInactiveRuleIsLeftOutOfNow() throws {
    let opened = try openDemo(named: "demo-inactive")
    var rule = try #require(try opened.store.snapshot().maintenanceRules.first { $0.title == "Test smoke detectors" })
    rule.isActive = false
    try opened.store.updateRule(rule)
    let summary = try opened.store.nowSummary(today: DemoProperty.referenceToday)
    #expect(summary.needsAttention.map(\.title) == ["Winterize outdoor water"])
}

@Test func openingTheFrozenDatabaseDoesNotChangeItsEvents() throws {
    let fixture = repositoryRoot()
        .appendingPathComponent("Packages/AsKeptKit/Tests/AsKeptStoreTests/Fixtures/db/v1.sqlite")
    let copy = FileManager.default.temporaryDirectory
        .appendingPathComponent("askept-frozen-v1", isDirectory: true)
    if FileManager.default.fileExists(atPath: copy.path) {
        try FileManager.default.removeItem(at: copy)
    }
    try FileManager.default.createDirectory(at: copy.appendingPathComponent("backups"), withIntermediateDirectories: true)
    try FileManager.default.createDirectory(at: copy.appendingPathComponent("blobs"), withIntermediateDirectories: true)
    try FileManager.default.copyItem(at: fixture, to: copy.appendingPathComponent("record.sqlite"))
    let before = try Data(contentsOf: fixture)
    let store = try RecordStore(directory: copy)
    let snapshot = try store.snapshot()
    #expect(snapshot.events == DemoProperty.make().events)
    #expect(try store.queue.read(DatabaseOpener.userVersion) == Schema.currentVersion)
    let backups = try FileManager.default.contentsOfDirectory(at: copy.appendingPathComponent("backups"), includingPropertiesForKeys: nil)
    #expect(backups.contains { $0.lastPathComponent == "record-before-v2.sqlite" })
    #expect(try Data(contentsOf: fixture) == before)
}

@Test func writeTheFrozenDatabaseWhenRequested() throws {
    guard ProcessInfo.processInfo.environment["ASKEPT_WRITE_V1"] == "1" else { return }
    let opened = try openDemo(named: "write-v1")
    try opened.store.queue.inDatabase { database in
        try database.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
    }
    let destination = repositoryRoot()
        .appendingPathComponent("Packages/AsKeptKit/Tests/AsKeptStoreTests/Fixtures/db/v1.sqlite")
    try FileManager.default.createDirectory(
        at: destination.deletingLastPathComponent(),
        withIntermediateDirectories: true
    )
    if FileManager.default.fileExists(atPath: destination.path) {
        try FileManager.default.removeItem(at: destination)
    }
    let source = opened.store.directory.appendingPathComponent("record.sqlite").path
    try opened.store.queue.inDatabase { database in
        try database.execute(sql: "VACUUM INTO ?", arguments: [destination.path])
    }
    _ = source
}
