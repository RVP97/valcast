import AppKit
import Observation
import OSLog

private let logger = Logger(
    subsystem: Bundle.main.bundleIdentifier ?? "Tinycast", category: "KeyboardClean")

/// Action surface and lifecycle owner for Keyboard Clean; keeps zero idle taps or timers.
@MainActor
@Observable
final class KeyboardCleanCoordinator {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private unowned let core: AppCore

    @ObservationIgnored private var stateMachine = KeyboardCleanStateMachine()
    @ObservationIgnored private var tap: KeyboardCleanTap?
    @ObservationIgnored private var overlayController: KeyboardCleanOverlayController?
    @ObservationIgnored private var sleepAssertion: KeyboardCleanSleepAssertion?
    @ObservationIgnored private var menuBarController: KeyboardCleanMenuBarController?
    @ObservationIgnored private var safetyTimerTask: Task<Void, Never>?

    private(set) var snapshot = KeyboardCleanSessionSnapshot()

    var isLocked: Bool { snapshot.isLocked }

    init(settings: AppSettings, appIndex: AppIndex, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.core = core
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(
            Set(SettingsTab.keyboardClean.ownedCommands), settings.keyboardCleanEnabled)
        guard settings.keyboardCleanEnabled else {
            tearDownSession(reason: .disabled, notifyUser: false)
            removeMenuBarItem()
            return
        }
        applyMenuBarItem()
    }

    func applyMenuBarItem() {
        let shouldShow = settings.keyboardCleanEnabled && settings.keyboardCleanShowInMenuBar
        if shouldShow {
            if menuBarController == nil {
                menuBarController = KeyboardCleanMenuBarController(coordinator: self)
            }
            refreshMenuBarStatus()
        } else {
            removeMenuBarItem()
        }
    }

    func startCleaning(lockPointer overrideLockPointer: Bool? = nil) {
        guard settings.keyboardCleanEnabled else { return }
        guard !isLocked else { return }

        guard Permissions.isAccessibilityTrusted() else {
            Permissions.ensureAccessibility()
            Task { await showAccessibilityDialog() }
            return
        }

        let lockPointer = overrideLockPointer ?? settings.keyboardCleanLockPointerByDefault
        let shortcut = settings.keyboardCleanUnlockShortcut
        let now = Date()

        stateMachine.engage(
            lockPointer: lockPointer,
            configuredDuration: settings.keyboardCleanAutoUnlockSeconds,
            shortcut: shortcut,
            now: now
        )
        syncSnapshot()

        let overlay = KeyboardCleanOverlayController()
        overlay.displayState.snapshot = stateMachine.snapshot
        let allowedRects = overlay.show(
            placement: settings.keyboardCleanOverlayPlacement,
            onUnlock: { [weak self] in self?.unlock(reason: .button) },
            onExtend: { [weak self] in self?.extend() },
            onAllowedRectsChanged: { [weak self] rects in
                self?.tap?.updateAllowedPointerRects(rects)
            }
        )

        let activeTap = KeyboardCleanTap()
        let installed = activeTap.install(
            lockPointer: lockPointer,
            unlockShortcut: shortcut,
            allowedPointerRects: allowedRects,
            onBlocked: { [weak self] batch in
                self?.handleBlockedBatch(batch)
            },
            onUnlockShortcut: { [weak self] in
                self?.unlock(reason: .shortcut)
            }
        )

        guard installed else {
            overlay.close()
            _ = stateMachine.unlock(reason: .disabled, now: Date())
            syncSnapshot()
            logger.warning("Keyboard Clean event tap could not be created; Accessibility grant may be missing.")
            Task { await showAccessibilityDialog() }
            return
        }

        overlayController = overlay
        tap = activeTap

        let assertion = KeyboardCleanSleepAssertion()
        assertion.acquire()
        sleepAssertion = assertion

        if settings.keyboardCleanPlaysSound {
            KeyboardCleanSoundPlayer.play(.locked)
        }
        startSafetyTimer()
        refreshMenuBarStatus()
    }

    func extend(by seconds: Int = KeyboardCleanSafetyPolicy.extendStepSeconds) {
        guard isLocked else { return }
        guard stateMachine.extend(by: seconds, now: Date()) else { return }
        syncSnapshot()
        refreshMenuBarStatus()
    }

    func unlock(reason: KeyboardCleanUnlockReason = .button) {
        let notify = reason != .disabled && reason != .terminated
        tearDownSession(reason: reason, notifyUser: notify)
    }

    func openSettings() {
        core.settingsCoordinator.showSettings(tab: .keyboardClean)
    }

    func prepareForTermination() {
        tearDownSession(reason: .terminated, notifyUser: false)
        removeMenuBarItem()
    }

    // MARK: - Session Internals

    private func handleBlockedBatch(_ batch: KeyboardCleanTap.BlockedBatch) {
        guard isLocked else { return }
        stateMachine.recordBlocked(keys: batch.keys, media: batch.media, pointer: batch.pointer)
        if let progress = batch.rapidEscapeProgress {
            stateMachine.setRapidEscapeProgress(progress)
        }
        syncSnapshot()
        if batch.keys > 0 || batch.media > 0 || batch.pointer > 0 {
            overlayController?.displayState.pulseGeneration &+= 1
        }
    }

    private func startSafetyTimer() {
        safetyTimerTask?.cancel()
        guard stateMachine.snapshot.deadline != nil else {
            safetyTimerTask = nil
            return
        }
        safetyTimerTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(500))
                guard let self, !Task.isCancelled, self.isLocked else { break }
                if self.stateMachine.isExpired(at: Date()) {
                    self.tearDownSession(reason: .timeout, notifyUser: true)
                    break
                }
                self.refreshMenuBarStatus()
            }
        }
    }

    private func tearDownSession(reason: KeyboardCleanUnlockReason, notifyUser: Bool) {
        safetyTimerTask?.cancel()
        safetyTimerTask = nil
        tap?.tearDown()
        tap = nil
        overlayController?.close()
        overlayController = nil
        sleepAssertion?.release()
        sleepAssertion = nil

        let summary = stateMachine.unlock(reason: reason, now: Date())
        syncSnapshot()
        refreshMenuBarStatus()

        guard notifyUser, let summary else { return }
        if settings.keyboardCleanPlaysSound {
            KeyboardCleanSoundPlayer.play(.unlocked)
        }
        core.showMessage(
            KeyboardCleanFormatting.unlockedMessage(blockedTotal: summary.blockedTotal))
    }

    private func syncSnapshot() {
        snapshot = stateMachine.snapshot
        overlayController?.displayState.snapshot = snapshot
    }

    private func refreshMenuBarStatus() {
        guard let menuBarController else { return }
        let countdown = snapshot.remainingSeconds(at: Date()).map(
            KeyboardCleanFormatting.countdown(remainingSeconds:))
        menuBarController.update(
            isLocked: snapshot.isLocked,
            countdown: countdown,
            lockPointer: snapshot.lockPointer
        )
    }

    private func removeMenuBarItem() {
        menuBarController?.remove()
        menuBarController = nil
    }

    private func showAccessibilityDialog() async {
        let open = await core.confirm(
            title: String(localized: "Accessibility Access Required"),
            message: String(
                localized:
                    "Keyboard Clean needs Accessibility access to block keyboard and trackpad input while you clean."
            ),
            symbol: "lock.shield.fill",
            confirmTitle: String(localized: "Open System Settings"),
            tone: .neutral,
            confirmRole: .standard
        )
        if open {
            Permissions.openAccessibilitySettings()
        }
    }
}
