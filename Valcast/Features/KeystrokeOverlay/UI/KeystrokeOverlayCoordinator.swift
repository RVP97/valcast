import AppKit
import Foundation

/// Action surface for Keystroke Overlay: owns monitor, overlay HUD, click rings, and menu bar item.
@MainActor
@Observable
final class KeystrokeOverlayCoordinator {
    private static let resumeCastingOnRelaunchKey = "keystrokeOverlay.resumeCastingOnRelaunch"

    private(set) var isCasting = false
    private(set) var isPositionUnlocked = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private unowned let core: AppCore

    @ObservationIgnored private var engine = KeystrokeTimelineEngine()
    @ObservationIgnored private var eventMonitor: KeystrokeEventMonitor?
    @ObservationIgnored private var overlayController: KeystrokeOverlayWindowController?
    @ObservationIgnored private var clickRingController: MouseClickRingController?
    @ObservationIgnored private var menuBarController: KeystrokeOverlayMenuBarController?
    @ObservationIgnored private var expirationTask: Task<Void, Never>?
    @ObservationIgnored private var previewLines: [KeystrokeOverlayLine] = []

    init(settings: AppSettings, appIndex: AppIndex, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.core = core
    }

    var captureMode: KeystrokeCaptureMode { settings.keystrokeOverlayCaptureMode }
    var showsMouseClicks: Bool { settings.keystrokeOverlayShowMouseClicks }

    // MARK: - Lifecycle

    func applyEnabled() {
        let enabled = settings.keystrokeOverlayEnabled
        appIndex.setCommandsVisible(Set(SettingsTab.keystrokeOverlay.ownedCommands), enabled)
        let shouldResume = consumeResumeCastingFlag()
        guard enabled else {
            teardownEverything()
            return
        }
        applyConfiguration()
        if shouldResume, !isCasting, Self.hasInputAccess() {
            startCasting(announce: false)
        }
    }

    func applyConfiguration() {
        guard settings.keystrokeOverlayEnabled else {
            teardownEverything()
            return
        }
        syncMenuBar()
        if isCasting {
            if eventMonitor?.isConfigured(includeMouseClicks: settings.keystrokeOverlayShowMouseClicks) != true {
                startEventMonitor()
            }
            if !settings.keystrokeOverlayShowMouseClicks {
                clickRingController?.teardown()
                clickRingController = nil
            }
        }
        if isCasting || isPositionUnlocked || !previewLines.isEmpty {
            renderOverlay()
        }
    }

    func prepareForTermination(isRelaunch: Bool = false) {
        if isRelaunch, isCasting {
            UserDefaults.standard.set(true, forKey: Self.resumeCastingOnRelaunchKey)
        } else {
            UserDefaults.standard.removeObject(forKey: Self.resumeCastingOnRelaunchKey)
        }
        teardownEverything()
    }

    private func consumeResumeCastingFlag() -> Bool {
        let shouldResume = UserDefaults.standard.bool(forKey: Self.resumeCastingOnRelaunchKey)
        if shouldResume {
            UserDefaults.standard.removeObject(forKey: Self.resumeCastingOnRelaunchKey)
        }
        return shouldResume
    }

    // MARK: - Commands & Actions

    func toggleCasting() {
        guard settings.keystrokeOverlayEnabled else {
            core.showMessage(String(localized: "Enable Keystroke Overlay in Settings"), tone: .neutral)
            openSettings()
            return
        }
        if isCasting {
            stopCasting(announce: true)
        } else {
            startCasting(announce: true)
        }
    }

    func toggleShortcutsOnly() {
        guard settings.keystrokeOverlayEnabled else {
            core.showMessage(String(localized: "Enable Keystroke Overlay in Settings"), tone: .neutral)
            openSettings()
            return
        }
        let next: KeystrokeCaptureMode =
            settings.keystrokeOverlayCaptureMode == .shortcutsOnly ? .allKeystrokes : .shortcutsOnly
        setCaptureMode(next, announce: true)
    }

    func setCaptureMode(_ mode: KeystrokeCaptureMode, announce: Bool = false) {
        settings.keystrokeOverlayCaptureMode = mode
        syncMenuBar()
        if announce {
            core.showMessage(
                mode == .shortcutsOnly
                    ? String(localized: "Keystrokes: Shortcuts Only")
                    : String(localized: "Keystrokes: All Keystrokes"))
        }
    }

