import AsKeptCore

public struct SkipPreview: Hashable, Sendable {
    public let actionDate: CivilDate
    public let statusAfterSave: RuleStatus
}

/// Only the editable Store provides a maintenance reading to the app.
public struct RecordMaintenance: Sendable {
    let snapshot: RecordSnapshot
    private let rules: [EntityID: MaintenanceRule]
    private let resolutions: [EntityID: [Resolution]]
    private let retiredComponents: Set<EntityID>

    init(snapshot: RecordSnapshot) {
        self.snapshot = snapshot
        retiredComponents = Set(snapshot.components.filter { $0.status == .ComponentStatus.retired }.map(\.id))
        rules = Dictionary(uniqueKeysWithValues: snapshot.maintenanceRules.map { ($0.id, $0) })
        var byRule: [EntityID: [Resolution]] = [:]
        for event in snapshot.events {
            if let id = event.ruleID, let outcome = Outcome.forLinkedEvent(kind: event.kind.rawValue) {
                byRule[id, default: []].append(Resolution(date: event.occurredOn, outcome: outcome))
            }
        }
        resolutions = byRule
    }

    public func status(_ rule: MaintenanceRule, today: CivilDate) -> RuleStatus {
        var result = evaluate(rule, today: today)
        if targetsRetiredComponent(rule) {
            result.phase = .notScheduled
            result.pending = nil
            result.currentOccurrenceIsDone = false
            result.transitions = []
        }
        return result
    }

    public func skipPreview(_ rule: MaintenanceRule, on date: CivilDate) -> SkipPreview? {
        guard status(rule, today: date).pending != nil else { return nil }
        let resolution = Resolution(date: .day(date), outcome: .skipped)
        return SkipPreview(actionDate: date, statusAfterSave: evaluate(rule, today: date, adding: resolution))
    }

    public func logPreview(_ rule: MaintenanceRule, on date: PartialDate, today: CivilDate) -> CivilDate? {
        guard !targetsRetiredComponent(rule) else { return nil }
        return evaluate(rule, today: today, adding: Resolution(date: date, outcome: .done)).pending?.opens
    }

    public func status(_ id: EntityID, today: CivilDate) throws -> RuleStatus {
        try status(rule(id), today: today)
    }

    public func previewLogging(_ id: EntityID, on date: PartialDate, today: CivilDate) throws -> CivilDate? {
        try logPreview(rule(id), on: date, today: today)
    }

    public func previewSkipping(_ id: EntityID, on date: CivilDate) throws -> SkipPreview {
        guard let preview = try skipPreview(rule(id), on: date) else { throw StoreError.skipNotAvailable }
        return preview
    }

    public func summary(today: CivilDate) -> NowSummary {
        let rules = snapshot.maintenanceRules.filter { $0.isActive && !targetsRetiredComponent($0) }.map {
            NowSummary.RuleInput(id: $0.id, title: $0.title, status: status($0, today: today))
        }
        let warranties = snapshot.warranties.compactMap { warranty -> NowSummary.WarrantyInput? in
            guard let ends = warranty.endsOn else { return nil }
            return NowSummary.WarrantyInput(id: warranty.id, title: warranty.provider ?? "Warranty", endsOn: ends.earliest)
        }
        return NowSummary.evaluated(rules: rules, warranties: warranties, today: today)
    }

    func notificationSources(today: CivilDate) -> [NotificationPlan.Source] {
        snapshot.maintenanceRules.filter { $0.isActive && !targetsRetiredComponent($0) }.map {
            NotificationPlan.Source(recordID: snapshot.property.id, ruleID: $0.id, title: $0.title, status: status($0, today: today))
        }
    }

    private func targetsRetiredComponent(_ rule: MaintenanceRule) -> Bool {
        guard case .component(let id) = rule.subject else { return false }
        return retiredComponents.contains(id)
    }

    private func rule(_ id: EntityID) throws -> MaintenanceRule {
        guard let rule = rules[id] else { throw StoreError.notFound }
        return rule
    }

    private func evaluate(_ rule: MaintenanceRule, today: CivilDate, adding resolution: Resolution? = nil) -> RuleStatus {
        var history = resolutions[rule.id] ?? []
        if let resolution { history.append(resolution) }
        return ScheduleEngine.status(schedule: Schedule(jsonText: rule.schedule), leadDays: rule.leadDays,
                                     resolutions: history, today: today)
    }
}
