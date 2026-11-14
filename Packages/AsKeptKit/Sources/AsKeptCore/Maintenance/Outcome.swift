/// What a resolution means for a maintenance rule.
///
/// `done` is evidence that the work happened. `skipped` means the owner chose
/// not to do it. `unrecognised` means this version does not know the event's
/// kind: the occurrence is resolved, and nothing is claimed about the property.
public enum Outcome: String, Hashable, Sendable {
    case done
    case skipped
    case unrecognised

    /// Outcome of an event linked to a rule.
    ///
    /// Work kinds are `done`. `skipped` is `skipped`. A known kind that is not
    /// work and not a skip is not a resolution, so this returns nil. Any other
    /// kind is `unrecognised`.
    public static func forLinkedEvent(kind: String) -> Outcome? {
        if workKinds.contains(kind) {
            return .done
        }
        if kind == Vocabulary.EventKind.skipped.rawValue {
            return .skipped
        }
        if knownNonResolutions.contains(kind) {
            return nil
        }
        return .unrecognised
    }

    public static func isWorkKind(_ kind: String) -> Bool {
        workKinds.contains(kind)
    }

    private static let workKinds: Set<String> = [
        Vocabulary.EventKind.serviced.rawValue,
        Vocabulary.EventKind.inspected.rawValue,
        Vocabulary.EventKind.replaced.rawValue,
        Vocabulary.EventKind.repaired.rawValue,
        Vocabulary.EventKind.refinished.rawValue,
        Vocabulary.EventKind.modified.rawValue,
        Vocabulary.EventKind.other.rawValue,
    ]

    private static let knownNonResolutions: Set<String> = [
        Vocabulary.EventKind.installed.rawValue,
        Vocabulary.EventKind.removed.rawValue,
        Vocabulary.EventKind.warrantyClaim.rawValue,
        Vocabulary.EventKind.observation.rawValue,
    ]
}

/// One event linked to a rule, reduced to the date and outcome the engine reads.
public struct Resolution: Hashable, Sendable {
    public var date: PartialDate
    public var outcome: Outcome

    public init(date: PartialDate, outcome: Outcome) {
        self.date = date
        self.outcome = outcome
    }

    /// The day arithmetic uses. A year or a month is the first day of that period.
    public var computationalDate: CivilDate {
        date.earliest
    }
}
