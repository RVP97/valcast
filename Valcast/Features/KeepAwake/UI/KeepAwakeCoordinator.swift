import AppKit
import Foundation

/// Keep Awake's action surface: manages assertions, triggers, monitors, closed-lid mode and menu bar.
@MainActor
@Observable
final class KeepAwakeCoordinator {
    private static let persistedSessionKey = "keepAwake.activeManualSession"
    private static let suppressedTriggersKey = "keepAwake.suppressedTriggerIDs"
    private static let resumeClosedLidKey = "keepAwake.resumeClosedLidOnRelaunch"

    let session: KeepAwakeSession
    let closedLid = KeepAwakeClosedLidService()

    private(set) var activeSource: KeepAwakeSessionSource?
    private(set) var isClosedLidActive = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private let paletteCoordinator: PaletteCoordinator
    @ObservationIgnored private unowned let core: AppCore

    @ObservationIgnored private var menuBar: KeepAwakeMenuBarController?
    @ObservationIgnored private let powerMonitor = KeepAwakePowerMonitor()
    @ObservationIgnored private let displayMonitor = KeepAwakeDisplayMonitor()
    @ObservationIgnored private let appMonitor = KeepAwakeAppMonitor()
    @ObservationIgnored private let downloadMonitor = KeepAwakeDownloadMonitor()

    @ObservationIgnored private var scheduleTask: Task<Void, Never>?
    @ObservationIgnored private var countdownTask: Task<Void, Never>?
    @ObservationIgnored private var closedLidTask: Task<Void, Never>?
    @ObservationIgnored private var closedLidOperationID: UInt64 = 0
    @ObservationIgnored private var desiredClosedLid = false
    @ObservationIgnored private var suppressedTriggerIDs: Set<UUID> = []
    @ObservationIgnored private var lastPowerSource: KeepAwakePowerSource?
    @ObservationIgnored private var hasStarted = false

    init(
        session: KeepAwakeSession,
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.session = session
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        session.onExpire = { [weak self] in self?.didExpire() }
        session.onEndingSoon = { [weak self] minutes in self?.didApproachEnd(minutes: minutes) }
    }

    // MARK: - Lifecycle

    func start() {
        guard !hasStarted else { return }
        hasStarted = true
        let resumeClosedLid = consumeResumeClosedLidFlag()
        let needsCrashRecovery = closedLid.isOwnedByUs
        if needsCrashRecovery {
            Task { [weak self] in
                guard let self else { return }
                let recovered = await self.closedLid.recoverAfterCrashIfNeeded()
                self.isClosedLidActive = (await self.closedLid.readSystemSleepDisabled()) == true
                self.updateMenuBarDisplay()
                if recovered {
                    self.core.showMessage(
                        String(localized: "Restored System Sleep After Previous Session"),
                        tone: .neutral)
                }
            }
        }
        if settings.keepAwakeEnabled {
            suppressedTriggerIDs = loadSuppressedTriggerIDs()
            _ = restorePersistedSessionIfNeeded(
                resumeClosedLid: resumeClosedLid && !needsCrashRecovery)
        }
        applyEnabled()
        if settings.keepAwakeEnabled, settings.keepAwakeStartAtLaunch, !session.isActive {
            startWithDefaultDuration(announceHUD: false)
        }
    }

    /// Toggling Keep Awake off tears down every assertion, monitor, timer, and status item.
    func applyEnabled() {
        appIndex.setCommandsVisible(
            Set(SettingsTab.keepAwake.ownedCommands), settings.keepAwakeEnabled)
        guard settings.keepAwakeEnabled else {
            teardownEverything()
            if core.palette.mode == .keepAwake {
                core.palette.prepare(mode: .launcher)
            }
            return
        }
        applyMenuBarItem()
        syncMonitors()
        evaluateState()
    }

    func stopForTermination(isRelaunch: Bool = false) async {
        let shouldRestoreClosedLid =
            isClosedLidActive || closedLid.isOwnedByUs || closedLid.hasPendingChange || desiredClosedLid
        if isRelaunch, shouldRestoreClosedLid, closedLid.daemonStatus == .enabled {
            UserDefaults.standard.set(true, forKey: Self.resumeClosedLidKey)
        } else {
            clearResumeClosedLidFlag()
        }
        desiredClosedLid = false
        closedLidOperationID &+= 1
        teardownTimersAndMonitors()
        session.stop()
        activeSource = nil
        if shouldRestoreClosedLid {
            _ = await closedLid.setSleepDisabled(false, allowAdminPrompt: false)
            isClosedLidActive = false
        }
        menuBar?.remove()
        menuBar = nil
    }

