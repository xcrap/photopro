import Foundation
import UserNotifications

/// iOS's notifications, as `AlertStore` needs them. The tests use one of their own.
@MainActor
protocol AlertCenter {
    /// `nil` until the user has been asked.
    func isAllowed() async -> Bool?
    /// Asks once. After a first answer iOS returns the same one without asking.
    func askPermission() async -> Bool
    /// Makes `alerts` the only ones waiting to be sent.
    func schedule(_ alerts: [PlannedAlert]) async
}

struct SystemAlertCenter: AlertCenter {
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

    func schedule(_ alerts: [PlannedAlert]) async {
        let wanted = Set(alerts.map(\.id))
        let waiting = await center.pendingNotificationRequests().map(\.identifier)
        center.removePendingNotificationRequests(withIdentifiers: waiting.filter { !wanted.contains($0) })
        for alert in alerts {
            // A newer plan has taken over: it must not find this one's alerts added behind it.
            guard !Task.isCancelled else { return }
            let content = UNMutableNotificationContent()
            content.title = alert.title
            content.body = alert.body
            content.sound = .default
            content.userInfo = AlertRouter.userInfo(for: alert.target)
            // An interval is an instant, whatever time zone the iPhone travels to. It must be positive.
            let trigger = UNTimeIntervalNotificationTrigger(timeInterval: max(1, alert.fireDate.timeIntervalSinceNow), repeats: false)
            // The same identifier replaces the alert planned from an older forecast.
            try? await center.add(UNNotificationRequest(identifier: alert.id, content: content, trigger: trigger))
        }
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