    func toggleMouseClicks() {
        settings.keystrokeOverlayShowMouseClicks.toggle()
        applyConfiguration()
    }

    func previewOverlay() {
        guard settings.keystrokeOverlayEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let linger = KeystrokeOverlayConfig.clampLingerDuration(settings.keystrokeOverlayLingerDuration)
        previewLines = KeystrokeTimelineEngine.sampleLines(at: now, lingerDuration: linger)
        renderOverlay()
        scheduleExpiration()
    }

    func setPositionUnlocked(_ unlocked: Bool) {
        guard settings.keystrokeOverlayEnabled else {
            isPositionUnlocked = false
            return
        }
        isPositionUnlocked = unlocked
        if unlocked {
            if engine.lines.isEmpty && previewLines.isEmpty {
                let now = ProcessInfo.processInfo.systemUptime
                previewLines = KeystrokeTimelineEngine.sampleLines(at: now, lingerDuration: 3600)
            }
            renderOverlay()
        } else {
            previewLines.removeAll()
            if isCasting {
                renderOverlay()
            } else {
                overlayController?.teardown()
                overlayController = nil
            }
        }
    }

    func resetCustomPosition() {
        settings.keystrokeOverlayCustomOrigin = nil
        if isCasting || isPositionUnlocked || !previewLines.isEmpty {
            renderOverlay()
        }
    }

    func openSettings() {
        core.settingsCoordinator.showSettings(tab: .keystrokeOverlay)
    }

    static func hasInputAccess() -> Bool {
        Permissions.isAccessibilityTrusted() || Permissions.hasInputMonitoring()
    }

