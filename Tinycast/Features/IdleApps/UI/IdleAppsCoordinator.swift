import AppKit
import Foundation
import Observation
import OSLog

private let logger = Logger(subsystem: Bundle.main.bundleIdentifier ?? "Tinycast", category: "IdleApps")

/// Owns the per-app idle tracker, workspace observers, single-deadline scheduler, and commands.
@MainActor
@Observable
final class IdleAppsCoordinator {
    private(set) var snapshots: [String: IdleAppRuntimeSnapshot] = [:]
    private(set) var pausedAt: Date?
    private(set) var lastAutoQuitApp: IdleAppReopenRecord?

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private let paletteCoordinator: PaletteCoordinator
    @ObservationIgnored private unowned let core: AppCore

    @ObservationIgnored private var tracker = IdleAppTracker()
    @ObservationIgnored private let monitor = IdleAppWorkspaceMonitor()
    @ObservationIgnored private var scheduleTask: Task<Void, Never>?
    @ObservationIgnored private var scheduleGeneration: UInt64 = 0

    init(
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    // MARK: - Lifecycle

    func applyEnabled() {
        appIndex.setCommandsVisible(
            Set(SettingsTab.idleApps.ownedCommands), settings.idleAppsEnabled)
        guard settings.idleAppsEnabled else {
            tearDown()
            if core.palette.mode == .idleApps {
                core.palette.prepare(mode: .launcher)
            }
            return
        }
        applyConfiguration()
    }

    func applyConfiguration() {
        guard settings.idleAppsEnabled else { return }

        let now = Date.now
        syncPauseState(at: now)

        let rules = settings.idleAppsRules
        let hasEnabledRules = rules.contains(where: \.isEnabled)
        guard hasEnabledRules else {
            stopMonitoringAndTimer()
            tracker.reset()
            if settings.idleAppsPaused {
                tracker.handlePause(at: now)
                pausedAt = tracker.pausedAt
            }
            snapshots = [:]
            return
        }

        if !monitor.isRunning {
            tracker.seed(runningApps: IdleAppWorkspaceMonitor.runningRegularApps(), at: now)
            if settings.idleAppsPaused {
                tracker.handlePause(at: now)
                pausedAt = tracker.pausedAt
            }
            monitor.start { [weak self] event in
                self?.handleWorkspaceEvent(event)
            }
        }

        publishSnapshots()
        reschedule(now: now)
    }

    func prepareForTermination() {
        tearDown()
    }

    func mainAppStatus() -> MainAppStatus.IdleApps {
        MainAppStatus.IdleApps(
            snapshots: snapshots,
            pausedAt: pausedAt,
            lastAutoQuitApp: lastAutoQuitApp)
    }

    // MARK: - User Actions & Commands

    func showScreen() {
        guard requireEnabled() else { return }
        paletteCoordinator.showPalette(mode: .idleApps)
    }

    func openSettings() {
        core.settingsCoordinator.showSettings(tab: .idleApps)
    }

    func togglePause() {
        guard requireEnabled() else { return }
        settings.idleAppsPaused.toggle()
        applyConfiguration()
        if settings.idleAppsPaused {
            core.showMessage(String(localized: "Idle Apps Paused"), tone: .neutral)
        } else {
            core.showMessage(String(localized: "Idle Apps Resumed"))
        }
    }

    func runCheckNow(announceIfNone: Bool = true) {
        guard requireEnabled() else { return }
        if !monitor.isRunning, settings.idleAppsRules.contains(where: \.isEnabled) {
            applyConfiguration()
        }
        let acted = evaluateDueActions(manual: true)
        if !acted, announceIfNone {
            if settings.idleAppsPaused {
                core.showMessage(String(localized: "Idle Apps is paused"), tone: .neutral)
            } else {
                core.showMessage(
                    String(localized: "No apps are past their idle timeout"), tone: .neutral)
            }
        }
    }

    func hideIdleAppsNow() {
        guard requireEnabled() else { return }
        let now = Date.now
        if !monitor.isRunning {
            tracker.seed(runningApps: IdleAppWorkspaceMonitor.runningRegularApps(), at: now)
        }

        let candidates = IdleAppScheduler.immediateHideCandidates(
            rules: settings.idleAppsRules,
            tracker: tracker,
            selfBundleID: Bundle.main.bundleIdentifier)

        var hiddenNames: [String] = []
        for rule in candidates {
            if let protection = IdleAppSafetyInspector.protectionReason(
                forBundleID: rule.bundleID,
                skipAudio: settings.idleAppsSkipAudioApps,
                skipFullscreen: settings.idleAppsSkipFullscreenApps)
            {
                tracker.markProtected(
                    bundleID: rule.bundleID,
                    reason: protection,
                    until: now.addingTimeInterval(IdleAppsBounds.protectionRecheckInterval))
                continue
            }

            switch IdleAppRunner.perform(.hide, bundleID: rule.bundleID, now: now) {
            case .hidden(let appName):
                tracker.markActedHide(bundleID: rule.bundleID)
                hiddenNames.append(appName)
            case .alreadyHidden:
                tracker.markActedHide(bundleID: rule.bundleID)
            case .frontmost:
                tracker.handleActivate(bundleID: rule.bundleID, at: now)
            case .notRunning:
                tracker.handleTerminate(bundleID: rule.bundleID)
            case .quitRequested, .terminationRefused:
                break
            }
        }

        publishSnapshots()
        reschedule(now: now)

        if hiddenNames.isEmpty {
            core.showMessage(String(localized: "No idle apps to hide"), tone: .neutral)
        } else if hiddenNames.count == 1, let name = hiddenNames.first {
            core.showMessage(String(localized: "Hid \(name)"))
        } else {
            core.showMessage(String(localized: "Hid \(hiddenNames.count) idle apps"))
        }
    }

    func reopenLastAutoQuitApp() {
        guard requireEnabled() else { return }
        guard let record = lastAutoQuitApp else {
            core.showMessage(String(localized: "No recently auto-quit app to reopen"), tone: .neutral)
            return
        }
        Task { @MainActor [weak self] in
            let opened = await IdleAppRunner.reopen(record)
            guard let self else { return }
            if opened {
                if self.lastAutoQuitApp == record {
                    self.lastAutoQuitApp = nil
                }
                self.core.showMessage(String(localized: "Reopened \(record.appName)"))
            } else {
                self.core.showMessage(
                    String(localized: "Could not reopen \(record.appName)"), tone: .danger)
            }
        }
    }

    func actNow(rule: IdleAppRule) {
        guard requireEnabled() else { return }
        let now = Date.now
        switch IdleAppRunner.perform(rule.action, bundleID: rule.bundleID, now: now) {
        case .hidden(let appName):
            tracker.markActedHide(bundleID: rule.bundleID)
            core.showMessage(String(localized: "Hid \(appName)"))
        case .quitRequested(let record):
            lastAutoQuitApp = record
            tracker.handleUnhide(bundleID: rule.bundleID, at: now)
            core.showMessage(String(localized: "Quit \(record.appName)"))
        case .terminationRefused:
            tracker.markTerminationRefused(bundleID: rule.bundleID, at: now)
            core.showMessage(
                String(localized: "App declined to quit — check for unsaved changes"), tone: .neutral)
        case .frontmost:
            tracker.handleActivate(bundleID: rule.bundleID, at: now)
            core.showMessage(String(localized: "Cannot act on the active app"), tone: .neutral)
        case .alreadyHidden:
            tracker.markActedHide(bundleID: rule.bundleID)
            core.showMessage(String(localized: "App is already hidden"), tone: .neutral)
        case .notRunning:
            tracker.handleTerminate(bundleID: rule.bundleID)
            core.showMessage(String(localized: "App is not running"), tone: .neutral)
        }
        publishSnapshots()
        reschedule(now: now)
    }

    func openApp(bundleID: String) {
        Task { @MainActor in
            _ = await IdleAppRunner.activateOrLaunch(bundleID: bundleID)
        }
    }

    func toggleRuleEnabled(bundleID: String) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        var rules = settings.idleAppsRules
        guard let index = rules.firstIndex(where: { $0.id == key }) else { return }
        rules[index].isEnabled.toggle()
        settings.idleAppsRules = rules
        applyConfiguration()
    }

