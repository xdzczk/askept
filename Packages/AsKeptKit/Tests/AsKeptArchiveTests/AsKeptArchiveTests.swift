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
    let held = try AsKeptArchive.reexport(manifest: JSONText.data(from: manifest), record: heldRecord, blobs: read.blobs)
    try held.write(to: examples.appendingPathComponent("forward-compat/newer-minor-held.askept"))
    manifest["format_version"] = "99.0"
    let major = try AsKeptArchive.reexport(manifest: JSONText.data(from: manifest), record: heldRecord, blobs: read.blobs)
    try major.write(to: examples.appendingPathComponent("forward-compat/newer-major.askept"))
    let understood = try understoodMinorArchive()
    try understood.write(to: examples.appendingPathComponent("forward-compat/newer-minor-understood.askept"))
}

@Test func keepingBothRemapsEveryIdentifierAndKeepsBlobHashes() throws {
    var snapshot = DemoProperty.make()
    snapshot.spaces[1].parentID = snapshot.spaces[0].id
    snapshot.systems[1].parentID = snapshot.systems[0].id
    snapshot.warranties[0].contactID = snapshot.contacts[0].id
    let newLink = try #require(EntityID("00000000-0000-7000-8000-000000009999"))
    snapshot.attachments[0].links.append(AttachmentLink(id: newLink, target: .system(snapshot.systems[0].id)))
    let subjects: [SubjectRef] = [.space(snapshot.spaces[1].id), .system(snapshot.systems[1].id), .property]
    for (index, subject) in subjects.enumerated() {
        let rule = snapshot.maintenanceRules[index].id
        snapshot.maintenanceRules[index].subject = subject
        for event in snapshot.events.indices where snapshot.events[event].ruleID == rule {
            snapshot.events[event].subject = subject
        }
    }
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
    let encoded = String(decoding: try RecordJSONProbe.encode(clone), as: UTF8.self)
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
    #expect(try RecordJSONProbe.isFullyUnderstood(data) == false)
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
    let data = try RecordJSONProbe.encode(snapshot)
    let decoded = try RecordJSONProbe.decode(data)
    #expect(decoded.events.contains { $0.kind.rawValue == "painted" })
    #expect(try RecordJSONProbe.isFullyUnderstood(data))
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

private func rewrite(_ read: ArchiveRead<Data>, manifest: [String: Any], record: Data, blobs: [String: Data]) throws -> Data {
    var manifest = manifest
    var recordInfo = manifest["record"] as? [String: Any] ?? [:]
    recordInfo["sha256"] = SHA256.hex(record)
    recordInfo["bytes"] = record.count
    manifest["record"] = recordInfo
    return try fixtureArchive(manifest: JSONTextProbe.data(from: manifest), record: record, blobs: blobs)
}

private func fixtureArchive(manifest: Data, record: Data, blobs: [String: Data]) throws -> Data {
    var entries = [
        StoredZipProbe.Entry(name: "mimetype", data: Data(AsKeptArchive.mimeType.utf8)),
        StoredZipProbe.Entry(name: "README.txt", data: Data(AsKeptArchive.readme.utf8)),
        StoredZipProbe.Entry(name: "manifest.json", data: manifest),
        StoredZipProbe.Entry(name: "record.json", data: record),
    ]
    for hash in blobs.keys.sorted() {
        entries.append(StoredZipProbe.Entry(name: "blobs/sha256/\(hash.prefix(2))/\(hash)", data: blobs[hash] ?? Data()))
    }
    return try StoredZipProbe.archive(entries)
}

/// Test access to internal archive pieces. The types stay internal; these wrappers are in the test module via @testable.
enum RecordJSONProbe {
    static func encode(_ snapshot: RecordSnapshot) throws -> Data { try RecordJSON.encode(snapshot) }
    static func decode(_ data: Data) throws -> RecordSnapshot { try RecordJSON.decode(data).snapshot }
    static func isFullyUnderstood(_ data: Data) throws -> Bool {
        try RecordJSON.decode(data).isFullyUnderstood(data)
    }
}

enum JSONTextProbe {
    static func data(from value: Any) -> Data { JSONText.data(from: value) }
}

enum StoredZipProbe {
    struct Entry { var name: String; var data: Data }
    static func archive(_ entries: [Entry]) throws -> Data {
        try StoredZip.archive(entries.map { StoredZip.Entry(name: $0.name, data: $0.data) })
    }
}

@Test(arguments: [
    "missing-blob", "altered-blob", "undeclared-blob", "declared-size", "manifest-format", "record-path",
    "path-traversal", "duplicate-entry", "duplicate-entity", "dangling-reference", "malformed-version",
    "newer-major", "invalid-export-date", "bad-mimetype-order", "missing-readme", "boolean-byte-count",
    "missing-local-zip64-sizes", "cyclic-hierarchy",
])
func malformedArchiveIsRefused(_ fault: String) throws {
    let snapshot = DemoProperty.make()
    let original = try AsKeptArchive.read(AsKeptArchive.export(
        snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: archiveTestInstant
    ))
    var manifest = try #require(try JSONSerialization.jsonObject(with: original.manifestJSON) as? [String: Any])
    var record = try #require(try JSONSerialization.jsonObject(with: original.recordJSON) as? [String: Any])
    var blobs = original.blobs
    let hash = try #require(blobs.keys.sorted().first)
    var extra: [StoredZip.Entry] = []
    var appendMime = false
    var appendReadme = true
    let expected: ArchiveError
    switch fault {
    case "missing-blob":
        blobs.removeValue(forKey: hash)
        expected = .missingBlob
    case "altered-blob":
        var bytes = try #require(blobs[hash])
        bytes[bytes.startIndex] ^= 1
        blobs[hash] = bytes
        expected = .alteredBlob
    case "undeclared-blob":
        let bytes = Data("undeclared".utf8)
        blobs[SHA256.hex(bytes)] = bytes
        expected = .unreferencedBlob
    case "declared-size", "boolean-byte-count":
        var declared = try #require(manifest["blobs"] as? [[String: Any]])
        declared[0]["bytes"] = fault == "declared-size" ? 1 as Any : true as Any
        manifest["blobs"] = declared
        expected = fault == "declared-size" ? .alteredBlob : .invalidManifest
    case "manifest-format":
        manifest["format"] = "other"
        expected = .invalidManifest
    case "record-path":
        manifest["record"] = ["path": "other.json"]
        expected = .invalidManifest
    case "path-traversal":
        extra = [StoredZip.Entry(name: "safe/path", data: Data([1]))]
        expected = .pathTraversal
    case "duplicate-entry":
        extra = [StoredZip.Entry(name: "README.txt", data: Data([1]))]
        expected = .duplicateEntry
    case "duplicate-entity":
        var spaces = try #require(record["spaces"] as? [[String: Any]])
        let first = try #require(spaces.first)
        spaces.append(first)
        record["spaces"] = spaces
        expected = .duplicateIdentifier(try #require(first["id"] as? String))
    case "dangling-reference":
        let missing = "00000000-0000-7000-8000-000000090000"
        var spaces = try #require(record["spaces"] as? [[String: Any]])
        spaces[0]["parent_id"] = missing
        record["spaces"] = spaces
        expected = .danglingReference(missing)
    case "cyclic-hierarchy":
        var spaces = try #require(record["spaces"] as? [[String: Any]])
        spaces[0]["parent_id"] = spaces[0]["id"]
        record["spaces"] = spaces
        expected = .danglingReference(snapshot.property.id.rawValue)
    case "malformed-version":
        manifest["format_version"] = "1..0"
        expected = .invalidManifest
    case "invalid-export-date":
        manifest["exported_at"] = "2026-02-29T00:00:00.000Z"
        expected = .invalidManifest
    case "bad-mimetype-order":
        appendMime = true
        expected = .unexpectedEntry
    case "missing-readme":
        appendReadme = false
        expected = .unexpectedEntry
    case "missing-local-zip64-sizes":
        expected = .unexpectedEntry
    default:
        manifest["format_version"] = "99.0"
        expected = .newerMajor("99.0")
    }
    let document = JSONText.data(from: record)
    var declaration = try #require(manifest["record"] as? [String: Any])
    declaration["sha256"] = SHA256.hex(document)
    declaration["bytes"] = document.count
    manifest["record"] = declaration
    let mime = StoredZip.Entry(name: "mimetype", data: Data(AsKeptArchive.mimeType.utf8))
    var entries = appendMime ? [] : [mime]
    if appendReadme { entries.append(StoredZip.Entry(name: "README.txt", data: Data(AsKeptArchive.readme.utf8))) }
    entries.append(StoredZip.Entry(name: "manifest.json", data: JSONText.data(from: manifest)))
    entries.append(StoredZip.Entry(name: "record.json", data: document))
    for (hash, bytes) in blobs.sorted(by: { $0.key < $1.key }) {
        entries.append(StoredZip.Entry(name: "blobs/sha256/\(hash.prefix(2))/\(hash)", data: bytes))
    }
    if appendMime { entries.append(mime) }
    entries += extra
    var damaged = try StoredZip.archive(entries)
    if fault == "path-traversal" {
        let original = Data("safe/path".utf8)
        let traversal = Data("../escape".utf8)
        while let range = damaged.range(of: original) { damaged.replaceSubrange(range, with: traversal) }
    }
    if fault == "missing-local-zip64-sizes" {
        damaged.replaceSubrange(18..<26, with: Data(repeating: 0xff, count: 8))
    }
    #expect(throws: expected) { try AsKeptArchive.read(damaged) }
    if let folder = ProcessInfo.processInfo.environment["ASKEPT_VALIDATOR_OUTPUT"] {
        let root = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try damaged.write(to: root.appendingPathComponent("reject-\(fault).askept"))
    }
}

@Test(arguments: [
    "manifest", "record", "nested", "schedule", "unknown", "escaped", "identical", "conflicting",
])
func duplicateJSONMembersAreRejectedInCopiesAndRetainedDocuments(_ fault: String) throws {
    let original = try AsKeptArchive.read(AsKeptArchive.export(
        snapshot: DemoProperty.make(), blobs: DemoProperty.blobs, exportedAt: archiveTestInstant
    ))
    var record = String(decoding: original.recordJSON, as: UTF8.self)
    switch fault {
    case "manifest": break
    case "record":
        try insertMembers(#""property": {},"#, after: "{", in: &record)
    case "nested":
        try insertMembers(#""name": "Wrong name","#, after: #""property": {"#, in: &record)
    case "schedule":
        try insertMembers(#""type": "unknown","#, after: #""schedule": {"#, in: &record)
    case "unknown":
        try insertMembers(#""future": [{"nested": {"flag": true, "flag": false}}],"#, after: "{", in: &record)
    case "escaped":
        try insertMembers(#""\u0069d": "invalid","#, after: #""property": {"#, in: &record)
    case "identical":
        try insertMembers("\"id\": \"\(original.recordID.rawValue)\",", after: #""property": {"#, in: &record)
    default:
        try insertMembers(#""future": {"value": 1, "value": 2},"#, after: "{", in: &record)
    }
    let document = Data(record.utf8)
    var manifestObject = try #require(JSONSerialization.jsonObject(with: original.manifestJSON) as? [String: Any])
    manifestObject["record"] = ["path": "record.json", "sha256": SHA256.hex(document), "bytes": document.count]
    var manifest = String(decoding: JSONText.data(from: manifestObject), as: UTF8.self)
    if fault == "manifest" {
        try insertMembers(#""format_version": "99.0","#, after: "{", in: &manifest)
    }
    let manifestBytes = Data(manifest.utf8)
    let archive = try fixtureArchive(manifest: manifestBytes, record: document, blobs: original.blobs)
    let expected: ArchiveError = fault == "manifest" ? .invalidManifest : .invalidRecord
    #expect(throws: expected) { try AsKeptArchive.read(archive) }
    #expect(throws: expected) {
        try AsKeptArchive.readRetained(manifest: manifestBytes, record: document) { _ in
            throw ArchiveError.missingBlob
        }
    }
    #expect(throws: ArchiveError.invalidRecord) {
        try AsKeptArchive.reexport(manifest: manifestBytes, record: document, blobs: original.blobs)
    }
    if let folder = ProcessInfo.processInfo.environment["ASKEPT_VALIDATOR_OUTPUT"] {
        let root = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try archive.write(to: root.appendingPathComponent("reject-duplicate-json-\(fault).askept"))
    }
}

@Test func namesInSeparateJSONObjectsCanUseTheSameDecodedSpelling() throws {
    let original = try AsKeptArchive.read(AsKeptArchive.export(
        snapshot: DemoProperty.make(), blobs: DemoProperty.blobs, exportedAt: archiveTestInstant
    ))
    var record = String(decoding: original.recordJSON, as: UTF8.self)
    try insertMembers(#""future": [{"id": 1, "escaped": "quote\" : }"}, {"\u0069d": 2}],"#, after: "{", in: &record)
    var manifest = try #require(JSONSerialization.jsonObject(with: original.manifestJSON) as? [String: Any])
    manifest["format_version"] = "1.1"
    let archive = try rewrite(original, manifest: manifest, record: Data(record.utf8), blobs: original.blobs)
    let restored = try AsKeptArchive.read(archive)
    #expect(restored.snapshot == original.snapshot)
    #expect(!restored.fullyUnderstood)
    if let folder = ProcessInfo.processInfo.environment["ASKEPT_VALIDATOR_OUTPUT"] {
        let root = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try archive.write(to: root.appendingPathComponent("swift-distinct-json-keys.askept"))
    }
}

@Test func exportCannotSilentlyCollapseDuplicateScheduleMembers() throws {
    var snapshot = DemoProperty.make()
    snapshot.maintenanceRules[0].schedule = #"{"type": "other", "\u0074ype": "interval"}"#
    #expect(throws: ArchiveError.invalidRecord) {
        try AsKeptArchive.export(snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: archiveTestInstant)
    }
}

@Test func exportCannotSilentlyCollapseEquivalentScheduleMemberNames() throws {
    var snapshot = DemoProperty.make()
    snapshot.maintenanceRules[0].schedule = #"{"type": "future", "\u00e9": 1, "e\u0301": 2}"#
    #expect(throws: ArchiveError.invalidRecord) {
        try AsKeptArchive.export(snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: archiveTestInstant)
    }
}

@Test func canonicallyEquivalentScheduleMemberNamesKeepTheOriginalArchiveHeld() throws {
    let original = try AsKeptArchive.read(AsKeptArchive.export(
        snapshot: DemoProperty.make(), blobs: DemoProperty.blobs, exportedAt: archiveTestInstant
    ))
    var record = String(decoding: original.recordJSON, as: UTF8.self)
    let schedule = try #require(record.range(of: #""schedule": {"#))
    let type = try #require(record.range(of: #""type": "interval""#, range: schedule.upperBound..<record.endIndex))
    record.replaceSubrange(type, with: #""type": "future", "\u00e9": 1, "e\u0301": 2"#)
    var manifest = try #require(JSONSerialization.jsonObject(with: original.manifestJSON) as? [String: Any])
    manifest["format_version"] = "1.1"
    let document = Data(record.utf8)
    let archive = try rewrite(original, manifest: manifest, record: document, blobs: original.blobs)
    let restored = try AsKeptArchive.read(archive)
    #expect(!restored.fullyUnderstood)
    #expect(restored.recordJSON == document)

    let workspace = try ArchiveWorkspace()
    for (hash, bytes) in restored.blobs {
        try bytes.write(to: workspace.url.appendingPathComponent(hash))
    }
    let retained = try AsKeptArchive.readRetained(manifest: restored.manifestJSON, record: document) { hash in
        workspace.url.appendingPathComponent(hash)
    }
    #expect(!retained.fullyUnderstood)
    let destination = workspace.url.appendingPathComponent("copy.askept")
    try AsKeptArchive.reexport(manifest: retained.manifestJSON, record: retained.recordJSON, to: destination) { hash in
        workspace.url.appendingPathComponent(hash)
    }
    let reopened = try AsKeptArchive.read(from: destination)
    #expect(!reopened.fullyUnderstood)
    #expect(reopened.recordJSON == document)
    #expect(reopened.manifestJSON == restored.manifestJSON)
    if let folder = ProcessInfo.processInfo.environment["ASKEPT_VALIDATOR_OUTPUT"] {
        let root = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try archive.write(to: root.appendingPathComponent("swift-canonically-equivalent-keys.askept"))
    }
}

@Test func archivesWithUnpairedSurrogateEscapesAreRejected() throws {
    let original = try AsKeptArchive.read(AsKeptArchive.export(
        snapshot: DemoProperty.make(), blobs: DemoProperty.blobs, exportedAt: archiveTestInstant
    ))
    var record = String(decoding: original.recordJSON, as: UTF8.self)
    try insertMembers(#""future": [{"value": "\uD800"}],"#, after: "{", in: &record)
    let manifest = try #require(JSONSerialization.jsonObject(with: original.manifestJSON) as? [String: Any])
    let archive = try rewrite(original, manifest: manifest, record: Data(record.utf8), blobs: original.blobs)
    #expect(throws: (any Error).self) { try AsKeptArchive.read(archive) }

    if let folder = ProcessInfo.processInfo.environment["ASKEPT_VALIDATOR_OUTPUT"] {
        let root = URL(fileURLWithPath: folder, isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        try archive.write(to: root.appendingPathComponent("reject-unpaired-json-surrogate.askept"))
    }
}

private func insertMembers(_ members: String, after anchor: String, in document: inout String) throws {
    let range = try #require(document.range(of: anchor))
    document.insert(contentsOf: members, at: range.upperBound)
}

@Test func writesArchiveFilesForTheIndependentValidator() throws {
    guard let directory = ProcessInfo.processInfo.environment["ASKEPT_VALIDATOR_OUTPUT"] else { return }
    let root = URL(fileURLWithPath: directory, isDirectory: true)
    try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    let source = DemoProperty.make()
    let file = root.appendingPathComponent("swift.askept")
    let workspace = try ArchiveWorkspace()
    for (hash, bytes) in DemoProperty.blobs { try bytes.write(to: workspace.url.appendingPathComponent(hash)) }
    try AsKeptArchive.export(snapshot: source, exportedAt: archiveTestInstant, to: file) { hash in
        workspace.url.appendingPathComponent(hash)
    }
    var generator = SequentialIDGenerator(start: 100_000)
    let clone = try IdentifierRemap.clone(source, generator: &generator)
    try AsKeptArchive.export(snapshot: clone, exportedAt: archiveTestInstant,
                             to: root.appendingPathComponent("swift-clone.askept")) { hash in
        workspace.url.appendingPathComponent(hash)
    }
}

@Test func fileExportPublishesOnlyACompletedArchiveAndPreservesExistingFiles() throws {
    let workspace = try ArchiveWorkspace()
    let output = workspace.url.appendingPathComponent("copy.askept")
    let blobs = workspace.url.appendingPathComponent("blobs", isDirectory: true)
    let files = FileManager.default
    try files.createDirectory(at: blobs, withIntermediateDirectories: false)
    for (hash, bytes) in DemoProperty.blobs {
        try bytes.write(to: blobs.appendingPathComponent(hash))
    }
    let snapshot = DemoProperty.make()
    #expect(throws: ArchiveError.missingBlob) {
        try AsKeptArchive.export(snapshot: snapshot, exportedAt: archiveTestInstant, to: output) { _ in
            throw ArchiveError.missingBlob
        }
    }
    #expect(try files.contentsOfDirectory(atPath: workspace.url.path) == ["blobs"])

    let prior = Data("prior destination".utf8)
    try prior.write(to: output)
    #expect(throws: (any Error).self) {
        try AsKeptArchive.export(snapshot: snapshot, exportedAt: archiveTestInstant, to: output) {
            blobs.appendingPathComponent($0)
        }
    }
    #expect(try Data(contentsOf: output) == prior)
    try files.removeItem(at: output)

    try AsKeptArchive.export(snapshot: snapshot, exportedAt: archiveTestInstant, to: output) {
        blobs.appendingPathComponent($0)
    }
    #expect(try AsKeptArchive.read(from: output).snapshot == snapshot)
    #expect(try files.contentsOfDirectory(atPath: workspace.url.path).sorted() == ["blobs", "copy.askept"])
}

@Test func zip64CrossesTheLegacyEntryCountBoundary() throws {
    let workspace = try ArchiveWorkspace()
    let file = workspace.url.appendingPathComponent("many.zip")
    let zip = try StoredZip(at: file, reading: false, forceZIP64: true)
    let count = Int(UInt16.max) + 1
    for index in 0..<count { try zip.add(.init(name: "file-\(index)", data: Data([42]))) }
    try zip.finish()
    let input = try StoredZip(at: file, reading: true)
    let entries = try input.members()
    #expect(entries.count == count)
    let last = try #require(entries.last)
    #expect(last.name == "file-\(count - 1)")
    #expect(try input.read(last, limit: 1) == Data([42]))
}

@Test func anEndRecordInTheCommentCannotBypassTheDirectoryLimit() throws {
    let workspace = try ArchiveWorkspace()
    let file = workspace.url.appendingPathComponent("ambiguous.zip")
    var bytes = try StoredZip.archive([.init(name: "entry", data: Data([42]))])
    let eocd = bytes.count - 22
    var fakeEnd = Data(bytes.suffix(22))
    // A second header has an oversized directory and an incorrect comment length.
    fakeEnd.replaceSubrange(12..<16, with: [0, 0, 0, 8])
    bytes.replaceSubrange(eocd + 20..<eocd + 22, with: [23, 0])
    bytes.append(fakeEnd)
    bytes.append(0)
    try bytes.write(to: file)
    let input = try FileHandle(forReadingFrom: file)
    defer { input.closeFile() }
    #expect(throws: ArchiveError.truncated) { try ZipDirectory.read(input) }
}

@Test func untrustedCopyMetadataHasStructuralAndStorageLimits() throws {
    let deep = Data((String(repeating: "[", count: 65) + "0" + String(repeating: "]", count: 65)).utf8)
    #expect(throws: ArchiveError.archiveLimit) { try JSONText.parseUTF8(deep) }
    let wide = Data(("[" + String(repeating: "0,", count: 2_000_000) + "0]").utf8)
    #expect(throws: ArchiveError.archiveLimit) { try JSONText.parseUTF8(wide) }
    let escaped = Data(#"{"x":"[[[{}\\\"]]]]"}"#.utf8)
    #expect(throws: Never.self) { _ = try JSONText.parseUTF8(escaped) }
    let workspace = try ArchiveWorkspace()
    #expect(throws: ArchiveError.archiveLimit) {
        try ArchiveWorkspace.requireSpace(for: [UInt64.max, 1], at: workspace.url)
    }
    #expect(throws: ArchiveError.insufficientStorage) {
        try ArchiveWorkspace.requireSpace(for: [UInt64(Int64.max)], at: workspace.url)
    }
}

@Test func aZip64LocatorCannotPointPastTheEndRecordMinizWouldUse() throws {
    let workspace = try ArchiveWorkspace()
    let file = workspace.url.appendingPathComponent("ambiguous-zip64.zip")
    let zip = try StoredZip(at: file, reading: false, forceZIP64: true)
    try zip.add(.init(name: "entry", data: Data([42])))
    try zip.finish()
    var bytes = try Data(contentsOf: file)
    let locator = bytes.count - 42
    let zip64End = locator - 56
    let misleadingEnd = Data(bytes[zip64End..<locator])
    // The locator points at an extensible end record. The fixed position
    // between it and the locator also contains an end record signature.
    bytes[zip64End + 4] = 100
    bytes.insert(contentsOf: misleadingEnd, at: locator)
    try bytes.write(to: file)
    let input = try FileHandle(forReadingFrom: file)
    defer { input.closeFile() }
    #expect(throws: ArchiveError.unexpectedEntry) { try ZipDirectory.read(input) }
}

@Test func zip64SizeAndOffsetBoundariesUseWideIntegers() throws {
    let limit = UInt64(UInt32.max)
    #expect(try !AsKeptArchive.needsZIP64(sizes: [limit - 2], overhead: 1, entries: 4))
    #expect(try AsKeptArchive.needsZIP64(sizes: [limit - 1], overhead: 1, entries: 4))
    #expect(try AsKeptArchive.needsZIP64(sizes: [limit / 2, limit / 2], overhead: 4, entries: 4))
    #expect(try AsKeptArchive.needsZIP64(sizes: [1], overhead: 1, entries: Int(UInt16.max)))
    #expect(throws: ArchiveError.archiveLimit) {
        try AsKeptArchive.needsZIP64(sizes: [.max], overhead: 1, entries: 4)
    }

    let workspace = try ArchiveWorkspace()
    let file = workspace.url.appendingPathComponent("synthetic.zip")
    try Data().write(to: file)
    let handle = try FileHandle(forUpdating: file)
    defer { handle.closeFile() }
    // The sparse hole represents local members whose directory begins above 4 GiB.
    let directoryOffset = limit + 40
    let directorySize = 60 as UInt64
    try handle.seek(toOffset: directoryOffset + directorySize)
    var end = Data()
    func append<T: FixedWidthInteger>(_ value: T) {
        withUnsafeBytes(of: value.littleEndian) { end.append(contentsOf: $0) }
    }
    append(UInt32(0x06064b50))
    append(UInt64(44))
    append(UInt16(45))
    append(UInt16(45))
    append(UInt32(0))
    append(UInt32(0))
    append(UInt64(1))
    append(UInt64(1))
    append(directorySize)
    append(directoryOffset)
    append(UInt32(0x07064b50))
    append(UInt32(0))
    append(directoryOffset + directorySize)
    append(UInt32(1))
    append(UInt32(0x06054b50))
    append(UInt32(0))
    append(UInt16(1))
    append(UInt16(1))
    append(UInt32(directorySize))
    append(UInt32.max)
    append(UInt16(0))
    try handle.write(contentsOf: end)
    #expect(try ZipDirectory.read(handle).offset == directoryOffset)
}

@Test func streamingRoundTripKeepsAttachmentReadsBounded() throws {
    let workspace = try ArchiveWorkspace()
    var snapshot = DemoProperty.make()
    snapshot.attachments = []
    var ids = SequentialIDGenerator(start: 50_000)
    let chunkSize = 64 * 1024
    let chunksPerBlob = 96
    let blobCount = 8
    var filenames: [String: URL] = [:]
    for index in 0..<blobCount {
        let temp = workspace.url.appendingPathComponent("blob-\(index)")
        try Data().write(to: temp)
        let output = try FileHandle(forWritingTo: temp)
        let chunk = Data(repeating: UInt8(index), count: chunkSize)
        var digest = SHA256()
        for _ in 0..<chunksPerBlob {
            try output.write(contentsOf: chunk)
            digest.update(chunk)
        }
        try output.close()
        let hash = digest.hexDigest()
        filenames[hash] = temp
        snapshot.attachments.append(Attachment(id: ids.next(), sha256: hash, byteSize: Int64(chunkSize * chunksPerBlob),
                                               mediaType: "application/octet-stream", filename: "attachment-\(index)",
                                               createdAt: archiveTestInstant, updatedAt: archiveTestInstant))
    }
    let archive = workspace.url.appendingPathComponent("large.askept")
    try AsKeptArchive.export(snapshot: snapshot, exportedAt: archiveTestInstant, to: archive) {
        try #require(filenames[$0])
    }
    let zip = try StoredZip(at: archive, reading: true)
    let members = try zip.members().filter { $0.name.hasPrefix("blobs/") }
    #expect(members.count == blobCount)
    var streamedBytes: UInt64 = 0
    for member in members {
        try zip.stream(member, limit: member.size) { data in
            #expect(data.count <= chunkSize)
            streamedBytes += UInt64(data.count)
        }
    }
    #expect(streamedBytes == blobCount * chunksPerBlob * chunkSize)
    let read = try AsKeptArchive.read(from: archive)
    #expect(read.snapshot == snapshot)
    #expect(Set(read.blobs.keys) == Set(filenames.keys))
}

private let archiveTestInstant = Instant(isoText: "2026-11-01T10:00:00.000Z")!
