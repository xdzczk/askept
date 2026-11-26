import Foundation
import GRDB

enum Schema {
    static let currentVersion = 2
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
        if let failingMigration {
            migrator.registerMigration("v2-test") { database in
                try database.execute(sql: failingMigration)
            }
        }
        return migrator
    }
}

enum DatabaseOpener {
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

    private static func backup(databasePath: String, queue: DatabaseQueue, fromVersion: Int) throws {
        let directory = URL(fileURLWithPath: databasePath).deletingLastPathComponent()
            .appendingPathComponent("backups", isDirectory: true)
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        let destination = directory.appendingPathComponent("record-before-v\(fromVersion + 1).sqlite").path
        if FileManager.default.fileExists(atPath: destination) {
            try FileManager.default.removeItem(atPath: destination)
        }
        try queue.inDatabase { database in
            try database.execute(sql: "VACUUM INTO ?", arguments: [destination])
        }
    }
}