    func prepareForTermination() {
        teardownTimersAndMonitors()
        session.stop()
        activeSource = nil
        menuBar?.remove()
        menuBar = nil
    }

    // MARK: - User Actions

    func toggle() {
        guard requireEnabled() else { return }
        if session.isActive {
            turnOff()
        } else {
            startWithDefaultDuration(announceHUD: true)
        }
    }

    func startWithDefaultDuration(announceHUD: Bool = true) {
        guard requireEnabled() else { return }
        let seconds = settings.keepAwakeDefaultDuration
        if seconds > 0 {
            keepAwake(until: Date.now.addingTimeInterval(TimeInterval(seconds)), announceHUD: announceHUD)
        } else {
            keepAwake(until: nil, announceHUD: announceHUD)
        }
    }

    func keepAwake(for seconds: Int) {
        guard requireEnabled() else { return }
        keepAwake(until: Date.now.addingTimeInterval(TimeInterval(seconds)), announceHUD: true)
    }

    func keepAwake(until end: Date?, announceHUD: Bool = true) {
        guard requireEnabled() else { return }
        dismissPalette()
        let reason: KeepAwakeManualReason = end.map(KeepAwakeManualReason.until) ?? .indefinite
        startSession(
            source: .manual(reason),
            end: end,
            closedLid: settings.keepAwakeClosedLidDefault,
            announceHUD: announceHUD)
    }

    func keepAwakeWhileAppRunning(bundleID: String, name: String) {
        guard requireEnabled() else { return }
        dismissPalette()
        startSession(
            source: .manual(.whileAppRunning(bundleID: bundleID, name: name)),
            end: nil,
            closedLid: settings.keepAwakeClosedLidDefault,
            announceHUD: true)
    }

    func keepAwakeWhileDownloading() {
        guard requireEnabled() else { return }
        dismissPalette()
        startSession(
            source: .manual(.whileDownloading),
            end: nil,
            closedLid: settings.keepAwakeClosedLidDefault,
            announceHUD: true)
    }

    func extend(by seconds: Int) {
        guard requireEnabled(), session.isActive else { return }
        session.extend(by: seconds)
        if let end = session.end {
            activeSource = .manual(.until(end))
            persistManualSession(activeSource)
        }
        downloadMonitor.stop()
        syncMonitors()
        updateMenuBarDisplay()
        core.showMessage(statusLine)
    }

    func turnOff() {
        guard settings.keepAwakeEnabled || session.isActive else { return }
        dismissPalette()
        let hadTriggerID: UUID? =
            if case .trigger(let id) = activeSource { id } else { nil }
        if let hadTriggerID {
            suppressedTriggerIDs.insert(hadTriggerID)
            persistSuppressedTriggerIDs()
        }
        clearResumeClosedLidFlag()
        endCurrentSession(hudMessage: String(localized: "Keep Awake Off"))
    }

    func endSessionSilently() {
        clearResumeClosedLidFlag()
        endCurrentSession(hudMessage: nil)
    }

    func showOptions() {
        guard requireEnabled() else { return }
        paletteCoordinator.togglePalette(mode: .keepAwake)
    }

    func openSettings() {
        core.settingsCoordinator.showSettings(tab: .keepAwake)
    }

    func toggleAllowDisplaySleep() {
        settings.keepAwakeMode = settings.keepAwakeMode == .display ? .system : .display
    }

    func toggleClosedLidMode() {
        guard requireEnabled() else { return }
        if isClosedLidActive {
            setClosedLid(false, announceHUD: true)
        } else {
            if !session.isActive {
                startWithDefaultDuration(announceHUD: false)
            }
            setClosedLid(true, announceHUD: true)
        }
    }

