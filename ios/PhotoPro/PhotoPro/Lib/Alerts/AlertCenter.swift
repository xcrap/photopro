import CoreLocation
import UserNotifications

/// iOS's notifications, as `AlertStore` needs them. The tests use one of their own.
@MainActor
protocol AlertCenter {
    /// `nil` until the user has been asked.
    func isAllowed() async -> Bool?
    /// Asks once. After a first answer iOS returns the same one without asking.
    func askPermission() async -> Bool
    /// Makes `alerts` the only ones waiting to be sent.
    /// - Throws: CancellationError if interrupted before changing pending requests.
    /// - Returns: those iOS has taken.
    func schedule(_ alerts: [PlannedAlert]) async throws -> [PlannedAlert]
}

struct SystemAlertCenter: AlertCenter {
    /// Counts the plans: those of the app and of its background run can overlap.
    private static var plans = 0

    private var center: UNUserNotificationCenter { .current() }

    func isAllowed() async -> Bool? {
        switch await center.notificationSettings().authorizationStatus {
        case .notDetermined: nil
        case .denied: false
        default: true
        }
    }

    func askPermission() async -> Bool {
        (try? await center.requestAuthorization(options: [.alert, .sound])) ?? false
    }

    func schedule(_ alerts: [PlannedAlert]) async throws -> [PlannedAlert] {
        try Task.checkCancellation()
        Self.plans += 1
        let plan = Self.plans
        await removeOldOnes()
        let wanted = Set(alerts.map(\.id))
        let waiting = await center.pendingNotificationRequests().map(\.identifier)
        guard !Task.isCancelled, plan == Self.plans else { throw CancellationError() }
        // After changing the pending requests, always return any alerts iOS accepted, even on cancellation.
        center.removePendingNotificationRequests(withIdentifiers: waiting.filter { !wanted.contains($0) })
        var taken: [PlannedAlert] = []
        for alert in alerts {
            // A newer plan has taken over: it must not find this one's alerts added behind it.
            guard !Task.isCancelled, plan == Self.plans else { break }
            guard let delay = alert.delay(at: Date()) else { continue }
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.userInfo = AlertRouter.userInfo(for: alert.target)
            // An interval is an instant, whatever time zone the iPhone travels to.
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: delay, repeats: false)
            // The same identifier replaces the alert planned from an older forecast.
            if (try? await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger))) != nil {
                taken.append(alert)
            }
        }
        return taken
    }

    /// Takes sent alerts out of Notification Center once there is nothing left to go out for.
    private func removeOldOnes() async {
        let old = await center.deliveredNotifications().filter {
            AlertRouter.target(in: $0.request.content.userInfo).map { $0.time < Date(timeIntervalSinceNow: -6 * 3600) } ?? false
        }
        center.removeDeliveredNotifications(withIdentifiers: old.map(\.request.identifier))
    }
}

extension PlannedAlert {
    /// How long iOS must wait, which has to be positive. `nil` when it is well past due, as after iOS
    /// suspended the app halfway: "in 30 minutes" is no longer true then.
    func delay(at now: Date) -> TimeInterval? {
        let delay = fireDate.timeIntervalSince(now)
        return delay > -60 ? max(1, delay) : nil
    }
}

/// Following a tapped alert.
extension AlertTarget {
    /// The place to show for it, or `nil` to stay. A GPS position nearby stays: the alert was for wherever
    /// the iPhone is.
    func destination(saved: [SavedLocation], latitude: Double, longitude: Double, followsGPS: Bool) -> SavedLocation? {
        guard let destination = saved.first(where: { $0.id == savedPlaceID }) ?? place,
              LocationKey.make(latitude: destination.latitude, longitude: destination.longitude)
                != LocationKey.make(latitude: latitude, longitude: longitude) else { return nil }
        let distance = CLLocation(latitude: latitude, longitude: longitude)
            .distance(from: CLLocation(latitude: destination.latitude, longitude: destination.longitude))
        return savedPlaceID == nil && followsGPS && distance < 20_000 ? nil : destination
    }
}

extension PlanningStore {
    /// The Night tab lists the coming meteor shower first. For an alert of an earlier day that is the one
    /// of its own evening.
    func showNight(of target: AlertTarget, in zone: TimeZone, now: Date = Date()) {
        refresh(at: now)
        today()
        if target.time < now { choose(target.time, in: zone) }
    }
}

/// Receives the taps on alerts, also the one that starts the app, and keeps the target until the tabs
/// are on screen to open it.
@MainActor
@Observable
final class AlertRouter: NSObject {
    private(set) var target: AlertTarget?

    private nonisolated static let targetKey = "target"

    nonisolated static func userInfo(for target: AlertTarget) -> [String: String] {
        guard let data = try? JSONEncoder().encode(target) else { return [:] }
        return [targetKey: String(decoding: data, as: UTF8.self)]
    }

    nonisolated static func target(in userInfo: [AnyHashable: Any]) -> AlertTarget? {
        guard let text = userInfo[targetKey] as? String else { return nil }
        return try? JSONDecoder().decode(AlertTarget.self, from: Data(text.utf8))
    }

    func open(_ target: AlertTarget) {
        self.target = target
    }

    func take() -> AlertTarget? {
        defer { target = nil }
        return target
    }
}

/// iOS calls these on the main thread. The versions with a completion handler call it there too, which
/// the async ones do not guarantee.
extension AlertRouter: UNUserNotificationCenterDelegate {
    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
        withCompletionHandler completionHandler: @escaping () -> Void
    ) {
        if response.actionIdentifier == UNNotificationDefaultActionIdentifier,
           let target = Self.target(in: response.notification.request.content.userInfo) {
            Task { @MainActor in self.open(target) }
        }
        completionHandler()
    }

    nonisolated func userNotificationCenter(
        _ center: UNUserNotificationCenter, willPresent notification: UNNotification,
        withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void
    ) {
        completionHandler([.banner, .list, .sound])
    }
}
