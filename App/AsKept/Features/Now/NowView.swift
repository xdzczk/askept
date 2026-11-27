import AsKeptCore
import SwiftUI

struct NowView: View {
    let property: PropertyScreenModel?
    let needsNewerApp: Bool
    var openSettings: () -> Void = {}
    #if os(iOS)
    @State private var logging = false
    #endif
    @AppStorage(ExportLog.revisionKey) private var exportRevision = 0

    var body: some View {
        Group {
            if needsNewerApp {
                NewerRecordPage()
            } else if let property, let snapshot = property.snapshot {
                if property.isHeld {
                    List {
                        HStack(alignment: .top, spacing: RecordSpacing.row) {
                            Image(systemName: "lock.circle")
                                .foregroundStyle(BrandColor.warning)
                                .accessibilityHidden(true)
                            Text(Phrasing.heldMaintenanceNotice)
                                .accessibilityIdentifier("heldMaintenanceNotice")
                        }
                        .recordRowSurface()
                        identity(snapshot, today: nil)
                        if let today = property.today() { copyReminder(snapshot, today: today) }
                    }
                    .recordList()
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
        .recordInlineTitle()
        #if os(iOS)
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
        #endif
    }

    private func overview(_ property: PropertyScreenModel, snapshot: RecordSnapshot, summary: NowSummary, today: CivilDate) -> some View {
        List {
            identity(snapshot, today: today)
            if summary.isAllClear {
                Section {
                    RecordStatus(title: Text("All clear"), icon: "checkmark.circle.fill", color: BrandColor.positive)
                        .recordRowSurface()
                    if snapshot.maintenanceRules.isEmpty && snapshot.warranties.isEmpty {
                        Text("Maintenance and warranty dates will appear here as you add them.")
                            .foregroundStyle(BrandColor.secondaryText)
                            .recordRowSurface()
                    }
                }
            }
            items("Needs attention", summary.needsAttention, property: property, actionable: true)
            items("Coming up", summary.comingUp, property: property)
            if !summary.expiringWarranties.isEmpty {
                Section("Expiring warranties") {
                    ForEach(summary.expiringWarranties, id: \.warrantyID) { item in
                        if let warranty = snapshot.warranties.first(where: { $0.id == item.warrantyID }),
                           let date = warranty.endsOn {
                            NavigationLink {
                                WarrantyDetail(property: property, id: warranty.id)
                            } label: {
                                RecordRow(title: Text(property.subjectTitle(.component(warranty.componentID)))) {
                                    Text("\(warranty.provider ?? String(localized: "Warranty")) ends \(RecordDate.label(date))")
                                }
                            }
                            .recordRowSurface()
                        }
                    }
                }
            }
            if summary.hasUnsupportedRule {
                RecordStatus(title: Text("Some maintenance dates could not be evaluated."),
                             icon: "exclamationmark.circle", color: BrandColor.warning)
                    .recordRowSurface()
            }
            copyReminder(snapshot, today: today)
            #if os(macOS)
            RecentHistory(property: property)
            #endif
        }
        .recordList()
    }

    private func identity(_ snapshot: RecordSnapshot, today: CivilDate?) -> some View {
        RecordHeading(title: snapshot.property.name, compact: true) {
            if let today { Text(RecordDate.label(.day(today))) }
        }
        .accessibilityIdentifier("nowPropertyHeading")
        .recordHeadingRow()
    }

    @ViewBuilder
    private func items(
        _ title: LocalizedStringKey, _ rows: [NowItem], property: PropertyScreenModel, actionable: Bool = false
    ) -> some View {
        if !rows.isEmpty {
            Section {
                ForEach(rows, id: \.ruleID) { item in
                    let tint = actionable || item.phase == .dueSoon ? BrandColor.warning : BrandColor.accent
                    let icon = actionable ? "clock.badge.exclamationmark" : "calendar"
                    let rule = property.snapshot?.maintenanceRules.first(where: { $0.id == item.ruleID })
                    VStack(alignment: .leading, spacing: RecordSpacing.tight) {
                        NavigationLink {
                            RuleDetail(property: property, id: item.ruleID)
                        } label: {
                            HStack(alignment: .top, spacing: RecordSpacing.label) {
                                Image(systemName: icon)
                                    .foregroundStyle(tint)
                                    .accessibilityHidden(true)
                                    .padding(.top, RecordSpacing.tight)
                                RecordRow(title: Text(item.title)) {
                                    Text(MaintenancePhrasing.status(item.phase, occurrence: item.occurrence))
                                        .foregroundStyle(tint)
                                    if let rule, rule.subject != .property {
                                        Text(property.subjectTitle(rule.subject))
                                            .font(.caption).foregroundStyle(BrandColor.tertiaryText)
                                    }
                                }
                            }
                        }
                        if actionable {
                            MaintenanceActions(property: property, ruleID: item.ruleID, secondarySkip: true)
                                .padding(.bottom, RecordSpacing.tight)
                        }
                    }
                    .recordRowSurface()
                }
            } header: {
                RecordSectionHeading(title: Text(title))
            }
        }
    }

    @ViewBuilder
    private func copyReminder(_ snapshot: RecordSnapshot, today: CivilDate) -> some View {
        if copyIsDue(snapshot, today: today, revision: exportRevision) {
            Section("Copies") {
                RecordRow(title: Text("Make a fresh copy of this property")) {
                    Text("It has been at least 90 days since this property was created or last exported here.")
                }
                .recordRowSurface()
                Button("Open copy settings", systemImage: "externaldrive", action: openSettings)
                    .recordRowSurface()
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
