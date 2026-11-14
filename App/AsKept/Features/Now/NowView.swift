import AsKeptCore
import SwiftUI

/// A reading of the maintenance engine. Logging, skipping, and reminders come later.
struct NowView: View {
    let property: PropertyScreenModel?
    let needsNewerApp: Bool
    @State private var summary: NowSummary?
    @State private var today: CivilDate?

    var body: some View {
        Group {
            if needsNewerApp {
                ContentUnavailableView(
                    "This record needs a newer version of AsKept",
                    systemImage: "arrow.down.doc",
                    description: Text("This version will not open it, change it, or give maintenance guidance for it. The file is left as it is.")
                )
            } else if let summary, let today {
                list(summary, today: today)
            } else if property?.snapshot == nil {
                ContentUnavailableView("No property open", systemImage: "house")
            } else {
                ContentUnavailableView(
                    "Today is not available",
                    systemImage: "calendar.badge.exclamationmark",
                    description: Text("The property's time zone is not an IANA name, so this version will not guess a date.")
                )
            }
        }
        .navigationTitle("Now")
        .task(id: refreshToken) { await reload() }
    }

    private var refreshToken: String {
        let stamp = property?.snapshot?.property.updatedAt.isoText ?? ""
        let events = property?.snapshot?.events.count ?? 0
        return "\(stamp)#\(events)#\(needsNewerApp)"
    }

    @ViewBuilder
    private func list(_ summary: NowSummary, today: CivilDate) -> some View {
        List {
            Section {
                Text("Today at the property is \(today.isoText).")
                    .foregroundStyle(.secondary)
            }
            if summary.isAllClear {
                Text("All clear")
            }
            if !summary.needsAttention.isEmpty {
                Section("Needs attention") {
                    ForEach(summary.needsAttention, id: \.ruleID) { item in
                        Text(item.title)
                    }
                }
            }
            if !summary.comingUp.isEmpty {
                Section("Coming up") {
                    ForEach(summary.comingUp, id: \.ruleID) { item in
                        Text(item.title)
                    }
                }
            }
            if !summary.expiringWarranties.isEmpty {
                Section("Warranties") {
                    ForEach(summary.expiringWarranties, id: \.warrantyID) { item in
                        Text("\(item.title) ends \(item.endsOn.isoText)")
                    }
                }
            }
            if summary.hasUnsupportedRule {
                Text("A rule in this record cannot be evaluated by this version, so this is not all clear.")
            }
        }
    }

    private func reload() async {
        guard needsNewerApp == false, let property else {
            summary = nil
            today = nil
            return
        }
        today = property.today()
        summary = await property.summaryForToday()
    }
}
