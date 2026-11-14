import AsKeptCore
import Foundation

public enum StoreError: Error, Equatable, Sendable {
    case notFound
    case recordExists
    case newerSchema(found: Int, supported: Int)
    case missingSchema
    case corruptRecord(String)
    case historyBlocksDeletion(eventCount: Int)
    case childrenBlockDeletion(count: Int)
    case contactBlocksDeletion
    case ruleKindMustBeWork
    case eventKindCannotResolve
    case skipNotAvailable
    case duplicateInstall
    case held
    case validation(RecordValidationError)
}

protocol WriteCheckpoint: Sendable {
    func checkpoint(_ name: String) throws
}

public struct RecordSummary: Hashable, Sendable {
    public var id: EntityID
    public var name: String
    public var updatedAt: Instant
    /// The file is left untouched. This version will not open it.
    public var needsNewerApp: Bool

    public init(id: EntityID, name: String, updatedAt: Instant, needsNewerApp: Bool = false) {
        self.id = id
        self.name = name
        self.updatedAt = updatedAt
        self.needsNewerApp = needsNewerApp
    }
}

public struct MaintenanceDraft: Hashable, Sendable {
    public var occurredOn: PartialDate
    public var title: String?
    public var notes: String?
    public var contactID: EntityID?
    public var cost: Money?

    public init(
        occurredOn: PartialDate,
        title: String? = nil,
        notes: String? = nil,
        contactID: EntityID? = nil,
        cost: Money? = nil
    ) {
        self.occurredOn = occurredOn
        self.title = title
        self.notes = notes
        self.contactID = contactID
        self.cost = cost
    }
}
