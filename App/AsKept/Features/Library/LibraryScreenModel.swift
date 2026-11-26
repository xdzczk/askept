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
    private(set) var restoreStep: RestoreStep?
    private(set) var restoreError: String?
    private(set) var restoreNotice: String?
    private(set) var restoring = false
    private(set) var selectionRevision = 0
    private var started = false
    private(set) var errorMessage: String?

    init(environment: AppEnvironment) {
        self.environment = environment
    }

    func start() async {
        guard !started else { return }
        started = true
        let library = environment.library
        let now = environment.clock.now()
        do {
            let failures = try await Task.detached {
                var failures = 0
                for local in try library.records() where local.mode == .held {
                    do {
                        let store = try library.open(local.id)
                        guard let documents = try store.heldDocuments() else { continue }
                        let snapshot = try store.snapshot()
                        var blobs: [String: Data] = [:]
                        for hash in Set(snapshot.attachments.map(\.sha256)) {
                            blobs[hash] = try BlobStore.read(recordDirectory: store.directory, sha256: hash)
                        }
                        let archive = AsKeptArchive.reexport(manifest: documents.manifest, record: documents.record, blobs: blobs)
                        let incoming = try AsKeptArchive.read(archive)
                        guard incoming.fullyUnderstood else { continue }
                        try Self.install(incoming, in: library, destination: .replace(local), snapshot: incoming.snapshot, now: now)
                    } catch {
                        failures += 1
                    }
                }
                return failures
            }.value
            if failures != 0 {
                restoreNotice = "AsKept could not rebuild a held record. It can still be viewed and exported."
            }
        } catch { reportRestoreError(error) }
        await reload()
        await environment.refreshReminders()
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
            await environment.reminders.cancel(recordID: id)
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

    func beginRestore(_ url: URL) async {
        guard !restoring, restoreStep == nil else { return }
        restoring = true
        restoreError = nil
        restoreNotice = nil
        defer { restoring = false }
        do {
            let data = try await Task.detached {
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                return try Data(contentsOf: url)
            }.value
            if AgeFile.isEncrypted(data) {
                restoreStep = .passphrase(data)
            } else {
                try await inspectRestore(data)
            }
        } catch { reportRestoreError(error) }
    }

    func finishRestore(passphrase: String) async {
        guard !restoring, case .passphrase(let data) = restoreStep else { return }
        restoring = true
        restoreError = nil
        defer { restoring = false }
        do {
            try await inspectRestore(data, passphrase: passphrase)
        } catch {
            if (error as? AgeError) != .passphrase { restoreStep = nil }
            reportRestoreError(error)
        }
    }

    func resolveRestore(_ choice: RestoreChoice) async {
        guard !restoring, case .collision(let collision) = restoreStep else { return }
        if choice == .cancel {
            cancelRestore()
            return
        }
        restoring = true
        defer { restoring = false }
        do {
            switch choice {
            case .replace:
                guard collision.canReplace else { throw StoreError.recordChanged }
                try await importRecord(collision.incoming, destination: .replace(collision.local))
            case .keepBoth:
                guard collision.canKeepBoth else { throw StoreError.held }
                let incoming = collision.incoming
                let ids = environment.identifiers.take(IdentifierRemap.count(in: incoming.snapshot))
                let clone = try IdentifierRemap.clone(incoming.snapshot, newIdentifiers: ids)
                try await importRecord(incoming, destination: .newRecord, clone: clone)
            case .cancel:
                break
            }
        } catch {
            restoreStep = nil
            reportRestoreError(error)
        }
    }

    func cancelRestore() {
        guard !restoring else { return }
        restoreStep = nil
        restoreError = nil
    }

    func clearRestoreMessage() {
        restoreError = nil
        restoreNotice = nil
    }

    func reportRestoreError(_ error: Error) {
        restoreError = Phrasing.message(for: error)
    }

    private func inspectRestore(_ data: Data, passphrase: String? = nil) async throws {
        let library = environment.library
        let (incoming, local) = try await Task.detached {
            let plain = try passphrase.map { try AgeFile.decrypt(data, passphrase: $0) } ?? data
            let incoming = try AsKeptArchive.read(plain)
            return (incoming, try library.summary(incoming.recordID))
        }.value
        if let local {
            restoreStep = .collision(RestoreCollision(incoming: incoming, local: local))
        } else {
            restoreStep = nil
            try await importRecord(incoming, destination: .newRecord)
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
        _ incoming: ArchiveRead,
        destination: RecordImportDestination,
        clone: RecordSnapshot? = nil
    ) async throws {
        let library = environment.library
        let now = environment.clock.now()
        let snapshot = clone ?? incoming.snapshot
        try await Task.detached {
            try Self.install(incoming, in: library, destination: destination, snapshot: snapshot, now: now)
        }.value
        if !incoming.fullyUnderstood {
            await environment.reminders.cancel(recordID: snapshot.property.id)
        }
        restoreStep = nil
        await reload()
        selectedID = snapshot.property.id
        selectionRevision += 1
        if incoming.fullyUnderstood {
            await environment.refreshReminders()
        } else {
            restoreNotice = "This record is held read-only. This device will give no maintenance guidance or reminders for it until AsKept is updated."
        }
    }

    private nonisolated static func install(
        _ incoming: ArchiveRead, in library: RecordLibrary, destination: RecordImportDestination,
        snapshot: RecordSnapshot, now: Instant
    ) throws {
        let held = incoming.fullyUnderstood ? nil : HeldDocuments(record: incoming.recordJSON, manifest: incoming.manifestJSON)
        try library.install(snapshot, destination: destination, held: held) { directory in
            for bytes in incoming.blobs.values {
                _ = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: now)
            }
        }
    }

    var selectedNeedsNewerApp: Bool {
        guard let selectedID else { return false }
        return records.first { $0.id == selectedID }?.needsNewerApp == true
    }
}
