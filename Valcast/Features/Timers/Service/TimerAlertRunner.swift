import AppKit
import UserNotifications
import os

/// The sound and the Notification Center banner a finished timer raises.
@MainActor
enum TimerAlertRunner {
    private static let log = Logger(subsystem: "com.rovapin.valcast", category: "Timers")

    static func playSound() {
        NSSound(named: "Glass")?.play()
    }

    /// Asks on the first timer, not at launch, so the prompt arrives when its reason is visible.
    static func requestAuthorization() {
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .notDetermined else {
                return
            }
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                log.error("Notification authorization failed: \(error.localizedDescription)")
            }
        }
    }

    static func post(title: String, body: String, id: UUID) {
        let content = UNMutableNotificationContent()
        content.title = title
        content.body = body
        let request = UNNotificationRequest(identifier: id.uuidString, content: content, trigger: nil)
        Task {
            do {
                try await UNUserNotificationCenter.current().add(request)
            } catch {
                log.error("Couldn't post timer notification: \(error.localizedDescription)")
            }
        }
    }
}
