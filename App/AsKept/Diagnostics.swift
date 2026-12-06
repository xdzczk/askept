import AsKeptArchive
import AsKeptCore
import AsKeptStore
import Foundation
import os

/// Failure codes for the system log. Record names, notes, document text, and passphrases stay out.
enum Diagnostics {
    private static let log = Logger(subsystem: Bundle.main.bundleIdentifier ?? "askept", category: "record")

    static func failure(_ operation: StaticString, _ error: Error) {
        if error is CancellationError { return }
        let code = code(for: error)
        log.error("\(operation, privacy: .public) failed (\(code, privacy: .public))")
    }

    private static func code(for error: Error) -> String {
        switch error {
        case let error as StoreError:
            switch error {
            case .notFound: "store.notFound"
            case .recordExists: "store.recordExists"
            case .recordChanged: "store.recordChanged"
            case .snapshotIdentityMismatch: "store.snapshotIdentityMismatch"
            case .newerSchema: "store.newerSchema"
            case .missingSchema: "store.missingSchema"
            case .corruptRecord: "store.corruptRecord"
            case .unavailable(let issue): "store.unavailable.\(issueCode(issue))"
            case .historyBlocksDeletion: "store.historyBlocksDeletion"
            case .childrenBlockDeletion: "store.childrenBlockDeletion"
            case .contactBlocksDeletion: "store.contactBlocksDeletion"
            case .ruleKindMustBeWork: "store.ruleKindMustBeWork"
            case .eventKindCannotResolve: "store.eventKindCannotResolve"
            case .skipChanged: "store.skipChanged"
            case .skipNotAvailable: "store.skipNotAvailable"
            case .duplicateInstall: "store.duplicateInstall"
            case .componentAlreadyRetired: "store.componentAlreadyRetired"
            case .held: "store.held"
            case .validation(let validation): "store.validation.\(validationCode(validation.code))"
            }
        case let error as ArchiveError:
            switch error {
            case .newerMajor: "archive.newerMajor"
            case .archiveLimit: "archive.archiveLimit"
            case .insufficientStorage: "archive.insufficientStorage"
            case .invalidManifest: "archive.invalidManifest"
            case .wrongRecordHash: "archive.wrongRecordHash"
            case .alteredBlob: "archive.alteredBlob"
            case .missingBlob: "archive.missingBlob"
            case .truncated: "archive.truncated"
            case .unreferencedBlob: "archive.unreferencedBlob"
            case .unexpectedEntry: "archive.unexpectedEntry"
            case .duplicateEntry: "archive.duplicateEntry"
            case .pathTraversal: "archive.pathTraversal"
            case .invalidRecord: "archive.invalidRecord"
            case .duplicateIdentifier: "archive.duplicateIdentifier"
            case .danglingReference: "archive.danglingReference"
            }
        case let error as AgeError:
            switch error {
            case .emptyPassphrase: "age.emptyPassphrase"
            case .workFactor: "age.workFactor"
            case .keyDerivation: "age.keyDerivation"
            case .header: "age.header"
            case .truncated: "age.truncated"
            case .passphrase: "age.passphrase"
            }
        default:
            "nserror.\((error as NSError).domain).\((error as NSError).code)"
        }
    }

    private static func issueCode(_ issue: RecordIssue) -> String {
        switch issue {
        case .missingDatabase: "missingDatabase"
        case .invalidLocation: "invalidLocation"
        case .identityMismatch: "identityMismatch"
        case .unreadable: "unreadable"
        }
    }

    private static func validationCode(_ code: RecordValidationError.Code) -> String {
        switch code {
        case .duplicateIdentifier: "duplicateIdentifier"
        case .missingReference: "missingReference"
        case .cycle: "cycle"
        case .duplicateMembership: "duplicateMembership"
        case .duplicateLink: "duplicateLink"
        case .invalidBlobHash: "invalidBlobHash"
        case .negativeByteSize: "negativeByteSize"
        case .invalidCurrency: "invalidCurrency"
        }
    }
}
