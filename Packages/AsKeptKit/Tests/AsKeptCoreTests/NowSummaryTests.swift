import AsKeptCore
import Testing

struct NowFile: Decodable {
    struct Scenario: Decodable {
        var name: String
        var today: String
        var held: Bool
        var rules: [Rule]
        var warranties: [Warranty]
        var needsAttention: [String]
        var comingUp: [String]
        var expiringWarranties: [String]
        var hasUnsupportedRule: Bool
        var isAllClear: Bool
    }

    struct Rule: Decodable {
        var id: String
        var title: String
        var phase: String
        var opens: String?
        var closes: String?
    }

    struct Warranty: Decodable {
        var id: String
        var title: String
        var endsOn: String
    }

    var notice: String
    var comingUpWithinDays: Int
    var warrantyHorizonDays: Int
    var scenarios: [Scenario]
}

struct NowSummaryTests {
    @Test func summariesMatchVectors() throws {
        let file = try SpecVectors.load("now.json", from: "schedules", as: NowFile.self)
        #expect(NowSummary.heldNotice == file.notice)
        #expect(NowSummary.comingUpWithinDays == file.comingUpWithinDays)
        #expect(NowSummary.warrantyHorizonDays == file.warrantyHorizonDays)

        for scenario in file.scenarios {
            let summary = try summary(scenario)
            #expect(summary.isHeld == scenario.held, "\(scenario.name) held")
            #expect(summary.isAllClear == scenario.isAllClear, "\(scenario.name) clear")
            #expect(summary.hasUnsupportedRule == scenario.hasUnsupportedRule, "\(scenario.name) unsupported")
            #expect(summary.needsAttention.map(\.title) == scenario.needsAttention, "\(scenario.name) attention")
            #expect(summary.comingUp.map(\.title) == scenario.comingUp, "\(scenario.name) coming")
            #expect(summary.expiringWarranties.map(\.title) == scenario.expiringWarranties, "\(scenario.name) warranties")
            if scenario.held {
                #expect(summary.needsAttention.isEmpty, "\(scenario.name) no attention")
                #expect(summary.comingUp.isEmpty, "\(scenario.name) no coming")
                #expect(summary.isAllClear == false, "\(scenario.name) not clear")
            }
        }
    }

    private func summary(_ scenario: NowFile.Scenario) throws -> NowSummary {
        if scenario.held {
            return NowSummary.held()
        }
        let today = try #require(CivilDate(isoText: scenario.today))
        let rules = try scenario.rules.map { rule in
            let id = try #require(EntityID(rule.id))
            let phase = try #require(RuleStatus.Phase(rawValue: rule.phase))
            let pending: Occurrence?
            if let opens = rule.opens, let closes = rule.closes {
                pending = Occurrence(
                    opens: try #require(CivilDate(isoText: opens)),
                    closes: try #require(CivilDate(isoText: closes))
                )
            } else {
                pending = nil
            }
            return NowSummary.RuleInput(
                id: id,
                title: rule.title,
                status: RuleStatus(
                    phase: phase,
                    pending: pending,
                    lastResolved: nil,
                    lastDone: nil,
                    currentOccurrenceIsDone: false,
                    transitions: []
                )
            )
        }
        let warranties = try scenario.warranties.map { warranty in
            NowSummary.WarrantyInput(
                id: try #require(EntityID(warranty.id)),
                title: warranty.title,
                endsOn: try #require(CivilDate(isoText: warranty.endsOn))
            )
        }
        return NowSummary.evaluated(rules: rules, warranties: warranties, today: today)
    }
}
