import AsKeptCore
import SwiftUI

/// A reading of the maintenance engine. Logging, skipping, and reminders come later.
struct NowView: View {
    let property: PropertyScreenModel?
    let needsNewerApp: Bool
    @State private var summary: NowSummary?
    @State private var today: CivilDate?
    @AppStorage("remindersEnabled") private var remindersEnabled = true
    @AppStorage("reminderHour") private var reminderHour = 9
    @AppStorage("reminderMinute") private var reminderMinute = 0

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
        .task(id: refreshToken) {
            await reload()
            await scheduleReminders()
        }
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
            if summary.isHeld {
                Text(NowSummary.heldNotice)
            } else if summary.isAllClear {
                Text("All clear")
            }
            if let reminder = copyReminder(today: today) {
                Text(reminder)
                    .foregroundStyle(.secondary)
            }
            if !summary.needsAttention.isEmpty {
                Section(MaintenancePhrasing.phase(.overdue, count: summary.needsAttention.count)) {
                    ForEach(summary.needsAttention, id: \.ruleID) { item in
                        VStack(alignment: .leading) {
                            Text(item.title)
                            Text(item.phase.rawValue)
                                .font(.subheadline)
                                .foregroundStyle(.secondary)
                            if let property {
                                MaintenanceActions(property: property, ruleID: item.ruleID)
                            }
                        }
                    }
                }
            }
            if !summary.comingUp.isEmpty {
                Section(MaintenancePhrasing.phase(.upcoming, count: summary.comingUp.count)) {
                    ForEach(summary.comingUp, id: \.ruleID) { item in
                        VStack(alignment: .leading) {
                            Text(item.title)
                            if let property {
                                MaintenanceActions(property: property, ruleID: item.ruleID)
                            }
                        }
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

    private func copyReminder(today: CivilDate) -> String? {
        guard let snapshot = property?.snapshot,
              let created = snapshot.property.createdAt.civilDate(inTimeZone: snapshot.property.timeZone) else {
            return nil
        }
        let last = ExportLog.lastExport(snapshot.property.id)?.civilDate(inTimeZone: snapshot.property.timeZone)
        guard ExportFreshness.needsACopyReminder(lastExport: last, recordCreated: created, today: today) else {
            return nil
        }
        return "This record has not been copied out for 90 days. A copy is a file you keep. It is not shared with another device."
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

    private func scheduleReminders() async {
        guard needsNewerApp == false,
              let property,
              let snapshot = property.snapshot,
              let today = property.today() else { return }
        let sources = snapshot.maintenanceRules.filter(\.isActive).map { rule in
            NotificationPlan.Source(
                recordID: snapshot.property.id,
                ruleID: rule.id,
                title: rule.title,
                status: MaintenancePreview.status(rule: rule, snapshot: snapshot, today: today)
            )
        }
        await SystemReminders.apply(
            recordID: snapshot.property.id,
            planned: NotificationPlan.plan(sources: sources),
            enabled: remindersEnabled,
            hour: reminderHour,
            minute: reminderMinute,
            zone: snapshot.property.timeZone
        )
    }
}