    static func openInputMonitoringSettings() {
        guard
            let url = URL(
                string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ListenEvent")
        else { return }
        NSWorkspace.shared.open(url)
    }

    // MARK: - Internals

    private func startCasting(announce: Bool) {
        guard Self.hasInputAccess() else {
            core.showMessage(
                String(localized: "Grant Accessibility or Input Monitoring Access"), tone: .neutral)
            openSettings()
            return
        }
        isCasting = true
        previewLines.removeAll()
        engine.clear()
        startEventMonitor()
        syncMenuBar()
        if announce {
            core.showMessage(String(localized: "Keystroke Overlay On"), tone: .success)
        }
    }

    private func stopCasting(announce: Bool) {
        isCasting = false
        eventMonitor?.stop()
        eventMonitor = nil
        clickRingController?.teardown()
        clickRingController = nil
        engine.clear()
        expirationTask?.cancel()
        expirationTask = nil
        if !isPositionUnlocked {
            overlayController?.teardown()
            overlayController = nil
        } else {
            renderOverlay()
        }
        syncMenuBar()
        if announce {
            core.showMessage(String(localized: "Keystroke Overlay Off"))
        }
    }

    private func startEventMonitor() {
        let monitor = eventMonitor ?? KeystrokeEventMonitor()
        eventMonitor = monitor
        monitor.start(
            includeMouseClicks: settings.keystrokeOverlayShowMouseClicks,
            onEvent: { [weak self] event, mouseLocation, frontmostBundleID in
                self?.handleCapturedEvent(
                    event, mouseLocation: mouseLocation, frontmostBundleID: frontmostBundleID)
            })
    }

    private func handleCapturedEvent(
        _ event: KeystrokeInputEvent,
        mouseLocation: CGPoint?,
        frontmostBundleID: String?
    ) {
        guard isCasting, settings.keystrokeOverlayEnabled else { return }
        let now = ProcessInfo.processInfo.systemUptime
        let config = currentConfig()

        if case .mouseClick(let button, let clickCount, let modifiers) = event,
            let mouseLocation,
            config.showMouseClicks,
            !KeystrokeExclusionPolicy.isExcluded(
                bundleID: frontmostBundleID, excludedBundleIDs: config.excludedBundleIDs)
        {
            let ring = clickRingController ?? MouseClickRingController()
            clickRingController = ring
            ring.showClick(at: mouseLocation, button: button, clickCount: clickCount, modifiers: modifiers)
        }

        let changed = engine.ingest(
            event,
            secureInputEnabled: false,
            frontmostBundleID: frontmostBundleID,
            at: now,
            config: config)
        guard changed else { return }

        previewLines.removeAll()
        renderOverlay()
        scheduleExpiration()
    }

    private func currentConfig() -> KeystrokeOverlayConfig {
        KeystrokeOverlayConfig(
            captureMode: settings.keystrokeOverlayCaptureMode,
            lingerDuration: settings.keystrokeOverlayLingerDuration,
            maxLines: settings.keystrokeOverlayMaxLines,
            showMouseClicks: settings.keystrokeOverlayShowMouseClicks,
            excludedBundleIDs: settings.keystrokeOverlayExcludedBundleIDs)
    }

    private func renderOverlay() {
        let displayedLines = engine.lines.isEmpty ? previewLines : engine.lines
        guard !displayedLines.isEmpty || isPositionUnlocked else {
            overlayController?.fadeOut(thenTeardown: false)
            return
        }
        let controller = ensureOverlayController()
        let state = KeystrokeOverlayRenderState(
            lines: displayedLines,
            theme: settings.keystrokeOverlayTheme,
            size: settings.keystrokeOverlaySize,
            opacity: settings.keystrokeOverlayOpacity,
            anchor: settings.keystrokeOverlayAnchor,
            isPositionUnlocked: isPositionUnlocked)
        controller.render(
            state: state,
            displayTarget: settings.keystrokeOverlayDisplayTarget,
            customOrigin: settings.keystrokeOverlayCustomOrigin)
    }

    private func ensureOverlayController() -> KeystrokeOverlayWindowController {
        if let overlayController { return overlayController }
        let controller = KeystrokeOverlayWindowController()
        controller.onCustomOriginChanged = { [weak self] origin in
            self?.settings.keystrokeOverlayCustomOrigin = origin
        }
        overlayController = controller
        return controller
    }

    private func scheduleExpiration() {
        expirationTask?.cancel()
        expirationTask = nil

        guard !isPositionUnlocked else { return }
        let nextEngineExpiry = engine.nextExpirationTime()
        let nextPreviewExpiry = previewLines.map(\.expiresAt).min()
        let nextExpiry = [nextEngineExpiry, nextPreviewExpiry].compactMap { $0 }.min()
        guard let nextExpiry else { return }

        let now = ProcessInfo.processInfo.systemUptime
        let delay = max(nextExpiry - now, 0.02)
        expirationTask = Task { [weak self] in
            do { try await Task.sleep(for: .seconds(delay)) } catch { return }
            self?.handleExpirationTick()
        }
    }

    private func handleExpirationTick() {
        let now = ProcessInfo.processInfo.systemUptime
        let engineChanged = engine.pruneExpired(at: now)
        let beforePreview = previewLines.count
        previewLines.removeAll { $0.expiresAt <= now }
        let previewChanged = previewLines.count != beforePreview

        if engineChanged || previewChanged {
            if engine.lines.isEmpty && previewLines.isEmpty && !isPositionUnlocked {
                overlayController?.fadeOut(thenTeardown: !isCasting)
            } else {
                renderOverlay()
            }
        }
        scheduleExpiration()
    }

    private func syncMenuBar() {
        let shouldShow = settings.keystrokeOverlayEnabled && settings.keystrokeOverlayShowMenuBarIcon
        if shouldShow {
            let controller = menuBarController ?? KeystrokeOverlayMenuBarController(coordinator: self)
            menuBarController = controller
            controller.update(isCasting: isCasting, captureMode: settings.keystrokeOverlayCaptureMode)
        } else {
            menuBarController?.remove()
            menuBarController = nil
        }
    }

    private func teardownEverything() {
        isCasting = false
        isPositionUnlocked = false
        expirationTask?.cancel()
        expirationTask = nil
        eventMonitor?.stop()
        eventMonitor = nil
        clickRingController?.teardown()
        clickRingController = nil
        overlayController?.teardown()
        overlayController = nil
        menuBarController?.remove()
        menuBarController = nil
        engine.clear()
        previewLines.removeAll()
    }
}
