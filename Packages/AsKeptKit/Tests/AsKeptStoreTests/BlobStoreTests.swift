import AsKeptCore
import AsKeptFixtures
@testable import AsKeptStore
import Foundation
import Testing

@Test func sha256MatchesTheEmptyVector() {
    #expect(SHA256.hex(Data()) == "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
}

@Test func demoBlobHashesMatchTheirBytes() {
    for (hash, bytes) in DemoProperty.blobs {
        #expect(SHA256.hex(bytes) == hash)
    }
}

@Test func theSameBytesAreStoredOnceAndADamagedFileIsNamed() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("blobs")
    let store = try library.create(sampleProperty(&ids, name: "House"))
    let now = Instant(isoText: "2026-11-01T00:00:00.000Z")!
    let bytes = Data("invoice".utf8)
        let first = try store.attachFile(bytes: bytes, attachment: sampleAttachment(&ids, title: "Invoice", now: now), now: now)
        let second = try store.attachFile(bytes: bytes, attachment: sampleAttachment(&ids, title: "Copy", now: now), now: now)
    #expect(first.sha256 == second.sha256)
    let file = BlobStore.location(recordDirectory: store.directory, sha256: first.sha256)
    #expect(FileManager.default.fileExists(atPath: file.path))

    var flipped = bytes
    flipped[0] = flipped[0] ^ 0xFF
    try flipped.write(to: file)
    let report = try store.verify()
    #expect(report.damagedTitles.sorted() == ["Copy", "Invoice"])
    #expect(report.integrityOK)
    #expect(report.foreignKeysOK)
}

@Test func garbageCollectionKeepsReferencedAndRecentBlobs() throws {
    var ids = SequentialIDGenerator(start: 20)
    let library = try TestLibrary.make("gc")
    let store = try library.create(sampleProperty(&ids, name: "House"))
    let old = Instant(isoText: "2020-01-01T00:00:00.000Z")!
    let now = Instant(isoText: "2026-11-01T00:00:00.000Z")!
    let kept = try store.attachFile(bytes: Data("kept".utf8), attachment: sampleAttachment(&ids, title: "Kept", now: old), now: old)
    let orphan = try BlobStore.ingest(recordDirectory: store.directory, bytes: Data("orphan".utf8), now: old)
    let recent = try BlobStore.ingest(recordDirectory: store.directory, bytes: Data("recent".utf8), now: now)
    let removed = try store.garbageCollect(now: now)
    #expect(removed == [orphan.sha256])
    #expect(FileManager.default.fileExists(atPath: BlobStore.location(recordDirectory: store.directory, sha256: kept.sha256).path))
    #expect(FileManager.default.fileExists(atPath: BlobStore.location(recordDirectory: store.directory, sha256: recent.sha256).path) )
    #expect(FileManager.default.fileExists(atPath: BlobStore.location(recordDirectory: store.directory, sha256: orphan.sha256).path) == false)
}

@Test func aFailedRowLeavesNoAttachment() throws {
    var ids = SequentialIDGenerator(start: 40)
    let library = try TestLibrary.make("dangling")
    let store = try library.create(sampleProperty(&ids, name: "House"))
    let now = Instant(isoText: "2026-11-01T00:00:00.000Z")!
    let bytes = Data("loose".utf8)
    let stored = try BlobStore.ingest(recordDirectory: store.directory, bytes: bytes, now: now)
    var row = sampleAttachment(&ids, title: "Loose", now: now)
    row.sha256 = "not-a-real-hash"
    row.byteSize = 1
    #expect(throws: StoreError.self) { try store.addAttachment(row) }
    #expect(try store.snapshot().attachments.isEmpty)
    #expect(FileManager.default.fileExists(atPath: BlobStore.location(recordDirectory: store.directory, sha256: stored.sha256).path))
}

@Test func corruptExistingBlobsArePreservedAndLinkedBucketsAreNeverCollected() throws {
    let library = try TestLibrary.make("blob-integrity")
    var ids = SequentialIDGenerator(start: 500)
    let store = try library.create(sampleProperty(&ids))
    let bytes = Data("original copy".utf8)
    let old = try #require(Instant(isoText: "2020-01-01T00:00:00.000Z"))
    let blob = try BlobStore.ingest(recordDirectory: store.directory, bytes: bytes, now: old)
    let owned = BlobStore.location(recordDirectory: store.directory, sha256: blob.sha256)
    let damaged = Data("damaged original".utf8)
    try damaged.write(to: owned)
    #expect(throws: StoreError.self) {
        try BlobStore.ingest(recordDirectory: store.directory, bytes: bytes, now: fixedNow())
    }
    #expect(try Data(contentsOf: owned) == damaged)

    let files = FileManager.default
    let external = library.root.appendingPathComponent("outside-blobs")
    try files.createDirectory(at: external, withIntermediateDirectories: false)
    let bucket = owned.deletingLastPathComponent()
    let outsideBlob = external.appendingPathComponent(blob.sha256)
    try files.moveItem(at: owned, to: outsideBlob)
    try files.setAttributes([.modificationDate: Date(timeIntervalSince1970: 0)], ofItemAtPath: outsideBlob.path)
    try files.removeItem(at: bucket)
    try files.createSymbolicLink(at: bucket, withDestinationURL: external)
    #expect(try store.garbageCollect(now: fixedNow()).isEmpty)
    #expect(try Data(contentsOf: outsideBlob) == damaged)
}

private func sampleAttachment(_ ids: inout SequentialIDGenerator, title: String, now: Instant) -> AsKeptCore.Attachment {
    AsKeptCore.Attachment(
        id: ids.next(),
        sha256: "pending",
        byteSize: 0,
        mediaType: "application/pdf",
        filename: "file.pdf",
        createdAt: now,
        updatedAt: now,
        title: title
    )
}
