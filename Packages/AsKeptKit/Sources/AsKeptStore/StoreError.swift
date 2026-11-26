import AsKeptCore
import Foundation

public enum StoreError: Error, Equatable, Sendable {
    case notFound
    case recordExists
    case recordChanged
    case newerSchema(found: Int, supported: Int)
    case missingSchema
    case corruptRecord(String)
    case historyBlocksDeletion(eventCount: Int)
    case childrenBlockDeletion(count: Int)
    case contactBlocksDeletion
    case ruleKindMustBeWork
    case eventKindCannotResolve
    case skipChanged
    case skipNotAvailable
    case duplicateInstall
    case held
    case validation(RecordValidationError)
}

protocol WriteCheckpoint: Sendable {
    func checkpoint(_ name: String) throws
}

public enum RecordMode: Hashable, Sendable {
    case editable
    case held
    case newerDatabaseSchema
}

public struct RecordSummary: Hashable, Sendable {
    public let id: EntityID
    public let name: String
    public let updatedAt: Instant
    public let mode: RecordMode

    public var needsNewerApp: Bool { mode == .newerDatabaseSchema }
}

public struct HeldDocuments: Hashable, Sendable {
    public let record: Data
    public let manifest: Data

    public init(record: Data, manifest: Data) {
        self.record = record
        self.manifest = manifest
    }
}

public enum RecordImportDestination: Sendable {
    case newRecord
    case replace(RecordSummary)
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
