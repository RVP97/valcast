import AppKit

/// Event-driven NSWorkspace observer for app focus, lifecycle, hide/unhide, and Mac sleep/wake.
@MainActor
final class IdleAppWorkspaceMonitor {
    enum Event: Sendable {
        case activate(bundleID: String)
        case deactivate(bundleID: String)
        case launch(bundleID: String, isHidden: Bool, isFrontmost: Bool)
        case terminate(bundleID: String)
        case hide(bundleID: String)
        case unhide(bundleID: String)
        case willSleep
        case didWake
    }

    private var tokens: [NotificationToken] = []
    private var onEvent: ((Event) -> Void)?

    var isRunning: Bool { !tokens.isEmpty }

    func start(onEvent: @escaping (Event) -> Void) {
        self.onEvent = onEvent
        guard tokens.isEmpty else { return }

        let center = NSWorkspace.shared.notificationCenter
        let ownBundleID = Bundle.main.bundleIdentifier

        let appEventMap: [(Notification.Name, @Sendable (NSRunningApplication) -> Event?)] = [
            (
                NSWorkspace.didActivateApplicationNotification,
                { app in
                    guard let id = app.bundleIdentifier, id != ownBundleID else { return nil }
                    return .activate(bundleID: id)
                }
            ),
            (
                NSWorkspace.didDeactivateApplicationNotification,
                { app in
                    guard let id = app.bundleIdentifier, id != ownBundleID else { return nil }
                    return .deactivate(bundleID: id)
                }
            ),
            (
                NSWorkspace.didLaunchApplicationNotification,
                { app in
                    guard app.activationPolicy == .regular,
                        let id = app.bundleIdentifier,
                        id != ownBundleID
                    else { return nil }
                    return .launch(bundleID: id, isHidden: app.isHidden, isFrontmost: app.isActive)
                }
            ),
            (
                NSWorkspace.didTerminateApplicationNotification,
                { app in
                    guard let id = app.bundleIdentifier, id != ownBundleID else { return nil }
                    return .terminate(bundleID: id)
                }
            ),
            (
                NSWorkspace.didHideApplicationNotification,
                { app in
                    guard let id = app.bundleIdentifier, id != ownBundleID else { return nil }
                    return .hide(bundleID: id)
                }
            ),
            (
                NSWorkspace.didUnhideApplicationNotification,
                { app in
                    guard let id = app.bundleIdentifier, id != ownBundleID else { return nil }
                    return .unhide(bundleID: id)
                }
            )
        ]

        for (name, builder) in appEventMap {
            let token = center.addObserver(
                forName: name, object: nil, queue: .main
            ) { [weak self] notification in
                guard
                    let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey]
                        as? NSRunningApplication,
                    let event = builder(app)
                else { return }
                Task { @MainActor [weak self] in
                    self?.onEvent?(event)
                }
            }
            tokens.append(NotificationToken(token, center: center))
        }

        let sleepToken = center.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onEvent?(.willSleep)
            }
        }
        tokens.append(NotificationToken(sleepToken, center: center))

        let wakeToken = center.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.onEvent?(.didWake)
            }
        }
        tokens.append(NotificationToken(wakeToken, center: center))
    }

    func stop() {
        tokens.removeAll()
        onEvent = nil
    }

    static func runningRegularApps() -> [IdleAppTracker.RunningAppDescriptor] {
        let ownBundleID = Bundle.main.bundleIdentifier
        let frontmostKey = NSWorkspace.shared.frontmostApplication?.bundleIdentifier.map(
            IdleAppRule.normalizeBundleID)
        var seen: Set<String> = []
        var descriptors: [IdleAppTracker.RunningAppDescriptor] = []

        for app in NSWorkspace.shared.runningApplications {
            guard app.activationPolicy == .regular,
                let bundleID = app.bundleIdentifier,
                bundleID != ownBundleID
            else { continue }
            let key = IdleAppRule.normalizeBundleID(bundleID)
            guard seen.insert(key).inserted else { continue }
            descriptors.append(
                IdleAppTracker.RunningAppDescriptor(
                    bundleID: bundleID,
                    isHidden: app.isHidden,
                    isFrontmost: app.isActive || key == frontmostKey))
        }
        return descriptors
    }
}