    // MARK: - Event handling & scheduling

    private func handleWorkspaceEvent(_ event: IdleAppWorkspaceMonitor.Event) {
        guard settings.idleAppsEnabled else { return }
        let now = Date.now

        switch event {
        case .activate(let bundleID):
            tracker.handleActivate(bundleID: bundleID, at: now)
        case .deactivate(let bundleID):
            tracker.handleDeactivate(bundleID: bundleID, at: now)
        case .launch(let bundleID, let isHidden, let isFrontmost):
            tracker.handleLaunch(
                bundleID: bundleID, isHidden: isHidden, isFrontmost: isFrontmost, at: now)
        case .terminate(let bundleID):
            tracker.handleTerminate(bundleID: bundleID)
        case .hide(let bundleID):
            tracker.handleHide(bundleID: bundleID)
        case .unhide(let bundleID):
            tracker.handleUnhide(bundleID: bundleID, at: now)
        case .willSleep:
            tracker.handleWillSleep(at: now)
            cancelSchedule()
            return
        case .didWake:
            tracker.handleDidWake(at: now)
        }

        publishSnapshots()
        reschedule(now: now)
    }

    @discardableResult
    private func evaluateDueActions(manual: Bool) -> Bool {
        guard settings.idleAppsEnabled, !settings.idleAppsPaused, !tracker.isAsleep else {
            cancelSchedule()
            return false
        }

        let now = Date.now
        let due = IdleAppScheduler.dueActions(
            rules: settings.idleAppsRules,
            tracker: tracker,
            now: now,
            isPaused: settings.idleAppsPaused,
            selfBundleID: Bundle.main.bundleIdentifier)

        var hiddenEvents: [(name: String, elapsed: TimeInterval)] = []
        var quitEvents: [(name: String, elapsed: TimeInterval)] = []

        for item in due {
            if let protection = IdleAppSafetyInspector.protectionReason(
                forBundleID: item.rule.bundleID,
                skipAudio: settings.idleAppsSkipAudioApps,
                skipFullscreen: settings.idleAppsSkipFullscreenApps)
            {
                tracker.markProtected(
                    bundleID: item.rule.bundleID,
                    reason: protection,
                    until: now.addingTimeInterval(IdleAppsBounds.protectionRecheckInterval))
                logger.debug(
                    "Deferred \(item.rule.bundleID, privacy: .public) due to \(protection.rawValue, privacy: .public)"
                )
                continue
            }

            switch IdleAppRunner.perform(item.rule.action, bundleID: item.rule.bundleID, now: now) {
            case .hidden(let appName):
                tracker.markActedHide(bundleID: item.rule.bundleID)
                hiddenEvents.append((appName, item.idleDuration))
            case .quitRequested(let record):
                lastAutoQuitApp = record
                // Reset idle window until `didTerminate` arrives in case the user cancels a save sheet.
                tracker.handleUnhide(bundleID: item.rule.bundleID, at: now)
                quitEvents.append((record.appName, item.idleDuration))
            case .terminationRefused:
                tracker.markTerminationRefused(bundleID: item.rule.bundleID, at: now)
            case .frontmost:
                tracker.handleActivate(bundleID: item.rule.bundleID, at: now)
            case .alreadyHidden:
                tracker.markActedHide(bundleID: item.rule.bundleID)
            case .notRunning:
                tracker.handleTerminate(bundleID: item.rule.bundleID)
            }
        }

        publishSnapshots()
        reschedule(now: now)

        let totalActed = hiddenEvents.count + quitEvents.count
        guard totalActed > 0 else { return false }

        if settings.idleAppsNotifyHUD || manual {
            announce(hidden: hiddenEvents, quit: quitEvents)
        }
        return true
    }

