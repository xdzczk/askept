import AsKeptCore
import SwiftUI
import UserNotifications

struct RuleList: View {
    let property: PropertyScreenModel
    @State private var adding = false
    @State private var message: String?

    var body: some View {
        List {
            ForEach(property.snapshot?.maintenanceRules ?? []) { rule in
                VStack(alignment: .leading, spacing: 4) {
                    Text(rule.title)
                    if let status = property.ruleStatus(rule) {
                        Text(line(status))
                            .font(.subheadline)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            Button("Add a rule") { adding = true }
                .accessibilityIdentifier("addRule")
        }
        .navigationTitle("Maintenance")
        .sheet(isPresented: $adding) {
            RuleForm(property: property) { draft in
                Task {
                    do {
                        try await property.addRule(draft)
                        adding = false
                    } catch {
                        message = Phrasing.message(for: error)
                    }
                }
            }
        }
        .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(message ?? "")
        }
    }

    private func line(_ status: RuleStatus) -> String {
        var parts: [String] = [MaintenancePhrasing.phase(status.phase, count: 1)]
        if let last = status.lastDone { parts.append(MaintenancePhrasing.lastDone(last)) }
        if let pending = status.pending { parts.append(MaintenancePhrasing.nextDue(pending.opens)) }
        return parts.joined(separator: " ")
    }
}

struct RuleForm: View {
    let property: PropertyScreenModel
    @State var draft = RuleDraft()
    var save: (RuleDraft) -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var message: String?

    var body: some View {
        NavigationStack {
            Form {
                TextField("Title", text: $draft.title)
                    .accessibilityIdentifier("ruleTitle")
                Picker("Subject", selection: $draft.subject) {
                    Text("The property").tag(SubjectRef.property)
                    ForEach(property.components) { component in
                        Text(component.name).tag(SubjectRef.component(component.id))
                    }
                }
                Picker("Kind of work", selection: $draft.kind) {
                    ForEach(["serviced", "inspected", "repaired", "replaced", "refinished", "modified", "other"], id: \.self) {
                        Text($0).tag($0)
                    }
                }
                Picker("Form", selection: $draft.form) {
                    Text("Since it was last done").tag(ScheduleForm.completion)
                    Text("On the calendar").tag(ScheduleForm.calendar)
                    Text("A season").tag(ScheduleForm.seasonal)
                }
                Button("Yearly preset") { draft = RuleDraft.preset("yearly") }
                TextField("Every", text: $draft.count)
                Picker("Unit", selection: $draft.unit) {
                    Text("days").tag(Schedule.Interval.Unit.day)
                    Text("weeks").tag(Schedule.Interval.Unit.week)
                    Text("months").tag(Schedule.Interval.Unit.month)
                    Text("years").tag(Schedule.Interval.Unit.year)
                }
                TextField("Start YYYY-MM-DD", text: $draft.start)
                if draft.form != .completion {
                    TextField("Early window, days", text: $draft.earlyDays)
                }
                TextField("Lead, days", text: $draft.leadDays)
                if draft.form == .seasonal {
                    TextField("Window from MM-DD", text: $draft.windowFrom)
                    TextField("Window to MM-DD", text: $draft.windowTo)
                }
                TextField("When was this last done?", text: $draft.lastDone)
                Picker("Precision of that date", selection: $draft.lastDonePrecision) {
                    Text("Year").tag(DatePrecision.year)
                    Text("Month").tag(DatePrecision.month)
                    Text("Day").tag(DatePrecision.day)
                }
                TextField("Instructions", text: $draft.instructions, axis: .vertical)
            }
            .navigationTitle("Rule")
            .toolbar {
                ToolbarItem(placement: .cancellationAction) { Button("Cancel") { dismiss() } }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { commit() }
                        .accessibilityIdentifier("saveRule")
                }
            }
            .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func commit() {
        do {
            _ = try draft.schedule()
            _ = try draft.lead()
            _ = try draft.recordedLastDone()
            save(draft)
        } catch {
            message = Phrasing.message(for: error)
        }
    }
}

struct MaintenanceActions: View {
    let property: PropertyScreenModel
    var ruleID: EntityID
    @State private var confirming = false
    @State private var logging = false
    @State private var date = ""
    @State private var message: String?

    var body: some View {
        if let snapshot = property.snapshot,
           let rule = snapshot.maintenanceRules.first(where: { $0.id == ruleID }),
           let today = property.today() {
            let next = MaintenancePreview.afterSkipping(rule: rule, snapshot: snapshot, today: today)
            HStack {
                Button("Log") { logging = true }
                    .accessibilityIdentifier("log-\(ruleID.rawValue)")
                if MaintenancePreview.canSkip(rule: rule, snapshot: snapshot, today: today) {
                    Button("Skip") { confirming = true }
                        .accessibilityIdentifier("skip-\(ruleID.rawValue)")
                }
            }
            .confirmationDialog("Skip \(rule.title)?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Skip") { Task { await skip(today: today) } }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let next {
                    Text("Next due \(next.isoText). The last time it was done does not change.")
                } else {
                    Text("This occurrence will be recorded as skipped. The last time it was done does not change.")
                }
            }
            .sheet(isPresented: $logging) {
                NavigationStack {
                    Form {
                        TextField("Date YYYY-MM-DD", text: $date)
                        if let preview = preview(rule: rule, today: today) {
                            Text("Next due \(preview.isoText).")
                        }
                    }
                    .navigationTitle(rule.title)
                    .toolbar {
                        ToolbarItem(placement: .cancellationAction) { Button("Cancel") { logging = false } }
                        ToolbarItem(placement: .confirmationAction) {
                            Button("Save") { Task { await log(rule: rule, today: today) } }
                        }
                    }
                }
            }
            .alert("Could not save", isPresented: Binding(get: { message != nil }, set: { if !$0 { message = nil } })) {
                Button("OK", role: .cancel) {}
            } message: {
                Text(message ?? "")
            }
        }
    }

    private func preview(rule: MaintenanceRule, today: CivilDate) -> CivilDate? {
        guard let snapshot = property.snapshot, let occurred = PartialDate(isoText: date) else { return nil }
        return MaintenancePreview.afterLogging(rule: rule, snapshot: snapshot, on: occurred, today: today)
    }

    private func log(rule: MaintenanceRule, today: CivilDate) async {
        guard let occurred = PartialDate(isoText: date) else {
            message = FormError.date.message
            return
        }
        do {
            try await property.logMaintenance(ruleID: rule.id, on: occurred, title: nil)
            logging = false
        } catch {
            message = Phrasing.message(for: error)
        }
    }

    private func skip(today: CivilDate) async {
        do {
            try await property.skip(ruleID: ruleID, today: today)
        } catch {
            message = Phrasing.message(for: error)
        }
    }
}

enum SystemReminders {
    static func apply(recordID: EntityID, planned: [PlannedNotification], enabled: Bool, hour: Int, minute: Int, zone: String) async {
        let center = UNUserNotificationCenter.current()
        let pending = await center.pendingNotificationRequests()
        let prefix = recordID.rawValue + "/"
        center.removePendingNotificationRequests(withIdentifiers: pending.map(\.identifier).filter { $0.hasPrefix(prefix) })
        let requests = ReminderSync.requests(from: planned, enabled: enabled, hour: hour, minute: minute)
        guard !requests.isEmpty else { return }
        _ = try? await center.requestAuthorization(options: [.alert, .sound])
        let timeZone = TimeZone(identifier: zone)
        for request in requests {
            let content = UNMutableNotificationContent()
            content.body = request.body
            var components = DateComponents()
            components.calendar = Calendar(identifier: .gregorian)
            components.timeZone = timeZone
            components.year = request.year
            components.month = request.month
            components.day = request.day
            components.hour = request.hour
            components.minute = request.minute
            let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
            let notification = UNNotificationRequest(identifier: request.identifier, content: content, trigger: trigger)
            try? await center.add(notification)
        }
    }
}

extension MaintenanceRule: Identifiable {}
