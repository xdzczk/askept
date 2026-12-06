import AsKeptCore
import Foundation
import GRDB

public struct SearchHit: Hashable, Sendable {
    public var kind: String
    public var id: EntityID
    public var title: String
    public var excerpt: String
}

enum SearchIndex {
    private static func add(_ database: Database, _ kind: String, _ id: EntityID, _ parts: [String?]) throws {
        let body = parts.compactMap { $0 }.joined(separator: "\n")
        try database.execute(
            sql: "INSERT INTO search_index (entity_id, kind, body) VALUES (?, ?, ?)",
            arguments: [id.rawValue, kind, body]
        )
    }

    static func addEvent(_ database: Database, _ event: Event, replacing: Bool = false) throws {
        if replacing {
            try database.execute(sql: "DELETE FROM search_index WHERE kind = 'event' AND entity_id = ?",
                                 arguments: [event.id.rawValue])
        }
        try add(database, "event", event.id, [event.title, event.notes])
    }

    static func addAttachment(_ database: Database, _ attachment: Attachment) throws {
        try add(database, "attachment", attachment.id, [attachment.title, attachment.filename, attachment.notes])
    }

    static func replace(_ database: Database, _ kind: String, _ id: EntityID, _ parts: [String?]) throws {
        try remove(database, kind, id)
        try add(database, kind, id, parts)
    }

    static func remove(_ database: Database, _ kind: String, _ id: EntityID) throws {
        guard try database.tableExists("search_index") else { return }
        try database.execute(
            sql: "DELETE FROM search_index WHERE kind = ? AND entity_id = ?",
            arguments: [kind, id.rawValue]
        )
    }

    static func rebuild(_ database: Database, from snapshot: RecordSnapshot) throws {
        guard try database.tableExists("search_index") else { return }
        try database.execute(sql: "DELETE FROM search_index")
        func add(_ kind: String, _ id: EntityID, _ parts: [String?]) throws {
            try Self.add(database, kind, id, parts)
        }
        try add("property", snapshot.property.id, [
            snapshot.property.name, snapshot.property.address, snapshot.property.notes,
        ])
        for space in snapshot.spaces {
            try add("space", space.id, [space.name, space.notes])
        }
        for system in snapshot.systems {
            try add("system", system.id, [system.name, system.notes])
        }
        for component in snapshot.components {
            try add("component", component.id, [
                component.name, component.manufacturer, component.model, component.serialNumber, component.notes,
            ] + component.specs.flatMap { [$0.label, $0.value] })
        }
        for contact in snapshot.contacts {
            try add("contact", contact.id, [
                contact.name, contact.organization, contact.role, contact.phone, contact.email,
                contact.website, contact.address, contact.notes,
            ])
        }
        for event in snapshot.events {
            try addEvent(database, event)
        }
        for attachment in snapshot.attachments {
            try addAttachment(database, attachment)
        }
    }

    /// Quotes every token so FTS operators in the query cannot change the syntax.
    static func matchExpression(_ text: String) -> String? {
        let tokens = text.split { character in
            !character.isLetter && !character.isNumber
        }
        let quoted = tokens.map { token -> String in
            let escaped = String(token).replacingOccurrences(of: "\"", with: "\"\"")
            return "\"\(escaped)\"*"
        }
        guard !quoted.isEmpty else { return nil }
        return quoted.joined(separator: " ")
    }
}

extension RecordStore {
    public func search(_ text: String) throws -> [SearchHit] {
        guard let expression = SearchIndex.matchExpression(text) else { return [] }
        return try withConnection { queue in
            try queue.read { database in
                // Look up only matched rows. Opening a search does not decode the record snapshot.
                let rows = try Row.fetchAll(
                    database,
                    sql: """
                    SELECT f.entity_id, f.kind,
                           coalesce(p.name, s.name, y.name, c.name, t.name, e.title, a.title, a.filename) AS title,
                           snippet(search_index, 2, '', '', '…', 14) AS excerpt
                    FROM search_index f
                    LEFT JOIN property p ON f.kind = 'property' AND p.id = f.entity_id
                    LEFT JOIN space s ON f.kind = 'space' AND s.id = f.entity_id
                    LEFT JOIN system y ON f.kind = 'system' AND y.id = f.entity_id
                    LEFT JOIN component c ON f.kind = 'component' AND c.id = f.entity_id
                    LEFT JOIN contact t ON f.kind = 'contact' AND t.id = f.entity_id
                    LEFT JOIN event e ON f.kind = 'event' AND e.id = f.entity_id
                    LEFT JOIN attachment a ON f.kind = 'attachment' AND a.id = f.entity_id
                    WHERE search_index MATCH ?
                    ORDER BY f.kind, rank, f.entity_id
                    """,
                    arguments: [expression]
                )
                return rows.compactMap { row in
                    guard let id = EntityID(row["entity_id"] as String? ?? ""),
                          let title: String = row["title"] else { return nil }
                    let excerpt: String = row["excerpt"]
                    return SearchHit(kind: row["kind"], id: id, title: title,
                                     excerpt: excerpt.split(whereSeparator: \.isWhitespace).joined(separator: " "))
                }
            }
        }
    }

    public func rebuildSearchIndex() throws {
        try requireEditable()
        try withConnection { queue in
            try queue.write { database in
                try SearchIndex.rebuild(database, from: SnapshotReader.read(database))
            }
        }
    }
}
