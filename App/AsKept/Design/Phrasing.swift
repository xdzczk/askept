import AsKeptArchive
import AsKeptCore
import AsKeptStore
import Foundation

/// User-facing explanations for errors from the record and copy workflows.
enum Phrasing {
    static let heldMaintenanceNotice = String(localized: "This record was written by a newer version of AsKept. Some maintenance information may not be understood by this version. Update AsKept to restore maintenance guidance.")

    static let heldNotice = String(localized: "This record was written by a newer version of AsKept. It can be viewed and exported here, but not changed until this app is updated.")

    /// Shown after a failed operation. Form validation stays quiet; everything else is logged by code only.
    static func report(for error: Error, fallback: String = String(localized: "The record could not be saved.")) -> String {
        if (error is FormError) == false {
            Diagnostics.failure("record", error)
        }
        return message(for: error, fallback: fallback)
    }

    static func message(for error: Error, fallback: String = String(localized: "The record could not be saved.")) -> String {
        if let form = error as? FormError {
            return form.message
        }
        if let age = error as? AgeError {
            switch age {
            case .emptyPassphrase:
                return String(localized: "A passphrase is required.")
            case .workFactor:
                return String(localized: "This file asks for more work than this version will spend on a passphrase.")
            case .keyDerivation:
                return String(localized: "AsKept could not get enough memory to process this passphrase. Try again when more memory is available.")
            case .header, .truncated:
                return String(localized: "This file is damaged and was not opened.")
            case .passphrase:
                return String(localized: "That passphrase did not open the file.")
            }
        }
        if let archive = error as? ArchiveError {
            switch archive {
            case .newerMajor(let version):
                return String(localized: "This file is format \(version). This version of AsKept will not open it.")
            case .archiveLimit:
                return String(localized: "The copy exceeds this version’s archive metadata limits.")
            case .insufficientStorage:
                return String(localized: "There isn’t enough available storage to prepare this copy.")
            case .invalidManifest:
                return String(localized: "The copy’s manifest is invalid.")
            case .wrongRecordHash, .alteredBlob, .missingBlob, .truncated:
                return String(localized: "This file is damaged and was not imported.")
            case .unreferencedBlob, .unexpectedEntry, .duplicateEntry, .pathTraversal:
                return String(localized: "This file is not an AsKept record.")
            case .invalidRecord, .duplicateIdentifier, .danglingReference:
                return String(localized: "This file's record does not hold together, so it was not imported.")
            }
        }
        guard let error = error as? StoreError else {
            return fallback
        }
        switch error {
        case .notFound:
            return String(localized: "That item is no longer in the record.")
        case .recordChanged:
            return String(localized: "The local record changed. Open the copy again to review the current record before replacing it.")
        case .recordExists:
            return String(localized: "That record is already in the library.")
        case .snapshotIdentityMismatch:
            return String(localized: "The data belongs to a different property.")
        case .newerSchema:
            return String(localized: "This record needs a newer version of AsKept.")
        case .missingSchema:
            return String(localized: "This build is missing part of AsKept. Reinstall or update it to open this record.")
        case .corruptRecord:
            return String(localized: "This record could not be read.")
        case .unavailable(let issue):
            switch issue {
            case .missingDatabase:
                return String(localized: "The property folder is present, but its database is missing.")
            case .invalidLocation:
                return String(localized: "The property folder or database has an unexpected file type or is a symbolic link.")
            case .identityMismatch:
                return String(localized: "The database belongs to a different property.")
            case .unreadable:
                return String(localized: "AsKept could not verify or read the local database.")
            }
        case .historyBlocksDeletion(let count):
            if count == 1 { return String(localized: "This item has one history entry. Delete it with the item or keep the item.") }
            return String(localized: "This item has \(count) history entries. Delete them with the item or keep the item.")
        case .childrenBlockDeletion(let count):
            if count == 1 { return String(localized: "Move or delete the child item first.") }
            return String(localized: "Move or delete these \(count) child items first.")
        case .contactBlocksDeletion:
            return String(localized: "This contact is named on history and cannot be deleted.")
        case .ruleKindMustBeWork:
            return String(localized: "A maintenance rule has to describe work.")
        case .eventKindCannotResolve:
            return String(localized: "That event cannot be linked to a rule.")
        case .skipChanged:
            return String(localized: "The rule changed. Review the new next due date before skipping.")
        case .skipNotAvailable:
            return String(localized: "There is no occurrence to skip.")
        case .duplicateInstall:
            return String(localized: "A component already has an installation event.")
        case .componentAlreadyRetired:
            return String(localized: "This component is already retired. Its history and replacement have been kept.")
        case .held:
            return heldNotice
        case .validation(let validation):
            switch validation.code {
            case .cycle:
                return String(localized: "Choose a parent outside this item's own group.")
            case .missingReference:
                return String(localized: "A linked item is no longer in the record. Review your selections and try again.")
            case .duplicateLink:
                return String(localized: "This document is already linked to that item.")
            case .duplicateMembership:
                return String(localized: "This component is already linked to that space or system.")
            case .invalidCurrency:
                return FormError.currency.message
            case .duplicateIdentifier, .invalidBlobHash, .negativeByteSize:
                return String(localized: "AsKept could not save this change because the record information is inconsistent.")
            }
        }
    }
}

enum FormError: Error, Equatable {
    case emptyName
    case currency
    case timeZone
    case builtYear
    case country
    case date
    case cost
    case lead
    case interval
    case earlyWindow
    case warrantyDates
    case cameraPermission
    case cameraUnavailable
    case attachmentFile

    var message: String {
        switch self {
        case .emptyName:
            String(localized: "A name is required.")
        case .currency:
            String(localized: "The currency is a three-letter ISO code, such as EUR.")
        case .timeZone:
            String(localized: "The time zone must be an IANA name, such as Europe/Riga.")
        case .builtYear:
            String(localized: "The year built is a year from 0001 to 9999, or empty.")
        case .country:
            String(localized: "The country is a two-letter code, or empty.")
        case .date:
            String(localized: "Enter the date at the precision you know: a year, a month, or a day.")
        case .cost:
            String(localized: "Enter an amount using the decimal separator for this device and the currency’s usual number of decimal places.")
        case .interval:
            String(localized: "Enter a positive repeat interval in the selected unit.")
        case .earlyWindow:
            String(localized: "Enter an early window that is shorter than the gap between scheduled dates.")
        case .lead:
            String(localized: "The lead has to be zero or more, and no longer than the early window.")
        case .warrantyDates:
            String(localized: "The warranty end date must be on or after the start date.")
        case .cameraPermission:
            String(localized: "Allow camera access in Settings, or attach a photo from Photos or Files.")
        case .cameraUnavailable:
            String(localized: "The camera is unavailable. Attach a photo from Photos or Files.")
        case .attachmentFile:
            String(localized: "Choose a regular file to attach.")
        }
    }
}

enum AsciiText {
    static func uppercased(_ text: String) -> String {
        var scalars: [Unicode.Scalar] = []
        for scalar in text.unicodeScalars {
            if (97...122).contains(scalar.value), let upper = Unicode.Scalar(scalar.value - 32) {
                scalars.append(upper)
            } else {
                scalars.append(scalar)
            }
        }
        return String(String.UnicodeScalarView(scalars))
    }
}
