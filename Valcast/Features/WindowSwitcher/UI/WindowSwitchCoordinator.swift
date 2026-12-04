import AppKit
@preconcurrency import ApplicationServices

@MainActor
final class WindowSwitchCoordinator {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let session: WindowSwitchSession
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    /// Armed by a repeat press with its modifiers held: letting go switches, as ⌘Tab does.
    private var releaseMonitor: Any?
    private static let chordModifiers: NSEvent.ModifierFlags = [.command, .option, .control, .shift]
    private lazy var overlay = makeOverlay()
    private let keyTap = WindowSwitchKeyTap()
    /// The chord that opened the overlay; all of it let go is the switch.
    private var overlayChord: CGEventFlags = []
    /// Names one overlay session, so a key queued before a close never acts on the next one.
    private var overlayToken = 0

    init(
        settings: AppSettings, appIndex: AppIndex, session: WindowSwitchSession,
        palette: PaletteState, paletteCoordinator: PaletteCoordinator, core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.session = session
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(
            [.switchWindows, .switchWindowsBackwards], settings.navigationEnabled)
        guard !settings.navigationEnabled else { return }
        closeOverlay()
        session.reset()
        if palette.mode == .switchWindows { palette.prepare(mode: .launcher) }
    }

    func show(backwards: Bool = false) {
        guard settings.navigationEnabled, hasAccessibility() else { return }
        if overlay.isShowing { return overlay.move(backwards ? .previous : .next) }
        if paletteCoordinator.isShowing(.switchWindows) { return step(by: backwards ? -1 : 1) }
        // Only a held chord has a release to switch on; a launcher row or a link gets the list.
        let held = NSEvent.modifierFlags.intersection(Self.chordModifiers)
        if settings.windowSwitcherStyle == .overlay, !held.isEmpty {
            return showOverlay(backwards: backwards, held: held)
        }
        disarmSwitchOnRelease()
        paletteCoordinator.togglePalette(mode: .switchWindows)
    }

    /// A link's text filters the list it opens; there is no held chord to switch on release.
    func show(query: String) {
        guard settings.navigationEnabled, hasAccessibility() else { return }
        disarmSwitchOnRelease()
        paletteCoordinator.togglePalette(mode: .switchWindows, seeding: query)
    }

    /// The first step lands on the window behind the current one, which the list opens on.
    private func step(by offset: Int) {
        let count = session.filtered.count
        guard count > 0 else { return }
        palette.selection = (palette.selection + offset + count) % count
        palette.followToken = UUID()
        armSwitchOnRelease()
    }

    /// A single press still searches: only a held chord, stepped again, switches on release.
    private func armSwitchOnRelease() {
        let held = NSEvent.modifierFlags.intersection(Self.chordModifiers)
        guard !held.isEmpty, releaseMonitor == nil else { return }
        releaseMonitor = NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { [weak self] in
            let event = $0
            guard let self, event.modifierFlags.isDisjoint(with: held) else { return event }
            self.switchOnRelease()
            return event
        }
    }

    private func disarmSwitchOnRelease() {
        if let releaseMonitor { NSEvent.removeMonitor(releaseMonitor) }
        releaseMonitor = nil
    }

    private func switchOnRelease() {
        disarmSwitchOnRelease()
        let rows = session.filtered
        guard paletteCoordinator.isShowing(.switchWindows), rows.indices.contains(palette.selection)
        else { return }
        activate(rows[palette.selection])
    }

    /// Every open sweeps anew, a restore included: hiding dropped the last snapshot.
    func load() {
        guard hasAccessibility() else { return }
        session.present(WindowSwitchSweep.snapshot(ranks: WindowZOrder.appRanks()))
    }

    func activate(_ entry: WindowSwitchEntry) {
        guard hasAccessibility() else { return }
        // Resolved before the hide: hiding resets the session, which drops the element table.
        guard let element = liveElement(for: entry) else {
            Task { await self.reportGone(entry) }
            return
        }
        // Restoring focus reactivates the displaced app, which races the raise below.
        paletteCoordinator.hidePalette(restoreFocus: false)
        raise(entry, element)
    }

    private func raise(_ entry: WindowSwitchEntry, _ element: WindowSwitchSweep.Element) {
        if entry.isMinimized { _ = AXWindowAccess.unminimize(element.window) }
        AXWindowAccess.focus(element.window, in: element.application, of: element.app)
    }

    /// A full-screen window can't minimize, so its row must not join the minimized ones.
    func minimize(_ entry: WindowSwitchEntry) {
        guard !entry.isMinimized, hasAccessibility(), let element = liveElement(for: entry),
            !AXWindowAccess.isFullScreen(element.window), AXWindowAccess.minimize(element.window)
        else { return }
        session.markMinimized(entry.handle)
    }

    func hideApplication(_ entry: WindowSwitchEntry) {
        guard hasAccessibility(), let element = liveElement(for: entry) else { return }
        // Restoring focus would reactivate, and so unhide, an app hidden from in front.
        paletteCoordinator.hidePalette(restoreFocus: false)
        if !element.app.hide() {
            AXWindowAccess.setHidden(true, application: element.application)
        }
    }

    /// Rows leave when the app exits, so a quit refused by a save sheet keeps them.
    func quitApplication(_ entry: WindowSwitchEntry) {
        liveElement(for: entry)?.app.terminate()
    }

