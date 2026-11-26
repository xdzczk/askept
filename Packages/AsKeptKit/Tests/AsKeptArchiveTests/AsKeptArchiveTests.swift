@testable import AsKeptArchive
import AsKeptCore
import AsKeptFixtures
import Foundation
import Testing

@Test func theDemoArchiveRoundTrips() throws {
    let snapshot = DemoProperty.make()
    let exportedAt = Instant(isoText: "2026-11-14T12:00:00.000Z")!
    let file = try AsKeptArchive.export(snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: exportedAt)
    let read = try AsKeptArchive.read(file)
    #expect(read.fullyUnderstood)
    #expect(read.snapshot == snapshot)
    #expect(read.blobs == DemoProperty.blobs)
    #expect(read.formatVersion == "1.0")
}

@Test func writeTheGoldenArchiveWhenRequested() throws {
    guard ProcessInfo.processInfo.environment["ASKEPT_WRITE_GOLDEN"] == "1" else { return }
    let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
        .deletingLastPathComponent().deletingLastPathComponent()
    let examples = root.appendingPathComponent("spec/examples")
    try FileManager.default.createDirectory(at: examples.appendingPathComponent("forward-compat"), withIntermediateDirectories: true)
    let snapshot = DemoProperty.make()
    let exportedAt = Instant(isoText: "2026-11-14T12:00:00.000Z")!
    let file = try AsKeptArchive.export(snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: exportedAt)
    try file.write(to: examples.appendingPathComponent("demo-townhouse.askept"))
    let read = try AsKeptArchive.read(file)
    var object = try #require(JSONSerialization.jsonObject(with: read.recordJSON) as? [String: Any])
    object["jobs"] = [["id": "00000000-0000-7000-8000-000000000099", "title": "A job"]]
    let heldRecord = JSONText.data(from: object)
    var manifest = try #require(JSONSerialization.jsonObject(with: read.manifestJSON) as? [String: Any])
    manifest["format_version"] = "1.99"
    var recordInfo = manifest["record"] as? [String: Any] ?? [:]
    recordInfo["sha256"] = SHA256.hex(heldRecord)
    recordInfo["bytes"] = heldRecord.count
    manifest["record"] = recordInfo
    let held = AsKeptArchive.reexport(manifest: JSONText.data(from: manifest), record: heldRecord, blobs: read.blobs)
    try held.write(to: examples.appendingPathComponent("forward-compat/newer-minor-held.askept"))
    manifest["format_version"] = "99.0"
    let major = AsKeptArchive.reexport(manifest: JSONText.data(from: manifest), record: heldRecord, blobs: read.blobs)
    try major.write(to: examples.appendingPathComponent("forward-compat/newer-major.askept"))
    let understood = try understoodMinorArchive()
    try understood.write(to: examples.appendingPathComponent("forward-compat/newer-minor-understood.askept"))
}

@Test func keepingBothRemapsEveryIdentifierAndKeepsBlobHashes() throws {
    let snapshot = DemoProperty.make()
    var first = SequentialIDGenerator(start: 10_000)
    var second = SequentialIDGenerator(start: 20_000)
    let clone = try IdentifierRemap.clone(snapshot, generator: &first)
    let again = try IdentifierRemap.clone(snapshot, generator: &second)
    try clone.validate()
    let original = Set(identifiers(snapshot))
    let cloned = Set(identifiers(clone))
    #expect(original.isDisjoint(with: cloned))
    #expect(cloned.isDisjoint(with: Set(identifiers(again))))
    #expect(Set(clone.attachments.map(\.sha256)) == Set(snapshot.attachments.map(\.sha256)))
    #expect(cloned.count == original.count)
    let encoded = String(decoding: RecordJSONProbe.encode(clone), as: UTF8.self)
    #expect(original.allSatisfy { !encoded.contains($0.rawValue) })
    #expect(try IdentifierRemap.clone(clone, newIdentifiers: Array(original)) == snapshot)
}

@Test func aNewerMajorVersionIsRefused() throws {
    let snapshot = DemoProperty.make()
    let file = try AsKeptArchive.export(snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: Instant(isoText: "2026-11-14T12:00:00.000Z")!)
    let read = try AsKeptArchive.read(file)
    var manifest = try #require(JSONSerialization.jsonObject(with: read.manifestJSON) as? [String: Any])
    manifest["format_version"] = "99.0"
    let rewritten = try rewrite(read, manifest: manifest, record: read.recordJSON, blobs: read.blobs)
    #expect(throws: ArchiveError.newerMajor("99.0")) { try AsKeptArchive.read(rewritten) }
}

