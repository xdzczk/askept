import AsKeptCore
import AsKeptFilesystem
import Foundation
import GRDB
import Synchronization

public final class RecordLibrary: Sendable {
    public let root: URL
    private static let openRecords = Mutex<[String: WeakStore]>([:])

    public init(root: URL) throws {
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        self.root = root.resolvingSymlinksInPath().standardizedFileURL
    }

    public func records() throws -> [RecordSummary] {
        try Self.openRecords.withLock { cache in
            let urls = try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: [.isDirectoryKey])
            return try urls.compactMap { url in
                guard let id = EntityID(url.lastPathComponent) else { return nil }
                return try summary(id, cache: &cache)
            }.sorted { $0.id < $1.id }
        }
    }

    /// Enumerates physical record directories without opening their databases.
    public func recordIDs() throws -> [EntityID] {
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey]
        return try FileManager.default.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys))
            .compactMap { path in
                guard let id = EntityID(path.lastPathComponent),
                      let values = try? path.resourceValues(forKeys: keys),
                      values.isDirectory == true, values.isSymbolicLink == false
                else { return nil }
                return id
            }.sorted()
    }

    public func summary(_ id: EntityID) throws -> RecordSummary? {
        try Self.openRecords.withLock { try summary(id, cache: &$0) }
    }

    public func create(_ property: Property) throws -> RecordStore {
        try install(RecordSnapshot(property: property), destination: .newRecord) { _ in }
        return try open(property.id)
    }

    public func open(_ id: EntityID) throws -> RecordStore {
        try Self.openRecords.withLock { try open(id, cache: &$0) }
    }

    /// Removes one local record as a unit. A cached handle must close before
    /// the rename. Unopened records need no SQLite connection, even for deletion.
    public func delete(_ id: EntityID) throws {
        let lock = try lockLibrary()
        defer { askept_unlock_library(lock) }
        let directory = directory(for: id)
        let removed = temporaryDirectory(prefix: ".deleted-")
        try Self.openRecords.withLock { cache in
            guard try recordDatabase(in: directory) != nil else { throw StoreError.notFound }
            if let store = cache[directory.path]?.value, store.isOpen {
                try store.retire { try exchange(directory, removed, replacing: false) }
            } else {
                try exchange(directory, removed, replacing: false)
            }
            cache.removeValue(forKey: directory.path)
        }
        // The record is already removed from the library. Startup can retry this reclamation.
        do { try FileManager.default.removeItem(at: removed) } catch {}
    }

    /// Only removes reserved temporary paths at least 24 hours old. An install
    /// holds a shared lock from before staging creation through normal cleanup.
    @discardableResult
    public func removeAbandonedStaging(now: Date = Date()) throws -> Int {
        let lock = askept_lock_library(root.path, 1)
        if lock == -EWOULDBLOCK { return 0 }
        guard lock >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(-lock)) }
        defer { askept_unlock_library(lock) }

        let files = FileManager.default
        let keys: Set<URLResourceKey> = [.isDirectoryKey, .isSymbolicLinkKey, .contentModificationDateKey]
        var removed = 0
        var firstFailure: Error?
        for path in try files.contentsOfDirectory(at: root, includingPropertiesForKeys: Array(keys)) {
            let name = path.lastPathComponent
            guard let prefix = [".import-", ".deleted-"].first(where: { name.hasPrefix($0) }) else { continue }
            let suffix = String(name.dropFirst(prefix.count))
            guard let id = UUID(uuidString: suffix), id.uuidString.lowercased() == suffix.lowercased() else { continue }
            do {
                let values = try path.resourceValues(forKeys: keys)
                guard values.isDirectory == true, values.isSymbolicLink == false,
                      let modified = values.contentModificationDate,
                      now.timeIntervalSince(modified) >= 24 * 60 * 60 else { continue }
                try files.removeItem(at: path)
                removed += 1
            } catch {
                if firstFailure == nil { firstFailure = error }
            }
        }
        if let firstFailure { throw firstFailure }
        return removed
    }

    private func lockLibrary() throws -> Int32 {
        let lock = askept_lock_library(root.path, 0)
        guard lock >= 0 else { throw NSError(domain: NSPOSIXErrorDomain, code: Int(-lock)) }
        return lock
    }

    private func temporaryDirectory(prefix: String) -> URL {
        root.appendingPathComponent(prefix + UUID().uuidString, isDirectory: true)
    }

    /// The caller supplies verified blob contents, with the staged record directory as the sink.
    /// The last step is an exclusive rename or a single exchange, so failure publishes nothing.
    public func install(
        _ snapshot: RecordSnapshot,
        destination: RecordImportDestination,
        held: HeldDocuments? = nil,
        ingestBlobs: (URL) throws -> Void
    ) throws {
        try install(snapshot, destination: destination, held: held, checkpoint: nil, ingestBlobs: ingestBlobs)
    }

    func install(
        _ snapshot: RecordSnapshot,
        destination: RecordImportDestination,
        held: HeldDocuments? = nil,
        checkpoint: WriteCheckpoint?,
        ingestBlobs: (URL) throws -> Void
    ) throws {
        let lock = try lockLibrary()
        defer { askept_unlock_library(lock) }
        let files = FileManager.default
        let staging = temporaryDirectory(prefix: ".import-")
        try files.createDirectory(at: staging, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { do { try files.removeItem(at: staging) } catch {} }

        for folder in ["blobs", "backups"] {
            try files.createDirectory(at: staging.appendingPathComponent(folder, isDirectory: true), withIntermediateDirectories: false)
        }
        let stagedStore = try RecordStore(directory: staging)
        try checkpoint?.checkpoint("database")
        try stagedStore.importSnapshot(snapshot, fromArchive: true, checkpoint: checkpoint)
        try checkpoint?.checkpoint("snapshot")
        try ingestBlobs(staging)
        try checkpoint?.checkpoint("blobs")
        if let held {
            let directory = staging.appendingPathComponent("held", isDirectory: true)
            try files.createDirectory(at: directory, withIntermediateDirectories: false)
            try held.record.write(to: directory.appendingPathComponent("record.json"))
            try checkpoint?.checkpoint("held")
            try held.manifest.write(to: directory.appendingPathComponent("manifest.json"))
            try stagedStore.finalizeHeldDatabase()
        }
        let verification = try stagedStore.verify()
        guard verification.integrityOK, verification.foreignKeysOK, verification.damagedTitles.isEmpty,
              try stagedStore.snapshot() == SnapshotReader.canonical(snapshot)
        else { throw StoreError.corruptRecord("The staged record did not verify.") }

        let id = snapshot.property.id
        let target = directory(for: id)
        try stagedStore.retire {
            try Self.openRecords.withLock { cache in
                switch destination {
                case .newRecord:
                    try checkpoint?.checkpoint("replace")
                    try exchange(staging, target, replacing: false)
                case .replace(let expected):
                    guard id == expected.id, expected.mode != .newerDatabaseSchema else { throw StoreError.recordChanged }
                    let current = try open(id, cache: &cache)
                    try checkpoint?.checkpoint("replace")
                    try current.retire(expected: expected) {
                        try exchange(staging, target, replacing: true)
                    }
                    cache.removeValue(forKey: target.path)
                }
            }
        }
    }

    private func exchange(_ staged: URL, _ destination: URL, replacing: Bool) throws {
        let code = askept_atomic_rename(staged.path, destination.path, replacing ? 1 : 0)
        guard code != 0 else { return }
        if code == EEXIST { throw StoreError.recordExists }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }

    private func directory(for id: EntityID) -> URL {
        root.appendingPathComponent(id.rawValue, isDirectory: true)
    }

    private func recordDatabase(in directory: URL) throws -> URL? {
        let files = FileManager.default
        guard files.fileExists(atPath: directory.path) else { return nil }
        let folder = try directory.resourceValues(forKeys: [.isDirectoryKey, .isSymbolicLinkKey])
        guard folder.isDirectory == true, folder.isSymbolicLink == false else { return nil }
        let database = directory.appendingPathComponent("record.sqlite")
        guard files.fileExists(atPath: database.path) else { return nil }
        let file = try database.resourceValues(forKeys: [.isRegularFileKey, .isSymbolicLinkKey])
        guard file.isRegularFile == true, file.isSymbolicLink == false else { return nil }
        return database
    }

    private func open(_ id: EntityID, cache: inout [String: WeakStore]) throws -> RecordStore {
        let directory = directory(for: id)
        guard try recordDatabase(in: directory) != nil else { throw StoreError.notFound }
        let path = directory.path
        if let store = cache[path]?.value, store.isOpen {
            try store.checkSchema()
            try store.checkIdentity(id)
            return store
        }
        let store = try RecordStore(directory: directory)
        try store.checkIdentity(id)
        cache = cache.filter { $0.value.value != nil }
        cache[path] = WeakStore(store)
        return store
    }

    private func summary(_ id: EntityID, cache: inout [String: WeakStore]) throws -> RecordSummary? {
        let directory = directory(for: id)
        guard let database = try recordDatabase(in: directory) else { return nil }
        do {
            return try open(id, cache: &cache).summary()
        } catch StoreError.newerSchema {
            return readOnlySummary(at: database, id: id)
        }
    }

    private func readOnlySummary(at database: URL, id: EntityID) -> RecordSummary {
        let fallback = Instant(millisecondsSinceUnixEpoch: 0)!
        var configuration = Configuration()
        configuration.readonly = true
        do {
            let queue = try DatabaseQueue(path: database.path, configuration: configuration)
            let row = try queue.read { try Row.fetchOne($0, sql: "SELECT name, updated_at FROM property") }
            let updated: String? = row?["updated_at"]
            let name: String? = row?["name"]
            return RecordSummary(id: id, name: name ?? "Record",
                                 updatedAt: updated.flatMap(Instant.init(isoText:)) ?? fallback,
                                 mode: .newerDatabaseSchema)
        } catch {
            return RecordSummary(id: id, name: "Record", updatedAt: fallback, mode: .newerDatabaseSchema)
        }
    }
}

// Access to the weak reference is serialized by the library cache mutex.
private final class WeakStore: @unchecked Sendable {
    weak var value: RecordStore?
    init(_ value: RecordStore) { self.value = value }
}
