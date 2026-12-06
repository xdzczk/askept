import AsKeptCore
import AsKeptStore
import Foundation
import Observation
import UserNotifications

@MainActor
protocol ReminderCenter {
    func pendingIdentifiers() async -> [String]
    func remove(_ identifiers: [String])
    func requestPermission() async throws -> Bool
    func add(_ request: ReminderRequest, timeZone: String) async throws
}

@MainActor
@Observable
final class ReminderScheduler {
    private let center: any ReminderCenter
    private(set) var lastProblem: String?
    private var lastWork: Task<Void, Never>?

    init(center: any ReminderCenter = SystemReminderCenter()) {
        self.center = center
    }

    /// Identifies only IDs in the format reserved for AsKept maintenance reminders.
    private func reminderRecordID(for identifier: String) -> EntityID? {
        let parts = identifier.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count == 4, let record = EntityID(String(parts[0])),
              EntityID(String(parts[1])) != nil,
              PhaseTransition.Kind(rawValue: String(parts[2])) != nil,
              CivilDate(isoText: String(parts[3])) != nil else { return nil }
        return record
    }

    func cancel(recordID: EntityID) async {
        await serialize {
            let pending = await self.center.pendingIdentifiers()
            self.center.remove(pending.filter { self.reminderRecordID(for: $0) == recordID })
        }
    }

    func refresh(library: RecordLibrary, now: Instant, enabled: Bool, hour: Int, minute: Int) async {
        await serialize {
            let center = self.center
            let planned = await Task.detached { () -> [(PlannedNotification, String, String)] in
                guard enabled else { return [] }
                let ids: [EntityID]
                do { ids = try library.recordIDs() }
                catch {
                    Diagnostics.failure("list records for reminders", error)
                    return []
                }

                var sources: [NotificationPlan.Source] = []
                var zones: [EntityID: String] = [:]
                for id in ids {
                    do {
                        guard let input = try library.open(id).notificationInput(at: now) else { continue }
                        sources += input.sources
                        zones[id] = input.timeZone
                    } catch {
                        // Without a reliable reading this record contributes no new requests.
                        // The old requests are removed below alongside any other obsolete reminders.
                        Diagnostics.failure("read reminders", error)
                        continue
                    }
                }
                let byRecord = Dictionary(grouping: sources, by: \.recordID)
                let titles = byRecord.mapValues { Dictionary(uniqueKeysWithValues: $0.map { ($0.ruleID, $0.title) }) }
                return NotificationPlan.plan(sources: sources).compactMap { item in
                    guard let zone = zones[item.recordID], let title = titles[item.recordID]?[item.ruleID] else { return nil }
                    return (item, zone, title)
                }
            }.value
            // Clear stale AsKept reminders even for held, unreadable, and removed
            // records. Other app notification identifiers are outside this format.
            let pending = await center.pendingIdentifiers()
            center.remove(pending.filter { self.reminderRecordID(for: $0) != nil })
            self.lastProblem = nil
            guard !planned.isEmpty else { return }
            do {
                guard try await center.requestPermission() else {
                    self.lastProblem = String(localized: "Allow AsKept notifications in system settings to receive reminders.")
                    return
                }
                let zones = Dictionary(uniqueKeysWithValues: planned.map { ($0.0.identifier, $0.1) })
                let titles = Dictionary(uniqueKeysWithValues: planned.map { ($0.0.identifier, $0.2) })
                let requests = ReminderSync.requests(from: planned.map(\.0), enabled: enabled,
                                                     hour: hour, minute: minute, titles: titles)
                for request in requests {
                    if let zone = zones[request.identifier] {
                        do { try await center.add(request, timeZone: zone) }
                        catch {
                            Diagnostics.failure("schedule reminder", error)
                            self.lastProblem = String(localized: "Some reminders could not be scheduled. AsKept will try again when it opens.")
                        }
                    }
                }
            } catch {
                Diagnostics.failure("notification permission", error)
                self.lastProblem = String(localized: "AsKept could not check notification permission.")
            }
        }
    }

    private func serialize(_ operation: @escaping @MainActor () async -> Void) async {
        let previous = lastWork
        let work = Task {
            await previous?.value
            await operation()
        }
        lastWork = work
        await work.value
    }
}

@MainActor
struct SystemReminderCenter: ReminderCenter {
    private var center: UNUserNotificationCenter { .current() }

    func pendingIdentifiers() async -> [String] { await center.pendingNotificationRequests().map(\.identifier) }

    func remove(_ identifiers: [String]) { center.removePendingNotificationRequests(withIdentifiers: identifiers) }

    func requestPermission() async throws -> Bool {
        try await center.requestAuthorization(options: [.alert, .sound])
    }

    func add(_ request: ReminderRequest, timeZone: String) async throws {
        let content = UNMutableNotificationContent()
        content.body = request.body
        content.sound = .default
        var components = DateComponents()
        components.calendar = Calendar(identifier: .gregorian)
        components.timeZone = TimeZone(identifier: timeZone)
        components.year = request.year
        components.month = request.month
        components.day = request.day
        components.hour = request.hour
        components.minute = request.minute
        let trigger = UNCalendarNotificationTrigger(dateMatching: components, repeats: false)
        try await center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: trigger))
    }
}