    /// Reads the live `pmset -g` flag before the menu opens so the checkmark never lies.
    func refreshClosedLidState() {
        guard settings.keepAwakeEnabled else { return }
        Task { [weak self] in
            guard let self else { return }
            if let live = await self.closedLid.readSystemSleepDisabled() {
                self.isClosedLidActive = live
                self.updateMenuBarDisplay()
            }
        }
    }

    // MARK: - Settings Re-Projection

    func applyMode() {
        guard settings.keepAwakeEnabled else { return }
        _ = session.change(mode: settings.keepAwakeMode)
        applyMenuBarItem()
    }

    func applySessionOptions() {
        guard settings.keepAwakeEnabled else { return }
        session.updateNudgeActivity(settings.keepAwakeNudgeUserActivity)
        session.updateWarningMinutes(settings.keepAwakeEndingWarningMinutes)
        if settings.keepAwakeEndingWarningMinutes > 0, session.isActive, session.end != nil {
            KeepAwakeAlertRunner.requestAuthorization()
        }
        syncMonitors()
        evaluateState()
    }

    func applyTriggers() {
        guard settings.keepAwakeEnabled else { return }
        syncMonitors()
        evaluateState()
    }

    func applyMenuBarItem() {
        let shouldShow: Bool
        if !settings.keepAwakeEnabled {
            shouldShow = false
        } else {
            switch settings.keepAwakeMenuBarVisibility {
            case .always: shouldShow = true
            case .whenActive: shouldShow = session.isActive
            case .never: shouldShow = false
            }
        }
        guard shouldShow else {
            stopCountdownTimer()
            menuBar?.remove()
            menuBar = nil
            return
        }
        if menuBar == nil {
            menuBar = KeepAwakeMenuBarController(coordinator: self)
        }
        updateMenuBarDisplay()
        syncCountdownTimer()
    }

    // MARK: - Display Text

    var statusLine: String {
        guard session.isActive else { return String(localized: "Keep Awake Off") }
        switch activeSource {
        case .manual(.until(let end)):
            return String(localized: "Keeping Awake Until \(Self.endTime(end))")
        case .manual(.whileAppRunning(_, let name)):
            return String(localized: "Keeping Awake While \(name) Runs")
        case .manual(.whileDownloading):
            return String(localized: "Keeping Awake While Downloading")
        case .trigger(let id):
            if let trigger = settings.keepAwakeTriggers.first(where: { $0.id == id }) {
                return String(localized: "Active Trigger: \(triggerTitle(trigger))")
            }
            return String(localized: "Keeping Awake (Trigger)")
        case .manual(.indefinite), nil:
            return String(localized: "Keeping Awake Indefinitely")
        }
    }

    var menuBarCountdownText: String? {
        guard session.isActive, settings.keepAwakeShowsCountdown, let end = session.end else {
            return nil
        }
        return KeepAwakeCountdown.label(until: end, now: .now)
    }

    var clickAction: KeepAwakeClickAction { settings.keepAwakeClickAction }
    var presets: [Int] { settings.keepAwakePresets }
    var allowsDisplaySleep: Bool { settings.keepAwakeMode == .system }

    func triggerTitle(_ trigger: KeepAwakeTrigger) -> String {
        switch trigger.kind {
        case .app(let bundleID, let onlyWhenFrontmost):
            let (name, _) = AppPresentation.resolve(bundleID: bundleID, in: appIndex)
            return onlyWhenFrontmost
                ? String(localized: "\(name) (Frontmost)")
                : name
        case .powerAdapter:
            return String(localized: "Power Adapter Connected")
        case .externalDisplay:
            return String(localized: "External Display Connected")
        case .schedule(let schedule):
            return Self.scheduleSummary(schedule)
        }
    }

