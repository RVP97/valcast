import Foundation
import UserNotifications
import os

/// Posts the optional Notification Center alert shortly before a timed Keep Awake session ends.
@MainActor
enum KeepAwakeAlertRunner {
    private static let log = Logger(subsystem: "com.rovapin.valcast", category: "KeepAwake")

    /// Asks lazily only when the user starts a timed session with pre-end notifications enabled.
    static func requestAuthorization() {
        Task {
            let center = UNUserNotificationCenter.current()
            guard await center.notificationSettings().authorizationStatus == .notDetermined else {
                return
            }
            do {
                _ = try await center.requestAuthorization(options: [.alert, .sound])
            } catch {
                log.error("Keep Awake notification authorization failed: \(error.localizedDescription)")
            }
        }
    }

    static func postEndingSoon(minutes: Int) {
        let content = UNMutableNotificationContent()
        content.title = String(localized: "Keep Awake Ending Soon")
        content.body = String(localized: "Your session ends in \(minutes) min.")
        content.sound = .default
        let request = UNNotificationRequest(
            identifier: "keep-awake-ending-soon", content: content, trigger: nil)
        Task {
            do {
                try await UNUserNotificationCenter.current().add(request)
            } catch {
                log.error("Couldn't post Keep Awake notification: \(error.localizedDescription)")
            }
        }
    }
}