    // MARK: - Overlay

    private func makeOverlay() -> WindowSwitchOverlayController {
        let overlay = WindowSwitchOverlayController(settings: settings)
        overlay.onActivate = { [weak self] index in
            self?.overlay.select(index)
            self?.switchToOverlaySelection()
        }
        overlay.onAllowPreviews = { [weak self] in
            self?.closeOverlay()
            Permissions.requestScreenRecording()
            Permissions.openScreenRecordingSettings()
        }
        return overlay
    }

    private func showOverlay(backwards: Bool, held: NSEvent.ModifierFlags) {
        disarmSwitchOnRelease()
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette(restoreFocus: false) }
        let snapshot = WindowSwitchSweep.snapshot(ranks: WindowZOrder.appRanks())
        guard !snapshot.entries.isEmpty else {
            return core.showMessage(String(localized: "No open windows"), tone: .neutral)
        }
        overlayChord = Self.eventFlags(held)
        overlay.present(snapshot, backwards: backwards)
        overlayToken += 1
        let token = overlayToken
        keyTap.start(held: overlayChord, keys: overlayKeys()) { [weak self] in
            self?.handleOverlay($0, token: token)
        }
    }

    /// Read at each show from the ASCII-capable layout, so AZERTY's Q and W are where they print.
    private func overlayKeys() -> WindowSwitchKeyMap {
        WindowSwitchKeyMap(
            characters: ASCIIKeyboardLayout.baseCharacters(for: 0..<128),
            forward: chord(for: .switchWindows), backward: chord(for: .switchWindowsBackwards))
    }

    private func chord(for command: CommandID) -> WindowSwitchKeyMap.Chord? {
        guard let shortcut = core.hotKeys.binding(for: .command(command))?.shortcut else { return nil }
        return WindowSwitchKeyMap.Chord(
            keyCode: Int64(shortcut.carbonKeyCode),
            shift: shortcut.modifierFlags.contains(.shift))
    }

    private func handleOverlay(_ event: WindowSwitchKeyTap.Event, token: Int) {
        guard overlay.isShowing, token == overlayToken else { return }
        switch event {
        case .installed:
            // A chord tapped and let go before the tap existed never reports its release.
            if CGEventSource.flagsState(.combinedSessionState).isDisjoint(with: overlayChord) {
                switchToOverlaySelection()
            }
        case .failed:
            closeOverlay()
            paletteCoordinator.togglePalette(mode: .switchWindows)
        case .released, .key(.activate):
            switchToOverlaySelection()
        case .key(.cancel):
            closeOverlay()
        case .key(.move(let move)):
            overlay.move(move)
        case .key(.closeWindow):
            closeOverlaySelection()
        case .key(.quitApplication):
            if let entry = overlay.selectedEntry {
                overlay.session.element(for: entry.handle)?.app.terminate()
            }
        }
    }

    private func switchToOverlaySelection() {
        let entry = overlay.selectedEntry
        let element = entry.flatMap { overlay.session.element(for: $0.handle) }
        closeOverlay()
        guard let entry, hasAccessibility() else { return }
        guard let element, !element.app.isTerminated else {
            Task { await self.reportGone(entry) }
            return
        }
        raise(entry, element)
    }

    private func closeOverlaySelection() {
        guard let entry = overlay.selectedEntry, !entry.isMinimized,
            let element = overlay.session.element(for: entry.handle),
            let button = AXWindowAccess.element(element.window, kAXCloseButtonAttribute),
            AXUIElementPerformAction(button, kAXPressAction as CFString) == .success
        else { return }
        overlay.removeWindow(entry.handle)
        if overlay.session.snapshot.isEmpty { closeOverlay() }
    }

    private func closeOverlay() {
        overlayToken += 1
        keyTap.stop()
        overlay.dismiss()
    }

    private static func eventFlags(_ flags: NSEvent.ModifierFlags) -> CGEventFlags {
        var mask: CGEventFlags = []
        if flags.contains(.command) { mask.insert(.maskCommand) }
        if flags.contains(.option) { mask.insert(.maskAlternate) }
        if flags.contains(.control) { mask.insert(.maskControl) }
        if flags.contains(.shift) { mask.insert(.maskShift) }
        return mask
    }

    private func liveElement(for entry: WindowSwitchEntry) -> WindowSwitchSweep.Element? {
        guard let element = session.element(for: entry.handle), !element.app.isTerminated
        else { return nil }
        return element
    }

    private func hasAccessibility() -> Bool {
        guard Permissions.ensureAccessibility() else {
            Task { await self.reportPermissionFailure() }
            return false
        }
        return true
    }

    // MARK: - Reporting

    private func reportPermissionFailure() async {
        let openSettings = await core.reportFailure(
            title: String(localized: "Valcast Needs Accessibility Access"),
            message: String(localized: "Switching windows reads and raises other apps' windows."),
            symbol: "macwindow.on.rectangle", recovery: String(localized: "Open Settings"))
        if openSettings { Permissions.openAccessibilitySettings() }
    }

    private func reportGone(_ entry: WindowSwitchEntry) async {
        await core.showNotice(
            title: String(localized: "Couldn’t Switch to “\(entry.displayTitle)”"),
            message: String(localized: "It closed before the switch landed. Search again and retry."),
            symbol: "macwindow.on.rectangle", tone: .danger)
    }
}
