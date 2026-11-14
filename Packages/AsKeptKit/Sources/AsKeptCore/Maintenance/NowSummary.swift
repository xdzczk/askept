/// One rule in Now, carrying the phase so a due-soon rule can be labelled apart from a later one.
public struct NowItem: Hashable, Sendable {
    public var ruleID: EntityID
    public var title: String
    public var phase: RuleStatus.Phase
    public var occurrence: Occurrence

    public init(ruleID: EntityID, title: String, phase: RuleStatus.Phase, occurrence: Occurrence) {
        self.ruleID = ruleID
        self.title = title
        self.phase = phase
        self.occurrence = occurrence
    }
}

public struct ExpiringWarranty: Hashable, Sendable {
    public var warrantyID: EntityID
    public var title: String
    public var endsOn: CivilDate

    public init(warrantyID: EntityID, title: String, endsOn: CivilDate) {
        self.warrantyID = warrantyID
        self.title = title
        self.endsOn = endsOn
    }
}

/// Needs attention, coming up, and expiring warranties for one evaluated record, or the held notice.
///
/// All clear is a claim that every rule was evaluated and nothing needs attention.
/// A held record is never all clear, and neither is a record with a rule this version cannot evaluate.
public struct NowSummary: Hashable, Sendable {
    public static let comingUpWithinDays = 90
    public static let warrantyHorizonDays = 60
    public static let heldNotice = "This record was written by a newer version of AsKept. Some maintenance information may not be understood by this version. Update AsKept to restore maintenance guidance."

    public var isHeld: Bool
    public var needsAttention: [NowItem]
    public var comingUp: [NowItem]
    public var expiringWarranties: [ExpiringWarranty]
    public var hasUnsupportedRule: Bool
    public var isAllClear: Bool

    public struct RuleInput: Hashable, Sendable {
        public var id: EntityID
        public var title: String
        public var status: RuleStatus

        public init(id: EntityID, title: String, status: RuleStatus) {
            self.id = id
            self.title = title
            self.status = status
        }
    }

    public struct WarrantyInput: Hashable, Sendable {
        public var id: EntityID
        public var title: String
        public var endsOn: CivilDate

        public init(id: EntityID, title: String, endsOn: CivilDate) {
            self.id = id
            self.title = title
            self.endsOn = endsOn
        }
    }

    public init(
        isHeld: Bool,
        needsAttention: [NowItem],
        comingUp: [NowItem],
        expiringWarranties: [ExpiringWarranty],
        hasUnsupportedRule: Bool,
        isAllClear: Bool
    ) {
        self.isHeld = isHeld
        self.needsAttention = needsAttention
        self.comingUp = comingUp
        self.expiringWarranties = expiringWarranties
        self.hasUnsupportedRule = hasUnsupportedRule
        self.isAllClear = isAllClear
    }

    public static func held() -> NowSummary {
        NowSummary(
            isHeld: true,
            needsAttention: [],
            comingUp: [],
            expiringWarranties: [],
            hasUnsupportedRule: false,
            isAllClear: false
        )
    }

    /// Aggregates statuses the caller has already evaluated. A held record uses `held()` instead.
    public static func evaluated(
        rules: [RuleInput],
        warranties: [WarrantyInput],
        today: CivilDate
    ) -> NowSummary {
        var needsAttention: [NowItem] = []
        var comingUp: [NowItem] = []
        var hasUnsupportedRule = false
        let horizon = today.adding(days: comingUpWithinDays)

        for rule in rules {
            if rule.status.phase == .unsupported {
                hasUnsupportedRule = true
            }
            guard let occurrence = rule.status.pending else { continue }
            let item = NowItem(
                ruleID: rule.id,
                title: rule.title,
                phase: rule.status.phase,
                occurrence: occurrence
            )
            switch rule.status.phase {
            case .due, .overdue:
                needsAttention.append(item)
            case .dueSoon:
                comingUp.append(item)
            case .upcoming:
                if let horizon, occurrence.opens <= horizon {
                    comingUp.append(item)
                }
            case .notScheduled, .unsupported:
                break
            }
        }

        let warrantyLimit = today.adding(days: warrantyHorizonDays)
        let expiring = warranties.compactMap { warranty -> ExpiringWarranty? in
            guard let warrantyLimit, warranty.endsOn >= today, warranty.endsOn <= warrantyLimit else {
                return nil
            }
            return ExpiringWarranty(warrantyID: warranty.id, title: warranty.title, endsOn: warranty.endsOn)
        }

        needsAttention.sort(by: itemOrder)
        comingUp.sort(by: itemOrder)
        let expiringWarranties = expiring.sorted { lhs, rhs in
            if lhs.endsOn != rhs.endsOn { return lhs.endsOn < rhs.endsOn }
            return lhs.warrantyID < rhs.warrantyID
        }
        let isAllClear = needsAttention.isEmpty && comingUp.isEmpty && expiringWarranties.isEmpty && !hasUnsupportedRule
        return NowSummary(
            isHeld: false,
            needsAttention: needsAttention,
            comingUp: comingUp,
            expiringWarranties: expiringWarranties,
            hasUnsupportedRule: hasUnsupportedRule,
            isAllClear: isAllClear
        )
    }

    private static func itemOrder(_ lhs: NowItem, _ rhs: NowItem) -> Bool {
        if lhs.occurrence.opens != rhs.occurrence.opens {
            return lhs.occurrence.opens < rhs.occurrence.opens
        }
        return lhs.ruleID < rhs.ruleID
    }
}
