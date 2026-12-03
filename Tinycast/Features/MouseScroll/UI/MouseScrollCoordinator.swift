import AppKit
import Observation
import OSLog

private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Tinycast", category: "MouseScroll")

@MainActor
@Observable
final class MouseScrollCoordinator {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private unowned let core: AppCore

    @ObservationIgnored private var tap: MouseScrollTap?
    @ObservationIgnored private var workspaceToken: NotificationToken?
    @ObservationIgnored private var permissionRetryTask: Task<Void, Never>?

    private(set) var isTapActive = false

    init(settings: AppSettings, appIndex: AppIndex, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.core = core
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(Set(SettingsTab.mouseScroll.ownedCommands), settings.mouseScrollEnabled)
        guard settings.mouseScrollEnabled else {
            tearDown()
            return
        }
        installIfNeeded()
    }

    func applyConfiguration() {
        guard settings.mouseScrollEnabled else { return }
        if tap == nil {
            installIfNeeded()
            return
        }
        tap?.update(config: currentConfig())
    }

    func prepareForTermination() {
        tearDown()
    }

    // MARK: - Commands

    func toggleSmoothScrolling() {
        guard settings.mouseScrollEnabled else { return }
        settings.mouseScrollSmoothEnabled.toggle()
        if settings.mouseScrollSmoothEnabled {
            core.showMessage(String(localized: "Smooth Scrolling On"))
        } else {
            core.showMessage(String(localized: "Smooth Scrolling Off"), tone: .neutral)
        }
    }

    func toggleReverseScroll() {
        guard settings.mouseScrollEnabled else { return }
        settings.mouseScrollReverseVertical.toggle()
        if settings.mouseScrollReverseVertical {
            core.showMessage(String(localized: "Reverse Mouse Scroll On"))
        } else {
            core.showMessage(String(localized: "Reverse Mouse Scroll Off"), tone: .neutral)
        }
    }

    func toggleFrontmostAppPause() {
        guard settings.mouseScrollEnabled else { return }
        guard
            let app = NSWorkspace.shared.frontmostApplication,
            let bundleID = app.bundleIdentifier,
            bundleID != Bundle.main.bundleIdentifier
        else {
            core.showMessage(String(localized: "No frontmost app to pause"), tone: .neutral)
            return
        }

        let appName = app.localizedName ?? bundleID
        var rules = settings.mouseScrollAppRules
        let existingIndex = rules.firstIndex { $0.bundleID.lowercased() == bundleID.lowercased() }

        switch settings.mouseScrollExceptionMode {
        case .blocklist:
            if let index = existingIndex, rules[index].scope == .all {
                rules.remove(at: index)
                settings.mouseScrollAppRules = rules
                core.showMessage(String(localized: "Mouse Scroll resumed for \(appName)"))
            } else {
                if let index = existingIndex {
                    rules[index].scope = .all
                } else {
                    rules.append(MouseScrollAppRule(bundleID: bundleID, scope: .all))
                }
                settings.mouseScrollAppRules = rules
                core.showMessage(String(localized: "Mouse Scroll paused for \(appName)"), tone: .neutral)
            }
        case .allowlist:
            if let index = existingIndex {
                rules.remove(at: index)
                settings.mouseScrollAppRules = rules
                core.showMessage(String(localized: "Mouse Scroll paused for \(appName)"), tone: .neutral)
            } else {
                rules.append(MouseScrollAppRule(bundleID: bundleID, scope: .all))
                settings.mouseScrollAppRules = rules
                core.showMessage(String(localized: "Mouse Scroll resumed for \(appName)"))
            }
        }
    }

    // MARK: - Lifecycle

    private func installIfNeeded() {
        let frontmost = NSWorkspace.shared.frontmostApplication?.bundleIdentifier
        let activeTap = tap ?? MouseScrollTap()
        guard activeTap.install(config: currentConfig(), frontmostBundleID: frontmost) else {
            logger.warning("Mouse Scroll event tap could not be created; Accessibility grant may be missing.")
            isTapActive = false
            schedulePermissionRetry()
            return
        }
        permissionRetryTask?.cancel()
        permissionRetryTask = nil
        tap = activeTap
        isTapActive = true

        if workspaceToken == nil {
            let center = NSWorkspace.shared.notificationCenter
            let token = center.addObserver(
                forName: NSWorkspace.didActivateApplicationNotification,
                object: nil,
                queue: .main
            ) { [weak self] notification in
                let bundleID =
                    (notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?
                    .bundleIdentifier
                Task { @MainActor [weak self] in
                    self?.tap?.updateFrontmostBundleID(bundleID)
                }
            }
            workspaceToken = NotificationToken(token, center: center)
        }
    }

    private func schedulePermissionRetry() {
        guard permissionRetryTask == nil else { return }
        permissionRetryTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(2))
                guard let self, !Task.isCancelled, self.settings.mouseScrollEnabled else { break }
                guard Permissions.isAccessibilityTrusted() else { continue }
                self.permissionRetryTask = nil
                self.installIfNeeded()
                return
            }
            self?.permissionRetryTask = nil
        }
    }

    private func tearDown() {
        permissionRetryTask?.cancel()
        permissionRetryTask = nil
        workspaceToken = nil
        tap?.tearDown()
        tap = nil
        isTapActive = false
    }

    private func currentConfig() -> MouseScrollConfig {
        MouseScrollConfig(
            smoothEnabled: settings.mouseScrollSmoothEnabled,
            reverseVertical: settings.mouseScrollReverseVertical,
            reverseHorizontal: settings.mouseScrollReverseHorizontal,
            preset: settings.mouseScrollPreset,
            stepSize: settings.mouseScrollStepSize,
            durationMs: settings.mouseScrollDurationMs,
            accelerationPercent: settings.mouseScrollAccelerationPercent,
            horizontalModifier: settings.mouseScrollHorizontalModifier,
            boostModifier: settings.mouseScrollBoostModifier,
            boostMultiplier: settings.mouseScrollBoostMultiplier,
            bypassModifier: settings.mouseScrollBypassModifier,
            sideButtons: settings.mouseScrollSideButtons,
            middleClickAction: settings.mouseScrollMiddleClickAction,
            exceptionMode: settings.mouseScrollExceptionMode,
            appRules: settings.mouseScrollAppRules
        )
    }
}
