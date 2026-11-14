import AsKeptArchive
import AsKeptCore
import AsKeptFixtures
import AsKeptStore
import Foundation
import Observation

@MainActor
@Observable
final class LibraryScreenModel {
    private let environment: AppEnvironment
    private(set) var records: [RecordSummary] = []
    var selectedID: EntityID?
    var passphrasePrompt: PassphrasePrompt?
    private(set) var errorMessage: String?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func reload() async {
        let library = environment.library
        do {
            let loaded = try await Task.detached { try library.records() }.value
            records = loaded.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                return lhs.id < rhs.id
            }
            if let selectedID, records.contains(where: { $0.id == selectedID }) {
                return
            }
            selectedID = records.first { $0.needsNewerApp == false }?.id
        } catch {
            errorMessage = Phrasing.message(for: error)
        }
    }

    func create(_ draft: PropertyDraft) async throws -> EntityID {
        let property = try draft.make(id: environment.identifiers.next(), now: environment.clock.now())
        let library = environment.library
        do {
            _ = try await Task.detached { try library.create(property) }.value
            await reload()
            selectedID = property.id
            errorMessage = nil
            return property.id
        } catch {
            errorMessage = Phrasing.message(for: error)
            throw error
        }
    }

    func loadSample() async throws -> EntityID {
        let snapshot = DemoProperty.make()
        let library = environment.library
        do {
            _ = try await Task.detached {
                if (try library.records()).contains(where: { $0.id == snapshot.property.id }) {
                    return
                }
                let store = try library.create(snapshot.property)
                try store.importSnapshot(snapshot)
                let now = Instant(isoText: "2026-11-01T10:00:00.000Z")!
                for bytes in DemoProperty.blobs.values {
                    _ = try BlobStore.ingest(recordDirectory: store.directory, bytes: bytes, now: now)
                }
            }.value
            await reload()
            selectedID = snapshot.property.id
            errorMessage = nil
            return snapshot.property.id
        } catch {
            errorMessage = Phrasing.message(for: error)
            throw error
        }
    }

    func delete(_ id: EntityID) async throws {
        let library = environment.library
        do {
            try await Task.detached { try library.delete(id) }.value
            if selectedID == id { selectedID = nil }
            await reload()
        } catch {
            errorMessage = Phrasing.message(for: error)
            throw error
        }
    }

    func openSelected() async throws -> RecordStore? {
        guard let selectedID else { return nil }
        guard records.first(where: { $0.id == selectedID })?.needsNewerApp != true else {
            return nil
        }
        let library = environment.library
        return try await Task.detached { try library.open(selectedID) }.value
    }

    /// A copy. An age-wrapped file needs a passphrase, which is not stored. Keeping both clones every identifier; a file this version does not fully understand cannot be cloned.
    func restore(data: Data, keepBoth: Bool, passphrase: String? = nil) async throws -> EntityID? {
        let plain: Data
        if AgeFile.isEncrypted(data) {
            guard let passphrase, passphrase.isEmpty == false else {
                passphrasePrompt = PassphrasePrompt(data: data, keepBoth: keepBoth)
                return nil
            }
            plain = try AgeFile.decrypt(data, passphrase: passphrase)
        } else {
            plain = data
        }
        let read = try AsKeptArchive.read(plain)
        let exists = records.contains { $0.id == read.recordID }
        if exists && keepBoth {
            guard read.fullyUnderstood else { throw StoreError.held }
            let identifiers = environment.identifiers.take(IdentifierRemap.count(in: read.snapshot))
            let clone = try IdentifierRemap.clone(read.snapshot, newIdentifiers: identifiers)
            return try await importRecord(clone, blobs: read.blobs, heldRecord: nil, heldManifest: nil)
        }
        if exists {
            try await delete(read.recordID)
        }
        let heldRecord = read.fullyUnderstood ? nil : read.recordJSON
        let heldManifest = read.fullyUnderstood ? nil : read.manifestJSON
        return try await importRecord(read.snapshot, blobs: read.blobs, heldRecord: heldRecord, heldManifest: heldManifest)
    }

    func finishRestore(passphrase: String) async {
        guard let prompt = passphrasePrompt else { return }
        do {
            _ = try await restore(data: prompt.data, keepBoth: prompt.keepBoth, passphrase: passphrase)
            passphrasePrompt = nil
            errorMessage = nil
        } catch {
            errorMessage = Phrasing.message(for: error)
        }
    }

    func exportSelected(passphrase: String?) async throws -> Data {
        guard let selectedID else { throw StoreError.notFound }
        let library = environment.library
        let now = environment.clock.now()
        let plain = try await Task.detached {
            let store = try library.open(selectedID)
            if store.isHeld {
                let record = try Data(contentsOf: store.directory.appendingPathComponent("held/record.json"))
                let manifest = try Data(contentsOf: store.directory.appendingPathComponent("held/manifest.json"))
                let snapshot = try store.snapshot()
                var blobs: [String: Data] = [:]
                for hash in Set(snapshot.attachments.map(\.sha256)) {
                    blobs[hash] = try BlobStore.read(recordDirectory: store.directory, sha256: hash)
                }
                return AsKeptArchive.reexport(manifest: manifest, record: record, blobs: blobs)
            }
            let snapshot = try store.snapshot()
            var blobs: [String: Data] = [:]
            for hash in Set(snapshot.attachments.map(\.sha256)) {
                blobs[hash] = try BlobStore.read(recordDirectory: store.directory, sha256: hash)
            }
            return try AsKeptArchive.export(snapshot: snapshot, blobs: blobs, exportedAt: now)
        }.value
        guard let passphrase else { return plain }
        return try await Task.detached {
            var randomness = SystemRandomness()
            return try AgeFile.encrypt(plain, passphrase: passphrase, randomness: &randomness)
        }.value
    }

    private func importRecord(
        _ snapshot: RecordSnapshot,
        blobs: [String: Data],
        heldRecord: Data?,
        heldManifest: Data?
    ) async throws -> EntityID {
        let library = environment.library
        let now = environment.clock.now()
        let id = snapshot.property.id
        _ = try await Task.detached {
            let store = try library.create(snapshot.property)
            try store.importSnapshot(snapshot)
            for (hash, bytes) in blobs {
                _ = try BlobStore.ingest(recordDirectory: store.directory, bytes: bytes, now: now)
            }
            if let heldRecord, let heldManifest {
                let held = store.directory.appendingPathComponent("held", isDirectory: true)
                try FileManager.default.createDirectory(at: held, withIntermediateDirectories: true)
                try heldRecord.write(to: held.appendingPathComponent("record.json"))
                try heldManifest.write(to: held.appendingPathComponent("manifest.json"))
            }
        }.value
        await reload()
        selectedID = id
        return id
    }

    var selectedNeedsNewerApp: Bool {
        guard let selectedID else { return false }
        return records.first { $0.id == selectedID }?.needsNewerApp == true
    }
}
