import AsKeptCore
import AsKeptStore
import SwiftUI

struct RuleList: View {
    let property: PropertyScreenModel
    @State private var adding = false

    var body: some View {
        let rules = property.snapshot?.maintenanceRules ?? []
        List {
            if rules.isEmpty {
                ContentUnavailableView(
                    "No maintenance rules yet", systemImage: "calendar",
                    description: Text("Add a rule for work you expect to repeat.")
                )
            }
            ForEach(rules) { rule in RuleLink(property: property, rule: rule) }
            if property.canEdit {
                Button("Add maintenance rule", systemImage: "plus") { adding = true }
                    .accessibilityIdentifier("addRule")
            }
        }
        .recordList()
        .navigationTitle("Maintenance")
        .sheet(isPresented: $adding) {
            RuleForm(property: property, draft: RuleDraft(today: property.today()), save: property.addRule)
        }
    }
}

struct RuleForm: View {
    let property: PropertyScreenModel
    @State var draft: RuleDraft
    var existing: MaintenanceRule?
    var save: (RuleDraft) async throws -> Void
    @Environment(\.dismiss) private var dismiss
    @State private var working = false
    @State private var message: String?
    @FocusState private var titleFocused: Bool

    var body: some View {
        let history = existing.map { rule in property.snapshot?.events.filter { $0.ruleID == rule.id } ?? [] } ?? []
        NavigationStack {
            Form {
                Section("Work") {
                    TextField("Title", text: $draft.title, prompt: Text("Service the boiler"))
                        .focused($titleFocused)
                        .accessibilityIdentifier("ruleTitle")
                    if history.isEmpty {
                        SubjectPicker(property: property, subject: $draft.subject)
                    } else {
                        LabeledContent("Subject", value: property.subjectTitle(draft.subject))
                    }
                    Picker("Kind of work", selection: $draft.kind) {
                        ForEach(EventEntry.kinds.filter(Outcome.isWorkKind), id: \.self) {
                            Text(Vocabulary($0).map(EventEntry.label) ?? $0).tag($0)
                        }
                        if !Outcome.isWorkKind(draft.kind) {
                            Text(draft.kind).tag(draft.kind)
                        }
                    }
                    ContactPicker(property: property, selection: $draft.contactID)
                    TextField("Instructions", text: $draft.instructions, axis: .vertical)
                }
                Section("Schedule") {
                    Picker("How it repeats", selection: $draft.form) {
                        Text("Repeat after it is done").tag(ScheduleForm.completion)
                        Text("Stay on a fixed calendar").tag(ScheduleForm.calendar)
                        Text("During a season or window").tag(ScheduleForm.seasonal)
                    }
                    if draft.form == .seasonal {
                        TextField("Opens (MM-DD)", text: $draft.windowFrom).numericEntry(decimal: true)
                        TextField("Closes (MM-DD)", text: $draft.windowTo).numericEntry(decimal: true)
                    } else {
                        TextField("Repeat every", text: $draft.count).numericEntry()
                        Picker("Repeat unit", selection: $draft.unit) {
                            Text("Days").tag(Schedule.Interval.Unit.day)
                            Text("Weeks").tag(Schedule.Interval.Unit.week)
                            Text("Months").tag(Schedule.Interval.Unit.month)
                            Text("Years").tag(Schedule.Interval.Unit.year)
                        }
                    }
                    if draft.form != .completion {
                        TextField("Early window (days)", text: $draft.earlyDays,
                                  prompt: Text("Use suggested value")).numericEntry()
                        Text("Work inside this window can count toward the upcoming date.")
                            .font(.footnote).foregroundStyle(.secondary)
                    }
                    if let maximum = draft.reminderLimit, maximum <= 365 {
                        Picker("Remind me", selection: $draft.leadDays) {
                            ForEach(0...maximum, id: \.self) { days in
                                Text(days == 0 ? "On the due date" : "\(days) days before").tag(String(days))
                            }
                            if let value = Int(draft.leadDays), value > maximum {
                                Text("Choose up to \(maximum) days").tag(draft.leadDays)
                            }
                        }
                    } else {
                        TextField("Remind me (days before)", text: $draft.leadDays).numericEntry()
                    }
                    Toggle("Rule is active", isOn: $draft.isActive)
                }
                Section(draft.form == .completion ? "First due date (optional)" : "Starting date") {
                    PartialDateFields(draft: $draft.start, allowsPartial: false)
                }
                if existing == nil {
                    Section("When was this last done? (optional)") {
                        PartialDateFields(draft: $draft.lastDone)
                        Text("If entered, this becomes a history entry.").font(.footnote).foregroundStyle(.secondary)
                    }
                }
                Section("Schedule preview") {
                    preview(history)
                }
            }
            .recordForm()
            .disabled(working)
            .navigationTitle(existing == nil ? "New maintenance rule" : "Edit maintenance rule")
            .onChange(of: draft.reminderLimit) { _, limit in
                if let limit, let old = Int(draft.leadDays), old > limit { draft.leadDays = String(limit) }
            }
            .toolbar {
                ToolbarItem(placement: .cancellationAction) {
                    Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction).disabled(working)
                }
                ToolbarItem(placement: .confirmationAction) {
                    Button("Save") { commit() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(working || draft.title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                        .accessibilityIdentifier("saveRule")
                }
            }
            .alert("Could not save rule", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
            #if os(macOS)
            .onAppear { titleFocused = true }
            #endif
        }
        .interactiveDismissDisabled(working)
        #if os(macOS)
        // The schedule form is taller than the space under the title bar on a short window,
        // and Save then sits below the window. The cap keeps the buttons on screen.
        .frame(maxWidth: 520, maxHeight: 520)
        #endif
    }

    private func preview(_ history: [Event]) -> some View {
        Text(previewText(history)).accessibilityIdentifier("rulePreview")
    }

    private func previewText(_ history: [Event]) -> String {
        guard draft.isActive else { return String(localized: "This rule is paused.") }
        guard let today = property.today() else { return FormError.timeZone.message }
        do {
            let status = try draft.preview(today: today, pastEvents: history)
            if let pending = status.pending { return MaintenancePhrasing.nextDue(pending.opens) }
            return String(localized: "Record the first work or set a first due date to start this rule.")
        } catch { return Phrasing.message(for: error) }
    }

    private func commit() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await save(draft)
                dismiss()
            } catch { message = Phrasing.report(for: error) }
        }
    }
}

