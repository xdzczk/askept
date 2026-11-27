import AsKeptArchive
import AsKeptCore
import AsKeptStore

/// Sentences the app shows. Later milestones add maintenance phrasing here.
enum Phrasing {
    static let heldMaintenanceNotice = String(localized: "This record was written by a newer version of AsKept. Some maintenance information may not be understood by this version. Update AsKept to restore maintenance guidance.")

    static let heldNotice = "This record was written by a newer version of AsKept. It can be viewed and exported here, but not changed until this app is updated."

    static func message(for error: Error, fallback: String = String(localized: "The record could not be saved.")) -> String {
        if let form = error as? FormError {
            return form.message
        }
        if let age = error as? AgeError {
            switch age {
            case .emptyPassphrase:
                return "A passphrase is required."
            case .workFactor:
                return "This file asks for more work than this version will spend on a passphrase."
            case .keyDerivation:
                return "AsKept could not get enough memory to process this passphrase. Try again when more memory is available."
            case .header, .truncated:
                return "This file is damaged and was not opened."
            case .passphrase:
                return "That passphrase did not open the file."
            }
        }
        if let archive = error as? ArchiveError {
            switch archive {
            case .newerMajor(let version):
                return "This file is format \(version). This version of AsKept will not open it."
            case .archiveLimit:
                return "The copy exceeds this version’s archive metadata limits."
            case .invalidManifest:
                return "The copy’s manifest is invalid."
            case .wrongRecordHash, .alteredBlob, .missingBlob, .truncated:
                return "This file is damaged and was not imported."
            case .unreferencedBlob, .unexpectedEntry, .duplicateEntry, .pathTraversal:
                return "This file is not an AsKept record."
            case .invalidRecord, .duplicateIdentifier, .danglingReference:
                return "This file's record does not hold together, so it was not imported."
            }
        }
        guard let error = error as? StoreError else {
            return fallback
        }
        switch error {
        case .notFound:
            return "That item is no longer in the record."
        case .recordChanged:
            return "The local record changed. Open the copy again to review the current record before replacing it."
        case .recordExists:
            return "That record is already in the library."
        case .newerSchema:
            return "This record needs a newer version of AsKept."
        case .missingSchema:
            return "The database schema is missing from this build."
        case .corruptRecord:
            return "This record could not be read."
        case .historyBlocksDeletion(let count):
            return "This has \(count) history \(count == 1 ? "entry" : "entries"). Delete them with it, or keep the item."
        case .childrenBlockDeletion(let count):
            return "Move or delete \(count) \(count == 1 ? "child" : "children") first."
        case .contactBlocksDeletion:
            return "This contact is named on history and cannot be deleted."
        case .ruleKindMustBeWork:
            return "A maintenance rule has to describe work."
        case .eventKindCannotResolve:
            return "That event cannot be linked to a rule."
        case .skipChanged:
            return "The rule changed. Review the new next due date before skipping."
        case .skipNotAvailable:
            return "There is no occurrence to skip."
        case .duplicateInstall:
            return "A component already has an installation event."
        case .held:
            return heldNotice
        case .validation(let validation):
            return validation.description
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
            "A name is required."
        case .currency:
            "The currency is a three-letter ISO code, such as EUR."
        case .timeZone:
            "The time zone must be an IANA name, such as Europe/Riga."
        case .builtYear:
            "The year built is a year from 0001 to 9999, or empty."
        case .country:
            "The country is a two-letter code, or empty."
        case .date:
            "Enter the date at the precision you know: a year, a month, or a day."
        case .cost:
            "Enter an amount using the decimal separator for this device and the currency’s usual number of decimal places."
        case .interval:
            "Enter a positive repeat interval in the selected unit."
        case .earlyWindow:
            "Enter an early window that is shorter than the gap between scheduled dates."
        case .lead:
            "The lead has to be zero or more, and no longer than the early window."
        case .warrantyDates:
            "The warranty end date must be on or after the start date."
        case .cameraPermission:
            "Allow camera access in Settings, or attach a photo from Photos or Files."
        case .cameraUnavailable:
            "The camera is unavailable. Attach a photo from Photos or Files."
        case .attachmentFile:
            "Choose a regular file to attach."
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
