import AsKeptCore

public struct SkipPreview: Hashable, Sendable {
    public let actionDate: CivilDate
    public let statusAfterSave: RuleStatus
}

/// Only the editable Store provides a maintenance reading to the app.
public struct RecordMaintenance: Sendable {
    let snapshot: RecordSnapshot

    public func status(_ id: EntityID, today: CivilDate) throws -> RuleStatus {
        try status(rule(id), today: today)
    }

    public func previewLogging(_ id: EntityID, on date: PartialDate, today: CivilDate) throws -> CivilDate? {
        let rule = try rule(id)
        return status(rule, today: today, adding: Resolution(date: date, outcome: .done)).pending?.opens
    }

    public func previewSkipping(_ id: EntityID, on date: CivilDate) throws -> SkipPreview {
        let rule = try rule(id)
        guard status(rule, today: date).pending != nil else { throw StoreError.skipNotAvailable }
        let resolution = Resolution(date: .day(date), outcome: .skipped)
        return SkipPreview(actionDate: date, statusAfterSave: status(rule, today: date, adding: resolution))
    }

    public func summary(today: CivilDate) -> NowSummary {
        let rules = snapshot.maintenanceRules.filter(\.isActive).map {
            NowSummary.RuleInput(id: $0.id, title: $0.title, status: status($0, today: today))
        }
        let warranties = snapshot.warranties.compactMap { warranty -> NowSummary.WarrantyInput? in
            guard let ends = warranty.endsOn else { return nil }
            return NowSummary.WarrantyInput(id: warranty.id, title: warranty.provider ?? "Warranty", endsOn: ends.earliest)
        }
        return NowSummary.evaluated(rules: rules, warranties: warranties, today: today)
    }

    func notificationSources(today: CivilDate) -> [NotificationPlan.Source] {
        snapshot.maintenanceRules.filter(\.isActive).map {
            NotificationPlan.Source(recordID: snapshot.property.id, ruleID: $0.id, title: $0.title, status: status($0, today: today))
        }
    }

    private func rule(_ id: EntityID) throws -> MaintenanceRule {
        guard let rule = snapshot.maintenanceRules.first(where: { $0.id == id }) else { throw StoreError.notFound }
        return rule
    }

    private func status(_ rule: MaintenanceRule, today: CivilDate, adding resolution: Resolution? = nil) -> RuleStatus {
        var resolutions = snapshot.events.compactMap { event -> Resolution? in
            guard event.ruleID == rule.id, let outcome = Outcome.forLinkedEvent(kind: event.kind.rawValue) else { return nil }
            return Resolution(date: event.occurredOn, outcome: outcome)
        }
        if let resolution { resolutions.append(resolution) }
        return ScheduleEngine.status(schedule: Schedule(jsonText: rule.schedule), leadDays: rule.leadDays,
                                     resolutions: resolutions, today: today)
    }
}
