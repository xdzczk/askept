import AsKeptCore
import Foundation
import GRDB

public struct SearchHit: Hashable, Sendable {
    public var kind: String
    public var id: EntityID
    public var title: String
}

enum SearchIndex {
    static func rebuild(_ database: Database, from snapshot: RecordSnapshot) throws {
        guard try database.tableExists("search_index") else { return }
        try database.execute(sql: "DELETE FROM search_index")
        func add(_ kind: String, _ id: EntityID, _ title: String, _ parts: [String?]) throws {
            let body = parts.compactMap { $0 }.joined(separator: "\n")
            try database.execute(
                sql: "INSERT INTO search_index (entity_id, kind, body) VALUES (?, ?, ?)",
                arguments: [id.rawValue, kind, body]
            )
        }
        try add("property", snapshot.property.id, snapshot.property.name, [
            snapshot.property.name, snapshot.property.address, snapshot.property.notes,
        ])
        for space in snapshot.spaces {
            try add("space", space.id, space.name, [space.name, space.notes])
        }
        for system in snapshot.systems {
            try add("system", system.id, system.name, [system.name, system.notes])
        }
        for component in snapshot.components {
            try add("component", component.id, component.name, [
                component.name, component.manufacturer, component.model, component.serialNumber, component.notes,
            ] + component.specs.flatMap { [$0.label, $0.value] })
        }
        for contact in snapshot.contacts {
            try add("contact", contact.id, contact.name, [
                contact.name, contact.organization, contact.role, contact.phone, contact.email, contact.notes,
            ])
        }
        for event in snapshot.events {
            try add("event", event.id, event.title, [event.title, event.notes])
        }
        for attachment in snapshot.attachments {
            try add("attachment", attachment.id, attachment.title ?? attachment.filename, [
                attachment.title, attachment.filename, attachment.notes,
            ])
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
                let rows = try Row.fetchAll(
                    database,
                    sql: "SELECT entity_id, kind FROM search_index WHERE search_index MATCH ? ORDER BY kind, entity_id",
                    arguments: [expression]
                )
                let snapshot = try SnapshotReader.read(database)
                return rows.compactMap { row in
                    let kind: String = row["kind"]
                    guard let id = EntityID(row["entity_id"] as String? ?? "") else { return nil }
                    return SearchHit(kind: kind, id: id, title: title(kind: kind, id: id, in: snapshot))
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

    private func title(kind: String, id: EntityID, in snapshot: RecordSnapshot) -> String {
        switch kind {
        case "property":
            return snapshot.property.name
        case "space":
            return snapshot.spaces.first { $0.id == id }?.name ?? ""
        case "system":
            return snapshot.systems.first { $0.id == id }?.name ?? ""
        case "component":
            return snapshot.components.first { $0.id == id }?.name ?? ""
        case "contact":
            return snapshot.contacts.first { $0.id == id }?.name ?? ""
        case "event":
            return snapshot.events.first { $0.id == id }?.title ?? ""
        case "attachment":
            return snapshot.attachments.first { $0.id == id }?.title ?? ""
        default:
            return ""
        }
    }
}
