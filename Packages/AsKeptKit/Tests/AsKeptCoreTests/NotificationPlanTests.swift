import AsKeptCore
import Testing

struct NotificationFile: Decodable {
    struct Plan: Decodable {
        var sources: [Source]
        var notifications: [Item]
        var count: Int?
    }

    struct Source: Decodable {
        var recordID: String
        var ruleID: String
        var title: String
        var transitions: [Transition]
    }

    struct Transition: Decodable {
        var date: String
        var kind: String
    }

    struct Item: Decodable {
        var identifier: String
        var date: String
        var kind: String
        var sentence: String
    }

    var cap: Int
    var ordered: Plan
    var capped: Plan
}

struct NotificationPlanTests {
    @Test func plansMatchVectors() throws {
        let file = try SpecVectors.load("notifications.json", from: "schedules", as: NotificationFile.self)
        #expect(NotificationPlan.cap == file.cap)
        try expectPlan(file.ordered, count: file.ordered.notifications.count)
        try expectPlan(file.capped, count: try #require(file.capped.count))
    }

    private func expectPlan(_ plan: NotificationFile.Plan, count: Int) throws {
        let sources = try plan.sources.map { source in
            let transitions = try source.transitions.map { transition in
                PhaseTransition(
                    date: try #require(CivilDate(isoText: transition.date)),
                    kind: try #require(PhaseTransition.Kind(rawValue: transition.kind))
                )
            }
            return NotificationPlan.Source(
                recordID: try #require(EntityID(source.recordID)),
                ruleID: try #require(EntityID(source.ruleID)),
                title: source.title,
                status: RuleStatus(
                    phase: .upcoming,
                    pending: nil,
                    lastResolved: nil,
                    lastDone: nil,
                    currentOccurrenceIsDone: false,
                    transitions: transitions
                )
            )
        }
        let notifications = NotificationPlan.plan(sources: sources)
        #expect(notifications.count == count)
        #expect(notifications.count == plan.notifications.count)
        for (index, expected) in plan.notifications.enumerated() where index < notifications.count {
            let item = notifications[index]
            #expect(item.identifier == expected.identifier, "\(index)")
            #expect(item.date.isoText == expected.date, "\(index) date")
            #expect(item.kind.rawValue == expected.kind, "\(index) kind")
            #expect(item.sentence == expected.sentence, "\(index) sentence")
            #expect(item.identifier.hasPrefix(item.recordID.rawValue), "\(index) prefix")
        }
        let dates = notifications.map(\.date)
        #expect(dates == dates.sorted())
    }
}
