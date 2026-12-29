import AppKit
import UserNotifications

@MainActor
protocol Notifying: AnyObject {
    var open: ((UUID) -> Void)? { get set }
    func requestAccess()
    func post(session: UUID, title: String, body: String)
    func clear(session: UUID)
    func badge(_ count: Int)
}

@MainActor
final class SystemNotifier: NSObject, Notifying, UNUserNotificationCenterDelegate {
    var open: ((UUID) -> Void)?
    // The system traps when this is requested outside a packaged app.
    private lazy var center: UNUserNotificationCenter? =
        Bundle.main.bundleURL.pathExtension == "app" ? .current() : nil
    private var enabled: Bool { UserDefaults.standard.object(forKey: "notifications") as? Bool ?? true }

    func requestAccess() {
        guard enabled else { return }
        center?.delegate = self
        center?.requestAuthorization(options: [.alert, .sound]) { _, _ in }
    }

    func post(session: UUID, title: String, body: String) {
        guard enabled, let center else { return }
        center.delegate = self
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = String(body.prefix(240))
        if UserDefaults.standard.object(forKey: "notificationSound") as? Bool ?? true { content.sound = .default }
        content.userInfo = ["session": session.uuidString]
        center.add(UNNotificationRequest(identifier: session.uuidString, content: content, trigger: nil))
    }

    func clear(session: UUID) {
        center?.removeDeliveredNotifications(withIdentifiers: [session.uuidString])
    }

    func badge(_ count: Int) { NSApp?.dockTile.badgeLabel = count > 0 ? String(count) : nil }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            didReceive response: UNNotificationResponse) async {
        guard let text = response.notification.request.content.userInfo["session"] as? String,
              let id = UUID(uuidString: text) else { return }
        await MainActor.run {
            NSApp.activate(ignoringOtherApps: true)
            open?(id)
        }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter,
                                            willPresent notification: UNNotification) async -> UNNotificationPresentationOptions {
        [.banner, .sound]
    }
}
