/// One local reminder. The identifier begins with the record identifier so a held record's requests can be removed together.
public struct PlannedNotification: Hashable, Sendable {
    public var identifier: String
    public var recordID: EntityID
    public var ruleID: EntityID
    public var date: CivilDate
    public var kind: PhaseTransition.Kind
    public var sentence: String

    public init(
        identifier: String,
        recordID: EntityID,
        ruleID: EntityID,
        date: CivilDate,
        kind: PhaseTransition.Kind,
        sentence: String
    ) {
        self.identifier = identifier
        self.recordID = recordID
        self.ruleID = ruleID
        self.date = date
        self.kind = kind
        self.sentence = sentence
    }
}

/// Turns evaluated rule statuses into the soonest reminders.
///
/// The caller passes editable records only. A held record has no statuses to give, and this type does not invent any.
public enum NotificationPlan {
    public static let cap = 48

    public struct Source: Hashable, Sendable {
        public var recordID: EntityID
        public var ruleID: EntityID
        public var title: String
        public var status: RuleStatus

        public init(recordID: EntityID, ruleID: EntityID, title: String, status: RuleStatus) {
            self.recordID = recordID
            self.ruleID = ruleID
            self.title = title
            self.status = status
        }
    }

    public static func plan(sources: [Source]) -> [PlannedNotification] {
        var items: [PlannedNotification] = []
        for source in sources {
            for transition in source.status.transitions {
                let kind = transition.kind.rawValue
                let identifier = "\(source.recordID.rawValue)/\(source.ruleID.rawValue)/\(kind)/\(transition.date.isoText)"
                items.append(
                    PlannedNotification(
                        identifier: identifier,
                        recordID: source.recordID,
                        ruleID: source.ruleID,
                        date: transition.date,
                        kind: transition.kind,
                        sentence: MaintenanceSentence.notification(
                            title: source.title,
                            kind: transition.kind,
                            on: transition.date
                        )
                    )
                )
            }
        }
        items.sort { lhs, rhs in
            if lhs.date != rhs.date { return lhs.date < rhs.date }
            return lhs.identifier < rhs.identifier
        }
        if items.count > cap {
            return Array(items.prefix(cap))
        }
        return items
    }
}

/// Factual sentences for Core. The app's phrasing file formats dates for display.
public enum MaintenanceSentence {
    public static func notification(title: String, kind: PhaseTransition.Kind, on date: CivilDate) -> String {
        switch kind {
        case .dueSoon:
            return "\(title) is due soon, on \(date.isoText)."
        case .due:
            return "\(title) is due on \(date.isoText)."
        }
    }
}
