import AsKeptCore
@testable import AsKeptStore
import Foundation
import GRDB
import Testing

@Test func schemaFilesMatch() throws {
    let root = repositoryRoot()
    let documented = try String(
        contentsOf: root.appendingPathComponent("docs/schema/schema.sql"),
        encoding: .utf8
    )
    let packaged = try String(
        contentsOf: root.appendingPathComponent("Packages/AsKeptKit/Sources/AsKeptStore/Schema/schema.sql"),
        encoding: .utf8
    )
    #expect(documented == packaged)
}

@Test func freshDatabaseMatchesTheSchema() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("schema-match")
    let store = try library.create(sampleProperty(&ids))
    let documented = try String(
        contentsOf: repositoryRoot().appendingPathComponent("docs/schema/schema.sql"),
        encoding: .utf8
    )

    let reference = try DatabaseQueue()
    try reference.write { database in
        try database.execute(sql: documented)
    }
    let expected = try reference.read(masterObjects)
    let actual = try store.queue.read(masterObjects)
    #expect(actual == expected)

    let version = try store.queue.read(DatabaseOpener.userVersion)
    let application = try store.queue.read(DatabaseOpener.applicationID)
    let journal = try store.queue.read { database in
        try String.fetchOne(database, sql: "PRAGMA journal_mode")
    }
    #expect(version == Schema.currentVersion)
    #expect(Schema.applicationID == 0x41734B70)
    #expect(application == Schema.applicationID)
    #expect(journal == "wal")
}

@Test func newerSchemaIsRefusedAndLeftByteIdentical() throws {
    var ids = SequentialIDGenerator(start: 1)
    let library = try TestLibrary.make("schema-newer")
    let store = try library.create(sampleProperty(&ids))
    try store.queue.inDatabase { database in
        try database.execute(sql: "PRAGMA user_version = \(Schema.currentVersion + 1)")
        try database.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
    }
    let file = store.directory.appendingPathComponent("record.sqlite")
    let before = try Data(contentsOf: file)
    do {
        _ = try RecordStore(directory: store.directory)
        Issue.record("A newer schema was opened")
    } catch let error as StoreError {
        #expect(error == .newerSchema(found: Schema.currentVersion + 1, supported: Schema.currentVersion))
    }
    let after = try Data(contentsOf: file)
    #expect(after == before)
    let listed = try library.records()
    #expect(listed.map(\.needsNewerApp) == [true])
    #expect(try Data(contentsOf: file) == before)
}

@Test func failedMigrationKeepsTheDatabaseAndTheBackup() throws {
    let opened = try openDemo(named: "schema-fail")
    let before = try opened.store.snapshot()
    try opened.store.queue.inDatabase { database in
        try database.execute(sql: "PRAGMA wal_checkpoint(TRUNCATE)")
    }
    let copy = FileManager.default.temporaryDirectory
        .appendingPathComponent("askept-schema-fail-copy", isDirectory: true)
    if FileManager.default.fileExists(atPath: copy.path) {
        try FileManager.default.removeItem(at: copy)
    }
    try FileManager.default.createDirectory(at: copy, withIntermediateDirectories: true)
    let database = copy.appendingPathComponent("record.sqlite")
    try FileManager.default.copyItem(
        at: opened.store.directory.appendingPathComponent("record.sqlite"),
        to: database
    )

    do {
        try DatabaseOpener.failMigrationForTest(path: database.path)
        Issue.record("The failing migration was accepted")
    } catch {
        #expect(error is DatabaseError)
    }

    let backup = copy.appendingPathComponent("backups/record-before-v\(Schema.currentVersion + 1).sqlite")
    #expect(FileManager.default.fileExists(atPath: backup.path))
    let reopened = try RecordStore(directory: copy)
    let after = try reopened.snapshot()
    #expect(after.events == before.events)
    #expect(try reopened.queue.read(DatabaseOpener.userVersion) == Schema.currentVersion)
    let backupStore = try DatabaseQueue(path: backup.path)
    let savedEvents = try backupStore.read { database in
        try Int.fetchOne(database, sql: "SELECT COUNT(*) FROM event")
    }
    #expect(savedEvents == before.events.count)
}

@Test func backupFailurePreservesThePreviousMigrationBackup() throws {
    let library = try TestLibrary.make("backup-retry")
    var ids = SequentialIDGenerator(start: 1)
    let store = try library.create(sampleProperty(&ids))
    let database = store.directory.appendingPathComponent("record.sqlite")
    let backupDirectory = store.directory.appendingPathComponent("backups")
    let backup = backupDirectory.appendingPathComponent("record-before-v2.sqlite")
    try DatabaseOpener.backup(databasePath: database.path, queue: store.queue, fromVersion: 1)
    let original = try Data(contentsOf: backup)

    var configuration = Configuration()
    configuration.readonly = true
    configuration.prepareDatabase { try $0.execute(sql: "PRAGMA query_only = ON") }
    let cannotBackup = try DatabaseQueue(path: database.path, configuration: configuration)
    #expect(throws: DatabaseError.self) {
        try DatabaseOpener.backup(databasePath: database.path, queue: cannotBackup, fromVersion: 1)
    }
    #expect(try Data(contentsOf: backup) == original)
    #expect(try FileManager.default.contentsOfDirectory(atPath: backupDirectory.path) == [backup.lastPathComponent])
}

private func masterObjects(_ database: Database) throws -> Set<MasterObject> {
    let rows = try Row.fetchAll(
        database,
        sql: "SELECT type, name, sql FROM sqlite_master ORDER BY type, name"
    )
    var objects: Set<MasterObject> = []
    for row in rows {
        let name: String = row["name"]
        if name == "grdb_migrations" || name == "record_revision"
            || name.hasPrefix("sqlite_autoindex_grdb_migrations") || name.hasPrefix("search_index") {
            continue
        }
        let sql: String? = row["sql"]
        let type: String = row["type"]
        objects.insert(MasterObject(type: type, name: name, sql: sql))
    }
    return objects
}

private struct MasterObject: Hashable {
    var type: String
    var name: String
    var sql: String?
}