@Test func anUnknownMemberIsNotFullyUnderstood() throws {
    let snapshot = DemoProperty.make()
    var object = try #require(JSONSerialization.jsonObject(with: RecordJSONProbe.encode(snapshot)) as? [String: Any])
    var property = try #require(object["property"] as? [String: Any])
    property["future_field"] = "kept"
    object["property"] = property
    let data = JSONTextProbe.data(from: object)
    #expect(RecordJSONProbe.isFullyUnderstood(data) == false)
}

@Test func anUnknownScheduleAndEventKindStayEditable() throws {
    let file = try understoodMinorArchive()
    let opened = try AsKeptArchive.read(file)
    #expect(opened.fullyUnderstood)
    #expect(opened.formatVersion == "1.99")
    let record = String(decoding: opened.recordJSON, as: UTF8.self)
    #expect(record.contains("painted"))
    #expect(record.contains("lunar"))
    let again = try AsKeptArchive.export(snapshot: opened.snapshot, blobs: opened.blobs, exportedAt: opened.exportedAt)
    let reread = try AsKeptArchive.read(again)
    let exported = String(decoding: reread.recordJSON, as: UTF8.self)
    #expect(exported.contains("painted"))
    #expect(exported.contains("lunar"))
}

@Test func anUnknownEventKindStaysUnderstood() throws {
    var snapshot = DemoProperty.make()
    snapshot.events[0].kind = Vocabulary("painted")!
    let data = RecordJSONProbe.encode(snapshot)
    let decoded = try RecordJSONProbe.decode(data)
    #expect(decoded.events.contains { $0.kind.rawValue == "painted" })
    #expect(RecordJSONProbe.isFullyUnderstood(data))
}

private func understoodMinorArchive() throws -> Data {
    var snapshot = DemoProperty.make()
    snapshot.events[0].kind = Vocabulary("painted")!
    snapshot.maintenanceRules[0].schedule = "{\"cycle\":\"full\",\"type\":\"lunar\"}"
    let exportedAt = Instant(isoText: "2026-11-14T12:00:00.000Z")!
    let file = try AsKeptArchive.export(snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: exportedAt)
    let read = try AsKeptArchive.read(file)
    var manifest = try #require(JSONSerialization.jsonObject(with: read.manifestJSON) as? [String: Any])
    manifest["format_version"] = "1.99"
    return try rewrite(read, manifest: manifest, record: read.recordJSON, blobs: read.blobs)
}

private func identifiers(_ snapshot: RecordSnapshot) -> [EntityID] {
    var ids = [snapshot.property.id]
    ids += snapshot.spaces.map(\.id)
    ids += snapshot.systems.map(\.id)
    ids += snapshot.components.map(\.id)
    ids += snapshot.components.flatMap(\.specs).map(\.id)
    ids += snapshot.contacts.map(\.id)
    ids += snapshot.maintenanceRules.map(\.id)
    ids += snapshot.events.map(\.id)
    ids += snapshot.warranties.map(\.id)
    ids += snapshot.attachments.map(\.id)
    ids += snapshot.attachments.flatMap(\.links).map(\.id)
    return ids
}

private func rewrite(_ read: ArchiveRead, manifest: [String: Any], record: Data, blobs: [String: Data]) throws -> Data {
    var manifest = manifest
    var recordInfo = manifest["record"] as? [String: Any] ?? [:]
    recordInfo["sha256"] = SHA256.hex(record)
    recordInfo["bytes"] = record.count
    manifest["record"] = recordInfo
    let manifestData = JSONTextProbe.data(from: manifest)
    var entries = [
        StoredZipProbe.Entry(name: "mimetype", data: Data(AsKeptArchive.mimeType.utf8)),
        StoredZipProbe.Entry(name: "README.txt", data: Data(AsKeptArchive.readme.utf8)),
        StoredZipProbe.Entry(name: "manifest.json", data: manifestData),
        StoredZipProbe.Entry(name: "record.json", data: record),
    ]
    for hash in blobs.keys.sorted() {
        entries.append(StoredZipProbe.Entry(name: "blobs/sha256/\(hash.prefix(2))/\(hash)", data: blobs[hash] ?? Data()))
    }
    return StoredZipProbe.archive(entries)
}

/// Test access to internal archive pieces. The types stay internal; these wrappers are in the test module via @testable.
enum RecordJSONProbe {
    static func encode(_ snapshot: RecordSnapshot) -> Data { RecordJSON.encode(snapshot) }
    static func decode(_ data: Data) throws -> RecordSnapshot { try RecordJSON.decode(data) }
    static func isFullyUnderstood(_ data: Data) -> Bool { RecordJSON.isFullyUnderstood(data) }
}

enum JSONTextProbe {
    static func data(from value: Any) -> Data { JSONText.data(from: value) }
}

enum StoredZipProbe {
    struct Entry { var name: String; var data: Data }
    static func archive(_ entries: [Entry]) -> Data {
        StoredZip.archive(entries.map { StoredZip.Entry(name: $0.name, data: $0.data) })
    }
}
