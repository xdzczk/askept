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

    public func delete(_ id: EntityID) throws {
        try Self.openRecords.withLock { cache in
            let directory = directory(for: id)
            guard FileManager.default.fileExists(atPath: directory.path) else { throw StoreError.notFound }
            let store = try open(id, cache: &cache)
            try store.requireEditable()
            try store.retire {
                try FileManager.default.removeItem(at: directory)
            }
            cache.removeValue(forKey: directory.path)
        }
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
        let files = FileManager.default
        let staging = root.appendingPathComponent(".import-\(UUID().uuidString)", isDirectory: true)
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
        let code = askept_install_directory(staged.path, destination.path, replacing ? 1 : 0)
        guard code != 0 else { return }
        if code == EEXIST { throw StoreError.recordExists }
        throw NSError(domain: NSPOSIXErrorDomain, code: Int(code))
    }

    private func directory(for id: EntityID) -> URL {
        root.appendingPathComponent(id.rawValue, isDirectory: true)
    }

    private func open(_ id: EntityID, cache: inout [String: WeakStore]) throws -> RecordStore {
        let directory = directory(for: id)
        let path = directory.path
        if let store = cache[path]?.value, store.isOpen {
            try store.checkSchema()
            return store
        }
        guard FileManager.default.fileExists(atPath: directory.appendingPathComponent("record.sqlite").path)
        else { throw StoreError.notFound }
        let store = try RecordStore(directory: directory)
        cache = cache.filter { $0.value.value != nil }
        cache[path] = WeakStore(store)
        return store
    }

    private func summary(_ id: EntityID, cache: inout [String: WeakStore]) throws -> RecordSummary? {
        let directory = directory(for: id)
        let database = directory.appendingPathComponent("record.sqlite")
        guard FileManager.default.fileExists(atPath: database.path) else { return nil }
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
