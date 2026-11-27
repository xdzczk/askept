import Foundation
import GRDB

enum Schema {
    static let currentVersion = 4
    /// "AsKp"
    static let applicationID = 0x41734B70

    static func sql() throws -> String {
        guard let url = Bundle.module.url(forResource: "schema", withExtension: "sql") else {
            throw StoreError.missingSchema
        }
        return try String(contentsOf: url, encoding: .utf8)
    }

    static func migrator(failingMigration: String? = nil) throws -> DatabaseMigrator {
        var migrator = DatabaseMigrator()
        migrator.eraseDatabaseOnSchemaChange = false
        let script = try sql()
        migrator.registerMigration("v1") { database in
            try database.execute(sql: script)
            try database.execute(sql: "PRAGMA application_id = \(applicationID)")
            try database.execute(sql: "PRAGMA user_version = 1")
        }
        migrator.registerMigration("v2") { database in
            try database.execute(sql: """
            CREATE VIRTUAL TABLE search_index USING fts5(
              entity_id UNINDEXED,
              kind UNINDEXED,
              body,
              tokenize = 'unicode61 remove_diacritics 2'
            );
            """)
            try database.execute(sql: "PRAGMA user_version = 2")
        }
        // The derived index also covers contractor website and address. Older v1 records
        // need this backfill even if they have never been written since v2 was introduced.
        migrator.registerMigration("v3") { database in
            if try Bool.fetchOne(database, sql: "SELECT EXISTS (SELECT 1 FROM property)") == true {
                try SearchIndex.rebuild(database, from: SnapshotReader.read(database))
            }
            try database.execute(sql: "PRAGMA user_version = 3")
        }
        migrator.registerMigration("v4") { database in
            try database.execute(sql: """
                CREATE TABLE record_revision (
                    singleton INTEGER PRIMARY KEY CHECK (singleton = 1),
                    token TEXT NOT NULL
                );
                INSERT INTO record_revision VALUES (1, lower(hex(randomblob(16))));
                PRAGMA user_version = 4;
                """)
        }
        if let failingMigration {
            migrator.registerMigration("failure-test") { database in
                try database.execute(sql: failingMigration)
            }
        }
        return migrator
    }

    static func advanceRevision(_ database: Database) throws {
        try database.execute(sql: "UPDATE record_revision SET token = lower(hex(randomblob(16))) WHERE singleton = 1")
        guard database.changesCount == 1 else { throw StoreError.corruptRecord("record revision") }
    }
}

enum DatabaseOpener {
    /// Check the existing database without taking a writable connection or migrating it.
    static func inspect(path: String, id: String) throws {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        try queue.read { database in
            guard try applicationID(database) == Schema.applicationID else {
                throw StoreError.unavailable(.unreadable)
            }
            let version = try userVersion(database)
            if version > Schema.currentVersion {
                throw StoreError.newerSchema(found: version, supported: Schema.currentVersion)
            }
            let storedID = try String.fetchOne(database, sql: "SELECT id FROM property")
            guard let storedID else { throw StoreError.unavailable(.unreadable) }
            guard storedID == id else { throw StoreError.unavailable(.identityMismatch) }
            if version == Schema.currentVersion {
                guard let token = try String.fetchOne(database, sql: "SELECT token FROM record_revision WHERE singleton = 1"),
                      token.utf8.count == 32 else { throw StoreError.unavailable(.unreadable) }
            }
            guard try String.fetchOne(database, sql: "PRAGMA quick_check(1)") == "ok",
                  try Row.fetchOne(database, sql: "PRAGMA foreign_key_check") == nil else {
                throw StoreError.unavailable(.unreadable)
            }
            try SnapshotReader.read(database).validate()
        }
    }

    static func open(path: String, readOnly: Bool = false) throws -> DatabaseQueue {
        if FileManager.default.fileExists(atPath: path) {
            let version = try readOnlyVersion(path: path)
            if version > Schema.currentVersion {
                throw StoreError.newerSchema(found: version, supported: Schema.currentVersion)
            }
        }
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        if readOnly {
            configuration.readonly = true
            return try DatabaseQueue(path: path, configuration: configuration)
        }
        configuration.prepareDatabase { database in
            try database.execute(sql: "PRAGMA journal_mode = WAL")
        }
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        let version = try queue.read(userVersion)
        if version > Schema.currentVersion {
            throw StoreError.newerSchema(found: version, supported: Schema.currentVersion)
        }
        if version > 0, version < Schema.currentVersion {
            try backup(databasePath: path, queue: queue, fromVersion: version)
        }
        try Schema.migrator().migrate(queue)
        return queue
    }

    /// Copies the database, then runs a migration that fails. The copy remains and the database rolls back.
    static func failMigrationForTest(path: String) throws {
        var configuration = Configuration()
        configuration.foreignKeysEnabled = true
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        let version = try queue.read(userVersion)
        try backup(databasePath: path, queue: queue, fromVersion: version)
        try Schema.migrator(failingMigration: "SELECT * FROM table_that_does_not_exist").migrate(queue)
    }

    static func userVersion(_ database: Database) throws -> Int {
        let row = try Row.fetchOne(database, sql: "PRAGMA user_version")
        return row?["user_version"] as Int? ?? 0
    }

    static func applicationID(_ database: Database) throws -> Int {
        let row = try Row.fetchOne(database, sql: "PRAGMA application_id")
        return row?["application_id"] as Int? ?? 0
    }

    private static func readOnlyVersion(path: String) throws -> Int {
        var configuration = Configuration()
        configuration.readonly = true
        let queue = try DatabaseQueue(path: path, configuration: configuration)
        return try queue.read(userVersion)
    }

    static func backup(databasePath: String, queue: DatabaseQueue, fromVersion: Int) throws {
        let files = FileManager.default
        let directory = URL(fileURLWithPath: databasePath).deletingLastPathComponent()
            .appendingPathComponent("backups", isDirectory: true)
        try files.createDirectory(at: directory, withIntermediateDirectories: true)
        let workspace = directory.appendingPathComponent(".migration-\(UUID().uuidString)", isDirectory: true)
        try files.createDirectory(at: workspace, withIntermediateDirectories: false, attributes: [.posixPermissions: 0o700])
        defer { do { try files.removeItem(at: workspace) } catch { /* Preserve the original error. */ } }
        let name = "record-before-v\(fromVersion + 1).sqlite"
        let staged = workspace.appendingPathComponent(name)
        let destination = directory.appendingPathComponent(name)
        try queue.inDatabase { database in
            try database.execute(sql: "VACUUM INTO ?", arguments: [staged.path])
        }
        let handle = try FileHandle(forWritingTo: staged)
        defer { try? handle.close() }
        try handle.synchronize()
        try handle.close()
        // Keep the last complete backup until its replacement is fully written.
        if rename(staged.path, destination.path) != 0 {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }
}