struct MaintenanceActions: View {
    let property: PropertyScreenModel
    let ruleID: EntityID
    var secondarySkip = false
    @State private var confirming = false
    @State private var pendingSkip: SkipPreview?
    @State private var logging = false
    @State private var skipping = false
    @State private var message: String?

    var body: some View {
        if property.canEdit, let snapshot = property.snapshot,
           let rule = snapshot.maintenanceRules.first(where: { $0.id == ruleID }),
           rule.isActive, Outcome.isWorkKind(rule.eventKind.rawValue),
           let today = property.today() {
            HStack {
                Button("Log work") { logging = true }
                    .accessibilityLabel("Log work for \(rule.title)")
                    .accessibilityIdentifier("log-\(ruleID.rawValue)")
                    .buttonStyle(.bordered)
                if let preview = property.skipPreview(ruleID: ruleID, on: today) {
                    if secondarySkip {
                        skipButton(rule, preview: preview)
                            .buttonStyle(.borderless)
                    } else {
                        skipButton(rule, preview: preview)
                            .buttonStyle(.bordered)
                    }
                }
            }
            .disabled(skipping)
            .confirmationDialog("Skip \(rule.title)?", isPresented: $confirming, titleVisibility: .visible) {
                Button("Skip occurrence") {
                    if let pendingSkip { skip(pendingSkip) }
                }
                Button("Cancel", role: .cancel) {}
            } message: {
                if let next = pendingSkip?.statusAfterSave.pending?.opens {
                    Text("Next due \(RecordDate.label(.day(next))). Your last recorded work stays the same.")
                } else {
                    Text("This occurrence is recorded as skipped. Your last recorded work stays the same.")
                }
            }
            .sheet(isPresented: $logging) {
                EventForm(
                    property: property, draft: eventDraft(rule), title: "Log maintenance",
                    attachingAfterSave: true, maintenanceRule: rule,
                    save: { try await property.logMaintenance(ruleID: ruleID, event: $0) }
                )
            }
            .alert("Could not skip occurrence", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        }
    }

    private func skipButton(_ rule: MaintenanceRule, preview: SkipPreview) -> some View {
        Button("Skip…") {
            pendingSkip = preview
            confirming = true
        }
        .accessibilityLabel("Skip occurrence for \(rule.title)")
        .accessibilityIdentifier("skip-\(ruleID.rawValue)")
    }

    private func eventDraft(_ rule: MaintenanceRule) -> EventDraft {
        var draft = property.newEventDraft(subject: rule.subject)
        draft.title = rule.title
        draft.kind = rule.eventKind.rawValue
        draft.contactID = rule.contactID
        return draft
    }

    private func skip(_ preview: SkipPreview) {
        guard !skipping else { return }
        skipping = true
        Task {
            defer { skipping = false }
            do { try await property.skip(ruleID: ruleID, today: preview.actionDate, expected: preview) }
            catch { message = Phrasing.report(for: error) }
        }
    }
}

struct RuleDetail: View {
    let property: PropertyScreenModel
    let id: EntityID
    @Environment(\.dismiss) private var dismiss
    @State private var editing = false
    @State private var deleting = false
    @State private var working = false
    @State private var message: String?

