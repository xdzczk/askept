import AsKeptCore
import Foundation

public enum StoreError: Error, Equatable, Sendable {
    case notFound
    case recordExists
    case recordChanged
    case snapshotIdentityMismatch
    case newerSchema(found: Int, supported: Int)
    case missingSchema
    case corruptRecord(String)
    case unavailable(RecordIssue)
    case historyBlocksDeletion(eventCount: Int)
    case childrenBlockDeletion(count: Int)
    case contactBlocksDeletion
    case ruleKindMustBeWork
    case eventKindCannotResolve
    case skipChanged
    case skipNotAvailable
    case duplicateInstall
    case componentAlreadyRetired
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
    case unavailable(RecordIssue)
}

public enum RecordIssue: Hashable, Sendable {
    case missingDatabase
    case invalidLocation
    case identityMismatch
    case unreadable
}

enum RecordRevision: Hashable, Sendable {
    case database(String)
    case legacyHeld(device: UInt64, inode: UInt64, digest: String)
}

public struct RecordSummary: Hashable, Sendable {
    public let id: EntityID
    public let name: String
    public let updatedAt: Instant
    public let mode: RecordMode
    let revision: RecordRevision?

    public var needsNewerApp: Bool { mode == .newerDatabaseSchema }
    public var issue: RecordIssue? {
        if case .unavailable(let issue) = mode { return issue }
        return nil
    }
    public var canOpen: Bool { mode == .editable || mode == .held }
    public var canRemove: Bool { issue != .invalidLocation }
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
    case liftHold(RecordSummary)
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
