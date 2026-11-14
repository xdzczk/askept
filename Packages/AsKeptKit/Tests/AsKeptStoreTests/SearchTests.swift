import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation
import Testing

@Test func searchFoldsDiacriticsAndIgnoresOperators() throws {
    let opened = try openDemo(named: "search")
    let pinki = try opened.store.search("pinki")
    #expect(pinki.contains { $0.title == "Brīvības nams" })
    let model = try opened.store.search("Comfo")
    #expect(model.contains { $0.kind == "component" && $0.title == "HRV unit" })
    _ = try opened.store.search("OR \" AND * ( )")
    try opened.store.rebuildSearchIndex()
    let rebuilt = try opened.store.search("pinki")
    #expect(rebuilt == pinki)
}

@Test func aHeldRecordRefusesWritesAndGivesNoMaintenanceStatus() throws {
    let opened = try openDemo(named: "held")
    let held = opened.store.directory.appendingPathComponent("held", isDirectory: true)
    try FileManager.default.createDirectory(at: held, withIntermediateDirectories: true)
    try Data("{\"property\":{}}".utf8).write(to: held.appendingPathComponent("record.json"))
    let summary = try opened.store.nowSummary(today: DemoProperty.referenceToday)
    #expect(summary.isHeld)
    #expect(summary.isAllClear == false)
    #expect(summary.needsAttention.isEmpty)
    let rule = try #require(try opened.store.snapshot().maintenanceRules.first)
    #expect(throws: StoreError.held) { try opened.store.ruleStatus(rule.id, today: DemoProperty.referenceToday) }
    #expect(throws: StoreError.held) { try opened.store.deleteEvent(try #require(opened.store.snapshot().events.first).id) }
    #expect(try opened.store.garbageCollect(now: Instant(isoText: "2026-11-01T00:00:00.000Z")!) == [])
}