    var body: some View {
        if let rule = property.snapshot?.maintenanceRules.first(where: { $0.id == id }) {
            List {
                Section("Work") {
                    LabeledContent("For", value: property.subjectTitle(rule.subject))
                    LabeledContent("Work", value: EventEntry.label(rule.eventKind))
                    if let contact = property.snapshot?.contacts.first(where: { $0.id == rule.contactID }) {
                        NavigationLink {
                            ContactDetail(property: property, id: contact.id)
                        } label: { LabeledContent("Contact", value: contact.name) }
                    }
                    if let instructions = rule.instructions { Text(instructions) }
                }
                if let status = property.ruleStatus(rule) {
                    Section("Schedule") {
                        if rule.isActive {
                            Text(MaintenancePhrasing.status(status.phase, occurrence: status.pending))
                        } else {
                            Text("This rule is paused.")
                        }
                        if let lastDone = status.lastDone {
                            Text(MaintenancePhrasing.lastDone(lastDone))
                                .accessibilityIdentifier("ruleLastDone")
                        }
                        if let last = status.lastResolved, last.outcome == .skipped {
                            Text(MaintenancePhrasing.skipped(rule.title))
                        }
                        if rule.isActive { MaintenanceActions(property: property, ruleID: id) }
                    }
                }
                if property.canEdit {
                    Button("Delete rule…", role: .destructive) { deleting = true }
                }
            }
            .recordList()
            .disabled(working)
            .navigationTitle(rule.title)
            .toolbar {
                if property.canEdit, RuleDraft(rule) != nil {
                    Button("Edit rule") { editing = true }.disabled(working)
                }
            }
            .sheet(isPresented: $editing) {
                if let draft = RuleDraft(rule) {
                    RuleForm(property: property, draft: draft, existing: rule) { try await property.updateRule(id, draft: $0) }
                }
            }
            .confirmationDialog("Delete this maintenance rule?", isPresented: $deleting, titleVisibility: .visible) {
                Button("Delete rule", role: .destructive) { delete() }
                Button("Cancel", role: .cancel) {}
            } message: { Text("The work already recorded for this rule stays in the property history.") }
            .alert("Could not delete rule", isPresented: $message.isPresent) {
                Button("OK", role: .cancel) {}
            } message: { Text(message ?? "") }
        } else {
            ContentUnavailableView("Maintenance rule unavailable", systemImage: "calendar")
        }
    }

    private func delete() {
        guard !working else { return }
        working = true
        Task {
            defer { working = false }
            do {
                try await property.deleteRule(id)
                dismiss()
            } catch { message = Phrasing.report(for: error) }
        }
    }
}

private struct RuleLink: View {
    let property: PropertyScreenModel
    let rule: MaintenanceRule

    var body: some View {
        NavigationLink {
            RuleDetail(property: property, id: rule.id)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(rule.title)
                if let status = property.ruleStatus(rule) {
                    if rule.isActive {
                        Text(MaintenancePhrasing.status(status.phase, occurrence: status.pending))
                    } else {
                        Text("Paused")
                    }
                    if let last = status.lastDone { Text(MaintenancePhrasing.lastDone(last)) }
                }
            }
        }
        .accessibilityIdentifier("ruleRow")
    }
}

struct SubjectMaintenance: View {
    let property: PropertyScreenModel
    let subject: SubjectRef
    @State private var adding = false

    var body: some View {
        let rules = property.snapshot?.maintenanceRules.filter { $0.subject == subject } ?? []
        if !rules.isEmpty || property.canEdit {
            Section("Maintenance") {
                ForEach(rules) { rule in RuleLink(property: property, rule: rule) }
                if property.canEdit {
                    Button("Add maintenance rule", systemImage: "plus") { adding = true }
                }
            }
            .sheet(isPresented: $adding) {
                RuleForm(property: property, draft: RuleDraft(subject: subject, today: property.today()), save: property.addRule)
            }
        }
    }
}

extension MaintenanceRule: @retroactive Identifiable {}
