import AsKeptCore
import SwiftUI

struct NowView: View {
    let property: PropertyScreenModel?
    let needsNewerApp: Bool
    var openSettings: () -> Void = {}
    @State private var logging = false
    @AppStorage(ExportLog.revisionKey) private var exportRevision = 0

    var body: some View {
        Group {
            if needsNewerApp {
                NewerRecordPage()
            } else if let property, let snapshot = property.snapshot {
                if property.isHeld {
                    List {
                        Text(Phrasing.heldMaintenanceNotice)
                            .accessibilityIdentifier("heldMaintenanceNotice")
                        if let today = property.today() { copyReminder(snapshot, today: today) }
                    }
                } else if let summary = property.summaryForToday(), let today = property.today() {
                    overview(property, snapshot: snapshot, summary: summary, today: today)
                } else {
                    ContentUnavailableView(
                        "The property date is unavailable",
                        systemImage: "calendar.badge.exclamationmark",
                        description: Text("Check the time zone in the property details.")
                    )
                }
            } else {
                ProgressView("Opening the record")
            }
        }
        .navigationTitle("Now")
        .toolbar {
            if property?.canEdit == true {
                ToolbarItem(placement: .primaryAction) {
                    Button("Log an event", systemImage: "plus") { logging = true }
                }
            }
        }
        .sheet(isPresented: $logging) {
            if let property {
                EventForm(property: property, draft: property.newEventDraft(), title: "Log an event",
                          attachingAfterSave: true, save: { try await property.logEvent($0) })
            }
        }
    }

    private func overview(_ property: PropertyScreenModel, snapshot: RecordSnapshot, summary: NowSummary, today: CivilDate) -> some View {
        List {
            Section {
                VStack(alignment: .leading, spacing: 4) {
                    Text(snapshot.property.name).font(.title2.bold()).accessibilityAddTraits(.isHeader)
                    Text(RecordDate.label(.day(today))).foregroundStyle(.secondary)
                }
                if summary.isAllClear {
                    Label("All clear", systemImage: "checkmark.circle").font(.headline)
                    if snapshot.maintenanceRules.isEmpty && snapshot.warranties.isEmpty {
                        Text("Maintenance and warranty dates will appear here as you add them.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
            items("Needs attention", summary.needsAttention, property: property)
            items("Coming up", summary.comingUp, property: property)
            if !summary.expiringWarranties.isEmpty {
                Section("Expiring warranties") {
                    ForEach(summary.expiringWarranties, id: \.warrantyID) { item in
                        if let warranty = snapshot.warranties.first(where: { $0.id == item.warrantyID }),
                           let date = warranty.endsOn {
                            NavigationLink {
                                WarrantyDetail(property: property, id: warranty.id)
                            } label: {
                                VStack(alignment: .leading) {
                                    Text(property.subjectTitle(.component(warranty.componentID)))
                                    Text("\(warranty.provider ?? String(localized: "Warranty")) ends \(RecordDate.label(date))")
                                        .font(.subheadline).foregroundStyle(.secondary)
                                }
                            }
                        }
                    }
                }
            }
            if summary.hasUnsupportedRule {
                Label("Some maintenance dates could not be evaluated.", systemImage: "exclamationmark.circle")
            }
            copyReminder(snapshot, today: today)
        }
    }

    @ViewBuilder
    private func items(_ title: LocalizedStringKey, _ rows: [NowItem], property: PropertyScreenModel) -> some View {
        if !rows.isEmpty {
            Section(title) {
                ForEach(rows, id: \.ruleID) { item in
                    VStack(alignment: .leading, spacing: 8) {
                        NavigationLink {
                            RuleDetail(property: property, id: item.ruleID)
                        } label: {
                            VStack(alignment: .leading, spacing: 3) {
                                Text(item.title).font(.headline)
                                Text(MaintenancePhrasing.status(item.phase, occurrence: item.occurrence))
                                    .font(.subheadline).foregroundStyle(.secondary)
                            }
                        }
                        MaintenanceActions(property: property, ruleID: item.ruleID)
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func copyReminder(_ snapshot: RecordSnapshot, today: CivilDate) -> some View {
        if copyIsDue(snapshot, today: today, revision: exportRevision) {
            Section("Copies") {
                Label("Make a fresh copy of this property", systemImage: "externaldrive")
                Text("It has been at least 90 days since this property was created or last exported here.")
                    .font(.subheadline).foregroundStyle(.secondary)
                Button("Open copy settings", action: openSettings)
            }
        }
    }

    private func copyIsDue(_ snapshot: RecordSnapshot, today: CivilDate, revision: Int) -> Bool {
        let zone = snapshot.property.timeZone
        guard let created = snapshot.property.createdAt.civilDate(inTimeZone: zone) else { return false }
        let last = ExportLog.lastExport(snapshot.property.id)?.civilDate(inTimeZone: zone)
        return ExportFreshness.needsACopyReminder(lastExport: last, recordCreated: created, today: today)
    }
}
