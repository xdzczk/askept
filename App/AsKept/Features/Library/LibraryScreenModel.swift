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
    private(set) var isOpeningLibrary = true
    private(set) var libraryReadError: String?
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
            _ = try await Task.detached { try library.removeAbandonedStaging() }.value
        } catch {
            Diagnostics.failure("clear abandoned staging", error)
            restoreNotice = String(localized: "AsKept could not clear some abandoned local files.")
        }
        do {
            let failures = try await Task.detached {
                var failures = 0
                for local in try library.records() where local.mode == .held {
                    do {
                        let store = try library.open(local.id)
                        let incoming = try store.withCopySource { _, documents, blob in
                            guard let documents else { throw StoreError.held }
                            return try AsKeptArchive.readRetained(manifest: documents.manifest, record: documents.record, blob: blob)
                        }
                        guard incoming.fullyUnderstood else { continue }
                        try Self.install(incoming, in: library, destination: .liftHold(local), snapshot: incoming.snapshot, now: now)
                    } catch {
                        Diagnostics.failure("rebuild held record", error)
                        failures += 1
                    }
                }
                return failures
            }.value
            if failures != 0 {
                restoreNotice = String(localized: "AsKept could not rebuild a held record. It can still be viewed and exported.")
            }
        } catch { reportRestoreError(error) }
        #if DEBUG
        if ProcessInfo.processInfo.arguments.contains("--test-held-record") {
            await loadHeldTestRecord()
        }
        if ProcessInfo.processInfo.arguments.contains("--test-unavailable-record") {
            await loadUnavailableTestRecord()
        }
        #endif
        await reload()
        isOpeningLibrary = false
        await environment.refreshReminders()
        await collectOldBlobs(now: now)
    }

    private func collectOldBlobs(now: Instant, defaults: UserDefaults = .standard) async {
        let key = "askept.lastCleanup"
        let milliseconds = now.millisecondsSinceUnixEpoch
        if let previous = Int64(defaults.string(forKey: key) ?? ""),
           milliseconds >= previous && milliseconds - previous < 7 * 86_400_000 { return }
        let editable = records.filter { $0.mode == .editable }.map(\.id)
        guard !editable.isEmpty else { return }
        let library = environment.library
        do {
            try await Task.detached {
                for id in editable { _ = try library.open(id).garbageCollect(now: now) }
            }.value
            defaults.set(String(milliseconds), forKey: key)
        } catch {
            Diagnostics.failure("collect unused files", error)
            if restoreNotice == nil && restoreError == nil {
                restoreNotice = String(localized: "AsKept could not clean up some unused file data.")
            }
        }
    }

    #if DEBUG
    private func loadUnavailableTestRecord() async {
        do {
            let damaged = Self.unavailableTestID
            let folder = environment.library.root.appendingPathComponent(damaged.rawValue)
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: false)
            try Data("Test fixture: damaged database".utf8).write(to: folder.appendingPathComponent("record.sqlite"))
            _ = try await loadSample()
        } catch { reportRestoreError(error) }
    }

    private static let unavailableTestID = EntityID("00000000-0000-4000-8000-000000000001")!

    private func loadHeldTestRecord() async {
        do {
            let snapshot = DemoProperty.make()
            let now = environment.clock.now()
            let library = environment.library
            try await Task.detached {
                guard try library.summary(snapshot.property.id) == nil else { return }
                let source = try AsKeptArchive.read(
                    AsKeptArchive.export(snapshot: snapshot, blobs: DemoProperty.blobs, exportedAt: now)
                )
                guard var document = try JSONSerialization.jsonObject(with: source.recordJSON) as? [String: Any],
                      var manifest = try JSONSerialization.jsonObject(with: source.manifestJSON) as? [String: Any] else {
                    throw ArchiveError.invalidManifest
                }
                document["future_collection"] = []
                let record = try JSONSerialization.data(withJSONObject: document, options: [.sortedKeys])
                manifest["record"] = ["path": "record.json", "sha256": SHA256.hex(record), "bytes": record.count]
                let held = HeldDocuments(record: record, manifest: try JSONSerialization.data(withJSONObject: manifest))
                try library.install(snapshot, destination: .newRecord, held: held) { directory in
                    for bytes in source.blobs.values {
                        _ = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: now)
                    }
                }
            }.value
        } catch { reportRestoreError(error) }
    }
    #endif

    func reload() async {
        let library = environment.library
        do {
            let loaded = try await Task.detached { try library.records() }.value
            libraryReadError = nil
            records = loaded.sorted { lhs, rhs in
                if lhs.updatedAt != rhs.updatedAt { return lhs.updatedAt > rhs.updatedAt }
                return lhs.id < rhs.id
            }
            if let selectedID, records.contains(where: { $0.id == selectedID }) {
                return
            }
            selectedID = records.first(where: \.canOpen)?.id ?? records.first?.id
        } catch {
            libraryReadError = Phrasing.report(for: error, fallback: String(localized: "AsKept could not read its local property library."))
        }
    }

    func retryAccess() async {
        await reload()
        selectionRevision += 1
        await environment.refreshReminders()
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
            errorMessage = Phrasing.report(for: error)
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
                let now = Instant(isoText: "2026-11-01T10:00:00.000Z")!
                try library.install(snapshot, destination: .newRecord) { directory in
                    for bytes in DemoProperty.blobs.values {
                        _ = try BlobStore.ingest(recordDirectory: directory, bytes: bytes, now: now)
                    }
                }
            }.value
            await reload()
            selectedID = snapshot.property.id
            errorMessage = nil
            return snapshot.property.id
        } catch {
            errorMessage = Phrasing.report(for: error)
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
            errorMessage = Phrasing.report(for: error)
            throw error
        }
    }

    func openSelected() async throws -> RecordStore? {
        guard let selectedID else { return nil }
        guard selectedRecord?.canOpen != false else {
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
            let entry = try await Task.detached {
                let workspace = try ArchiveWorkspace()
                let copy = workspace.url.appendingPathComponent("incoming.askept")
                let accessed = url.startAccessingSecurityScopedResource()
                defer { if accessed { url.stopAccessingSecurityScopedResource() } }
                let values = try url.resourceValues(forKeys: [.isRegularFileKey, .fileSizeKey])
                guard url.isFileURL, values.isRegularFile == true else {
                    throw ArchiveError.unexpectedEntry
                }
                if let size = values.fileSize, size >= 0 {
                    try ArchiveWorkspace.requireSpace(for: [UInt64(size)], at: workspace.url)
                }
                try FileManager.default.copyItem(at: url, to: copy)
                return ImportFile(url: copy, workspace: workspace)
            }.value
            if try AgeFile.isEncrypted(at: entry.url) {
                restoreStep = .passphrase(entry)
            } else {
                try await inspectRestore(entry)
            }
        } catch { reportRestoreError(error) }
    }

    func finishRestore(passphrase: String) async {
        guard !restoring, case .passphrase(let file) = restoreStep else { return }
        restoring = true
        restoreError = nil
        defer { restoring = false }
        do {
            try await inspectRestore(file, passphrase: passphrase)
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
        restoreError = nil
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
        } catch StoreError.recordChanged {
            let library = environment.library
            do {
                let current = try await Task.detached { try library.summary(collision.incoming.recordID) }.value
                if let current {
                    restoreStep = .collision(RestoreCollision(incoming: collision.incoming, local: current))
                    restoreError = String(localized: "The local record changed. Review it before choosing Replace again.")
                } else {
                    restoreStep = nil
                    reportRestoreError(StoreError.recordChanged)
                }
            } catch {
                restoreStep = nil
                reportRestoreError(error)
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
        let failure = error as NSError
        guard failure.domain != NSCocoaErrorDomain || failure.code != NSUserCancelledError else { return }
        restoreError = Phrasing.report(for: error, fallback: String(localized: "AsKept could not open this copy. Check that the file is available and there is enough storage on this device."))
    }

    private func inspectRestore(_ file: ImportFile, passphrase: String? = nil) async throws {
        let library = environment.library
        let (incoming, local) = try await Task.detached {
            let input: URL
            if let passphrase {
                let decrypted = file.workspace.url.appendingPathComponent("plaintext.askept")
                try AgeFile.decrypt(from: file.url, to: decrypted, passphrase: passphrase)
                input = decrypted
            } else {
                input = file.url
            }
            let incoming = try AsKeptArchive.read(from: input)
            return (incoming, try library.summary(incoming.recordID))
        }.value
        if let local {
            restoreStep = .collision(RestoreCollision(incoming: incoming, local: local))
        } else {
            restoreStep = nil
            try await importRecord(incoming, destination: .newRecord)
        }
    }

    func exportSelected(passphrase: String?) async throws -> ExportFile {
        guard let selectedID else { throw StoreError.notFound }
        let library = environment.library
        let now = environment.clock.now()
        return try await Task.detached {
            let workspace = try ArchiveWorkspace()
            let store = try library.open(selectedID)
            let filename = try RecordDocument.filename(for: store.snapshot().property.name)
            let destination = workspace.url.appendingPathComponent(filename)
            let plain = passphrase == nil ? destination : workspace.url.appendingPathComponent("plaintext.zip")
            try store.withCopySource { snapshot, held, blob in
                if let held {
                    try AsKeptArchive.reexport(manifest: held.manifest, record: held.record, to: plain, blob: blob)
                } else {
                    try AsKeptArchive.export(snapshot: snapshot, exportedAt: now, to: plain, blob: blob)
                }
            }
            if let passphrase {
                var randomness = SystemRandomness()
                try AgeFile.encrypt(from: plain, to: destination, passphrase: passphrase, randomness: &randomness)
                try FileManager.default.removeItem(at: plain)
            }
            return ExportFile(recordID: selectedID, url: destination, workspace: workspace)
        }.value
    }

    private func importRecord(
        _ incoming: ArchiveRead<URL>,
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
            restoreNotice = String(localized: "This record is held read-only. This device will give no maintenance guidance or reminders for it until AsKept is updated.")
        }
    }

    private nonisolated static func install(
        _ incoming: ArchiveRead<URL>, in library: RecordLibrary, destination: RecordImportDestination,
        snapshot: RecordSnapshot, now: Instant
    ) throws {
        let held = incoming.fullyUnderstood ? nil : HeldDocuments(record: incoming.recordJSON, manifest: incoming.manifestJSON)
        var sizesByHash: [String: UInt64] = [:]
        for attachment in snapshot.attachments {
            guard let bytes = UInt64(exactly: attachment.byteSize) else { throw ArchiveError.alteredBlob }
            sizesByHash[attachment.sha256] = bytes
        }
        try ArchiveWorkspace.requireSpace(for: sizesByHash.values, at: library.root)
        try library.install(snapshot, destination: destination, held: held) { directory in
            for (hash, source) in incoming.blobs {
                let stored = try BlobStore.ingest(recordDirectory: directory, source: source, now: now)
                guard hash == stored.sha256 else { throw ArchiveError.alteredBlob }
            }
        }
    }

    var selectedRecord: RecordSummary? { records.first { $0.id == selectedID } }
    var selectedNeedsNewerApp: Bool { selectedRecord?.needsNewerApp == true }
}