    private func announce(
        hidden: [(name: String, elapsed: TimeInterval)],
        quit: [(name: String, elapsed: TimeInterval)]
    ) {
        if quit.count == 1, hidden.isEmpty, let item = quit.first {
            let elapsed = IdleAppsBounds.formatElapsed(item.elapsed)
            core.showMessage(String(localized: "Quit \(item.name) (idle \(elapsed))"))
        } else if hidden.count == 1, quit.isEmpty, let item = hidden.first {
            let elapsed = IdleAppsBounds.formatElapsed(item.elapsed)
            core.showMessage(String(localized: "Hid \(item.name) (idle \(elapsed))"))
        } else if !quit.isEmpty, hidden.isEmpty {
            core.showMessage(String(localized: "Quit \(quit.count) idle apps"))
        } else if !hidden.isEmpty, quit.isEmpty {
            core.showMessage(String(localized: "Hid \(hidden.count) idle apps"))
        } else {
            core.showMessage(
                String(localized: "Hid \(hidden.count) and quit \(quit.count) idle apps"))
        }
    }

    private func reschedule(now: Date) {
        cancelSchedule()
        guard settings.idleAppsEnabled, !settings.idleAppsPaused else { return }

        guard
            let deadline = IdleAppScheduler.nextDeadline(
                rules: settings.idleAppsRules,
                tracker: tracker,
                now: now,
                isPaused: settings.idleAppsPaused,
                selfBundleID: Bundle.main.bundleIdentifier)
        else { return }

        let delay = max(0.05, deadline.timeIntervalSince(now))
        scheduleGeneration &+= 1
        let generation = scheduleGeneration

        scheduleTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .seconds(delay), tolerance: .seconds(min(1.0, delay * 0.1)))
            } catch {
                return
            }
            guard let self, !Task.isCancelled, self.scheduleGeneration == generation else { return }
            self.scheduleTask = nil
            self.evaluateDueActions(manual: false)
        }
    }

    private func syncPauseState(at now: Date) {
        if settings.idleAppsPaused {
            if !tracker.isPaused {
                tracker.handlePause(at: now)
            }
            pausedAt = tracker.pausedAt
        } else {
            if tracker.isPaused {
                tracker.handleResume(at: now)
            }
            pausedAt = nil
        }
    }

    private func publishSnapshots() {
        snapshots = tracker.snapshots(for: settings.idleAppsRules)
    }

    private func cancelSchedule() {
        scheduleGeneration &+= 1
        scheduleTask?.cancel()
        scheduleTask = nil
    }

    private func stopMonitoringAndTimer() {
        cancelSchedule()
        monitor.stop()
    }

    private func tearDown() {
        stopMonitoringAndTimer()
        tracker.reset()
        snapshots = [:]
        pausedAt = nil
        lastAutoQuitApp = nil
    }

    private func requireEnabled() -> Bool {
        guard settings.idleAppsEnabled else {
            core.showMessage(String(localized: "Idle Apps is turned off"), tone: .neutral)
            return false
        }
        return true
    }
}