    static func endTime(_ end: Date) -> String {
        Calendar.current.isDate(end, inSameDayAs: .now)
            ? end.formatted(date: .omitted, time: .shortened)
            : end.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    static func scheduleSummary(_ schedule: KeepAwakeSchedule) -> String {
        let start = formatMinutes(schedule.startMinutes)
        let end = formatMinutes(schedule.endMinutes)
        return "\(start)–\(end)"
    }

    private static func formatMinutes(_ minutes: Int) -> String {
        var components = DateComponents()
        components.hour = minutes / 60
        components.minute = minutes % 60
        if let date = Calendar.current.date(from: components) {
            return date.formatted(date: .omitted, time: .shortened)
        }
        return String(format: "%02d:%02d", minutes / 60, minutes % 60)
    }

    // MARK: - Session & Trigger Engine

    private func startSession(
        source: KeepAwakeSessionSource,
        end: Date?,
        closedLid enableClosedLid: Bool,
        announceHUD: Bool
    ) {
        if end != nil, settings.keepAwakeEndingWarningMinutes > 0 {
            KeepAwakeAlertRunner.requestAuthorization()
        }
        guard
            session.start(
                mode: settings.keepAwakeMode,
                until: end,
                nudgeActivity: settings.keepAwakeNudgeUserActivity,
                warningMinutes: settings.keepAwakeEndingWarningMinutes)
        else {
            core.showMessage(String(localized: "Couldn't Keep Your Mac Awake"), tone: .danger)
            return
        }
        activeSource = source
        persistManualSession(source)
        lastPowerSource = KeepAwakePowerMonitor.currentPowerSource()
        if case .manual(.whileDownloading) = source {
            downloadMonitor.start { [weak self] in
                self?.downloadsDidFinish()
            }
        } else {
            downloadMonitor.stop()
        }
        applyMenuBarItem()
        syncMonitors()
        if announceHUD {
            core.showMessage(statusLine)
        }
        if enableClosedLid, !isClosedLidActive {
            setClosedLid(true, announceHUD: false)
        } else if !enableClosedLid, isClosedLidActive, !source.isManual {
            setClosedLid(false, announceHUD: false)
        }
    }

    private func endCurrentSession(hudMessage: String?) {
        downloadMonitor.stop()
        session.stop()
        activeSource = nil
        clearPersistedSession()
        if isClosedLidActive || closedLid.isOwnedByUs || closedLid.hasPendingChange || desiredClosedLid {
            setClosedLid(false, announceHUD: false)
        }
        applyMenuBarItem()
        syncMonitors()
        if let hudMessage {
            core.showMessage(hudMessage, tone: .neutral)
        }
    }

    private func setClosedLid(_ enabled: Bool, announceHUD: Bool) {
        desiredClosedLid = enabled
        closedLidTask?.cancel()
        closedLidOperationID &+= 1
        let opID = closedLidOperationID
        closedLidTask = Task { [weak self] in
            guard let self else { return }
            if enabled {
                let power = KeepAwakePowerMonitor.currentPowerSource()
                if KeepAwakePolicy.shouldEndClosedLid(powerSource: power, policy: self.batteryPolicy)
                {
                    self.desiredClosedLid = false
                    self.core.showMessage(
                        String(localized: "Battery Too Low for Closed-Lid Mode"), tone: .danger)
                    return
                }
                if power.isBattery, !self.closedLid.hasShownBatteryHeatWarning {
                    let proceed = await self.core.confirm(
                        title: String(localized: "Keep Awake With Lid Closed on Battery?"),
                        message: String(
                            localized: """
                                Running your MacBook with the lid closed on battery can cause heat \
                                buildup and drain the battery faster. Make sure it has ventilation.
                                """),
                        symbol: "thermometer.medium",
                        confirmTitle: String(localized: "Enable Closed-Lid Mode"),
                        tone: .neutral,
                        confirmRole: .standard,
                        dismissTitle: String(localized: "Cancel"))
                    guard !Task.isCancelled, self.closedLidOperationID == opID else { return }
                    guard proceed else {
                        self.desiredClosedLid = false
                        return
                    }
                    self.closedLid.hasShownBatteryHeatWarning = true
                }
            }

            let outcome = await self.closedLid.setSleepDisabled(enabled)
            guard !Task.isCancelled, self.closedLidOperationID == opID else {
                if enabled, !self.desiredClosedLid, self.closedLid.isOwnedByUs {
                    _ = await self.closedLid.setSleepDisabled(false)
                }
                return
            }
            let live = await self.closedLid.readSystemSleepDisabled()
            guard !Task.isCancelled, self.closedLidOperationID == opID else { return }

            switch outcome {
            case .succeeded:
                self.isClosedLidActive = live ?? enabled
                self.syncMonitors()
                self.updateMenuBarDisplay()
                if announceHUD {
                    if enabled {
                        self.core.showMessage(String(localized: "Closed-Lid Mode On"))
                    } else {
                        self.core.showMessage(String(localized: "Closed-Lid Mode Off"), tone: .neutral)
                    }
                }
            case .cancelled:
                self.desiredClosedLid = live ?? self.isClosedLidActive
                self.isClosedLidActive = live ?? self.isClosedLidActive
                self.updateMenuBarDisplay()
            case .failed:
                self.desiredClosedLid = live ?? self.isClosedLidActive
                self.isClosedLidActive = live ?? self.isClosedLidActive
                self.updateMenuBarDisplay()
                if announceHUD {
                    self.core.showMessage(
                        String(localized: "Couldn't Change Closed-Lid Mode"), tone: .danger)
                }
            }
        }
    }

    private func evaluateState() {
        guard settings.keepAwakeEnabled else { return }
        let snapshot = currentSnapshot()
        let calendar = Calendar.current
        let prunedSuppressed = KeepAwakePolicy.prunedSuppressed(
            suppressedTriggerIDs, triggers: settings.keepAwakeTriggers, snapshot: snapshot,
            calendar: calendar)
        if prunedSuppressed != suppressedTriggerIDs {
            suppressedTriggerIDs = prunedSuppressed
            persistSuppressedTriggerIDs()
        }

        if isClosedLidActive,
            KeepAwakePolicy.shouldEndClosedLid(powerSource: snapshot.powerSource, policy: batteryPolicy)
        {
            setClosedLid(false, announceHUD: false)
            core.showMessage(String(localized: "Closed-Lid Mode Ended — Low Battery"), tone: .neutral)
        }

        let action = KeepAwakePolicy.evaluate(
            currentSource: session.isActive ? activeSource : nil,
            triggers: settings.keepAwakeTriggers,
            suppressed: suppressedTriggerIDs,
            previousPower: lastPowerSource,
            snapshot: snapshot,
            policy: batteryPolicy,
            calendar: calendar)
        lastPowerSource = snapshot.powerSource

        switch action {
        case .keepCurrent:
            break
        case .startTrigger(let trigger):
            startSession(
                source: .trigger(trigger.id),
                end: nil,
                closedLid: trigger.allowClosedLid || settings.keepAwakeClosedLidDefault,
                announceHUD: true)
        case .stop(let reason):
            endCurrentSession(hudMessage: endMessage(for: reason))
        }
    }

    private func endMessage(for reason: KeepAwakeEndReason?) -> String {
        switch reason {
        case .lowBattery(let percent):
            return String(localized: "Keep Awake Ended — Battery at \(percent)%")
        case .powerDisconnected:
            return String(localized: "Keep Awake Ended — Power Disconnected")
        case .appQuit(let name):
            return String(localized: "Keep Awake Ended — \(name) Quit")
        case .downloadsFinished:
            return String(localized: "Keep Awake Ended — Downloads Finished")
        case nil:
            return String(localized: "Keep Awake Ended")
        }
    }

    private func didExpire() {
        activeSource = nil
        clearPersistedSession()
        downloadMonitor.stop()
        if isClosedLidActive || closedLid.isOwnedByUs || closedLid.hasPendingChange || desiredClosedLid {
            setClosedLid(false, announceHUD: false)
        }
        applyMenuBarItem()
        syncMonitors()
        core.showMessage(String(localized: "Keep Awake Ended"), tone: .neutral)
        evaluateState()
    }

    private func didApproachEnd(minutes: Int) {
        core.showMessage(String(localized: "Keep Awake Ends in \(minutes) Min"), tone: .neutral)
        KeepAwakeAlertRunner.postEndingSoon(minutes: minutes)
    }

    private func downloadsDidFinish() {
        guard session.isActive, case .manual(.whileDownloading) = activeSource else { return }
        endCurrentSession(hudMessage: endMessage(for: .downloadsFinished))
        evaluateState()
    }

    // MARK: - Lazy Monitor Management

    private func syncMonitors() {
        guard settings.keepAwakeEnabled else {
            teardownTimersAndMonitors()
            return
        }
        let triggers = settings.keepAwakeTriggers.filter(\.isEnabled)
        let policy = batteryPolicy

        let needsPower =
            triggers.contains { $0.kind == .powerAdapter }
            || (session.isActive
                && (policy.endOnLowBattery || policy.endOnPowerDisconnect
                    || (isClosedLidActive && policy.endClosedLidOnLowBattery)))
        if needsPower {
            if !powerMonitor.isRunning {
                lastPowerSource = KeepAwakePowerMonitor.currentPowerSource()
                powerMonitor.start { [weak self] _ in self?.evaluateState() }
            }
        } else {
            powerMonitor.stop()
            lastPowerSource = nil
        }

        let needsDisplay = triggers.contains { $0.kind == .externalDisplay }
        if needsDisplay {
            displayMonitor.start { [weak self] in self?.evaluateState() }
        } else {
            displayMonitor.stop()
        }

        let hasAppTrigger = triggers.contains {
            if case .app = $0.kind { return true }
            return false
        }
        let hasAppSession: Bool =
            if case .manual(.whileAppRunning) = activeSource, session.isActive { true } else { false }
        let needsFrontmost = triggers.contains {
            if case .app(_, let frontmost) = $0.kind { return frontmost }
            return false
        }
        if hasAppTrigger || hasAppSession {
            appMonitor.start(trackFrontmost: needsFrontmost) { [weak self] in
                self?.evaluateState()
            }
        } else {
            appMonitor.stop()
        }

        let hasSchedule = triggers.contains {
            if case .schedule = $0.kind { return true }
            return false
        }
        if hasSchedule {
            startScheduleTimer()
        } else {
            scheduleTask?.cancel()
            scheduleTask = nil
        }

        syncCountdownTimer()
    }

    private func startScheduleTimer() {
        scheduleTask?.cancel()
        scheduleTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.settings.keepAwakeEnabled else { return }
                guard
                    let delta = KeepAwakePolicy.nextScheduleTransition(
                        for: self.settings.keepAwakeTriggers, after: .now, calendar: .current)
                else { return }
                // Cap sleep to 60s so wall-clock jumps across system sleep are caught promptly.
                let wait = min(max(delta, 0.5), 60)
                try? await Task.sleep(for: .seconds(wait))
                guard !Task.isCancelled else { return }
                self.evaluateState()
            }
        }
    }

    private func syncCountdownTimer() {
        guard menuBar != nil, session.isActive, settings.keepAwakeShowsCountdown,
            let end = session.end
        else {
            stopCountdownTimer()
            return
        }
        countdownTask?.cancel()
        countdownTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let self, self.session.isActive, self.session.end == end,
                    self.settings.keepAwakeShowsCountdown, self.menuBar != nil
                else { return }
                self.updateMenuBarDisplay()
                guard let delay = KeepAwakeCountdown.nextTickDelay(until: end, now: .now) else {
                    return
                }
                try? await Task.sleep(for: .seconds(delay))
            }
        }
    }

    private func stopCountdownTimer() {
        countdownTask?.cancel()
        countdownTask = nil
    }

    private func updateMenuBarDisplay() {
        menuBar?.update(
            isActive: session.isActive,
            status: statusLine,
            countdown: menuBarCountdownText,
            closedLid: isClosedLidActive)
    }

    private func teardownTimersAndMonitors() {
        powerMonitor.stop()
        displayMonitor.stop()
        appMonitor.stop()
        downloadMonitor.stop()
        scheduleTask?.cancel()
        scheduleTask = nil
        stopCountdownTimer()
        closedLidTask?.cancel()
        closedLidTask = nil
        suppressedTriggerIDs.removeAll()
        lastPowerSource = nil
    }

    private func teardownEverything() {
        let shouldRestoreClosedLid =
            isClosedLidActive || closedLid.isOwnedByUs || closedLid.hasPendingChange || desiredClosedLid
        teardownTimersAndMonitors()
        session.stop()
        activeSource = nil
        clearPersistedSession()
        clearSuppressedTriggerIDs()
        clearResumeClosedLidFlag()
        menuBar?.remove()
        menuBar = nil
        if shouldRestoreClosedLid {
            setClosedLid(false, announceHUD: false)
        }
    }

    private func currentSnapshot() -> KeepAwakeSystemSnapshot {
        let triggers = settings.keepAwakeTriggers.filter(\.isEnabled)
        let needsApps =
            appMonitor.isRunning
            || triggers.contains {
                if case .app = $0.kind { return true }
                return false
            }
            || (session.isActive
                && {
                    if case .manual(.whileAppRunning) = activeSource { return true }
                    return false
                }())
        let needsPower =
            powerMonitor.isRunning
            || triggers.contains { $0.kind == .powerAdapter }
            || session.isActive
        let needsDisplay =
            displayMonitor.isRunning || triggers.contains { $0.kind == .externalDisplay }
        return KeepAwakeSystemSnapshot(
            now: .now,
            runningBundleIDs: needsApps ? KeepAwakeAppMonitor.runningBundleIDs() : [],
            frontmostBundleID: needsApps ? KeepAwakeAppMonitor.frontmostBundleID() : nil,
            powerSource: needsPower ? KeepAwakePowerMonitor.currentPowerSource() : .unknown,
            hasExternalDisplay: needsDisplay ? KeepAwakeDisplayMonitor.hasExternalDisplay() : false)
    }

    private var batteryPolicy: KeepAwakeBatteryPolicy {
        KeepAwakeBatteryPolicy(
            endOnLowBattery: settings.keepAwakeEndOnLowBattery,
            lowBatteryThreshold: settings.keepAwakeLowBatteryThreshold,
            endOnPowerDisconnect: settings.keepAwakeEndOnPowerDisconnect,
            endClosedLidOnLowBattery: settings.keepAwakeEndClosedLidOnLowBattery,
            closedLidBatteryThreshold: settings.keepAwakeClosedLidBatteryThreshold)
    }

    private func requireEnabled() -> Bool {
        guard settings.keepAwakeEnabled else {
            dismissPalette()
            core.showMessage(
                String(localized: "Turn Keep Awake on in Settings first"), tone: .neutral)
            return false
        }
        return true
    }

    private func persistManualSession(_ source: KeepAwakeSessionSource?) {
        guard case .manual(let reason) = source,
            let data = try? JSONEncoder().encode(KeepAwakePersistedSession(reason: reason))
        else { return }
        UserDefaults.standard.set(data, forKey: Self.persistedSessionKey)
    }

    private func clearPersistedSession() {
        UserDefaults.standard.removeObject(forKey: Self.persistedSessionKey)
    }

    private func persistSuppressedTriggerIDs() {
        if suppressedTriggerIDs.isEmpty {
            clearSuppressedTriggerIDs()
        } else {
            UserDefaults.standard.set(
                suppressedTriggerIDs.map(\.uuidString), forKey: Self.suppressedTriggersKey)
        }
    }

    private func loadSuppressedTriggerIDs() -> Set<UUID> {
        let strings = UserDefaults.standard.stringArray(forKey: Self.suppressedTriggersKey) ?? []
        return Set(strings.compactMap(UUID.init(uuidString:)))
    }

    private func clearSuppressedTriggerIDs() {
        UserDefaults.standard.removeObject(forKey: Self.suppressedTriggersKey)
    }

    private func consumeResumeClosedLidFlag() -> Bool {
        let shouldResume = UserDefaults.standard.bool(forKey: Self.resumeClosedLidKey)
        clearResumeClosedLidFlag()
        return shouldResume
    }

    private func clearResumeClosedLidFlag() {
        UserDefaults.standard.removeObject(forKey: Self.resumeClosedLidKey)
    }

    /// Resumes an active manual session after an app update or relaunch.
    private func restorePersistedSessionIfNeeded(resumeClosedLid: Bool) -> Bool {
        guard let data = UserDefaults.standard.data(forKey: Self.persistedSessionKey),
            let saved = try? JSONDecoder().decode(KeepAwakePersistedSession.self, from: data)
        else { return false }
        let running = KeepAwakeAppMonitor.runningBundleIDs()
        guard let restored = saved.restorable(now: .now, runningBundleIDs: running) else {
            clearPersistedSession()
            return false
        }
        startSession(
            source: .manual(restored.reason),
            end: restored.end,
            closedLid: resumeClosedLid && closedLid.daemonStatus == .enabled,
            announceHUD: false)
        return session.isActive
    }

    private func dismissPalette() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette()
    }
}
