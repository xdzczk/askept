import AsKeptCore
import AsKeptStore
import Foundation
import UserNotifications

@MainActor
protocol ReminderCenter {
    func pendingIdentifiers() async -> [String]
    func remove(_ identifiers: [String])
    func requestPermission() async -> Bool
    func add(_ request: ReminderRequest, timeZone: String) async
}

@MainActor
final class ReminderScheduler {
    private let center: any ReminderCenter
    private var lastWork: Task<Void, Never>?

    init(center: any ReminderCenter = SystemReminderCenter()) {
        self.center = center
    }

    func cancel(recordID: EntityID) async {
        await serialize {
            let prefix = recordID.rawValue + "/"
            self.center.remove(await self.center.pendingIdentifiers().filter { $0.hasPrefix(prefix) })
        }
    }

    func refresh(library: RecordLibrary, now: Instant, enabled: Bool, hour: Int, minute: Int) async {
        await serialize {
            let center = self.center
            let planned: [(PlannedNotification, String)]
            do {
                planned = try await Task.detached {
                    guard enabled else { return [(PlannedNotification, String)]() }
                    var sources: [NotificationPlan.Source] = []
                    var zones: [EntityID: String] = [:]
                    for record in try library.records() where record.mode == .editable {
                        let store = try library.open(record.id)
                        let next = try store.notificationSources(at: now)
                        if !next.isEmpty {
                            zones[record.id] = try store.snapshot().property.timeZone
                            sources += next
                        }
                    }
                    return NotificationPlan.plan(sources: sources).compactMap { item in
                        zones[item.recordID].map { (item, $0) }
                    }
                }.value
            } catch {
                return
            }
            let pending = await center.pendingIdentifiers()
            center.remove(pending.filter { EntityID(String($0.prefix { $0 != "/" })) != nil && $0.contains("/") })
            guard !planned.isEmpty, await center.requestPermission() else { return }
            let zones = Dictionary(uniqueKeysWithValues: planned.map { ($0.0.identifier, $0.1) })
            let requests = ReminderSync.requests(from: planned.map(\.0), enabled: enabled, hour: hour, minute: minute)
            for request in requests {
                if let zone = zones[request.identifier] { await center.add(request, timeZone: zone) }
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

    func requestPermission() async -> Bool {
        do { return try await center.requestAuthorization(options: [.alert, .sound]) }
        catch { return false }
    }

    func add(_ request: ReminderRequest, timeZone: String) async {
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
        do { try await center.add(UNNotificationRequest(identifier: request.identifier, content: content, trigger: trigger)) }
        catch { /* A foreground refresh retries scheduling. */ }
    }
}
