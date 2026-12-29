import AppKit

/// HazeOver-style focus dimmer: places click-through dark curtains directly below the active window.
@MainActor
final class WindowDimmerCoordinator {
    private let settings: AppSettings
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    private var overlays: [NSWindow] = []
    private var tokens: [NotificationToken] = []
    private var syncTask: Task<Void, Never>?
    private var lastStackedWindowNumber: Int?

    var isEnabled: Bool { settings.windowDimmerEnabled }
    var opacity: Double { settings.windowDimmerOpacity }

    init(settings: AppSettings, paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.settings = settings
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    isolated deinit {
        teardown()
    }

    func start() {
        applySettings()
    }

    func applySettings() {
        if settings.windowDimmerEnabled {
            if overlays.isEmpty {
                activate()
            } else {
                updateOverlayAlpha()
                restack(force: true)
            }
        } else {
            teardown()
        }
    }

    func toggle() {
        settings.windowDimmerEnabled.toggle()
        paletteCoordinator.hidePalette(restoreFocus: true)
        applySettings()
        core.showMessage(
            settings.windowDimmerEnabled
                ? String(localized: "Window Dimmer Enabled")
                : String(localized: "Window Dimmer Disabled"),
            tone: settings.windowDimmerEnabled ? .success : .neutral)
    }

    func adjustOpacity(delta: Double) {
        let next = WindowDimmerPolicy.stepped(from: settings.windowDimmerOpacity, delta: delta)
        settings.windowDimmerOpacity = next
        if !settings.windowDimmerEnabled, delta > 0 {
            settings.windowDimmerEnabled = true
        }
        applySettings()
        paletteCoordinator.hidePalette(restoreFocus: true)
        let pct = Int((next * 100).rounded())
        core.showMessage(String(localized: "Window Dimmer \(pct)%"))
    }

    private func activate() {
        rebuildOverlays()
        installObservers()
        restack(force: true)
        syncTask?.cancel()
        syncTask = Task { [weak self] in
            while !Task.isCancelled, let self {
                try? await Task.sleep(for: .milliseconds(1_200))
                guard !Task.isCancelled else { return }
                self.restack(force: false)
            }
        }
    }

    private func teardown() {
        syncTask?.cancel()
        syncTask = nil
        tokens = []
        lastStackedWindowNumber = nil
        for window in overlays {
            window.orderOut(nil)
            window.close()
        }
        overlays.removeAll()
    }

    private func installObservers() {
        guard tokens.isEmpty else { return }
        let ws = NSWorkspace.shared.notificationCenter
        let nc = NotificationCenter.default
        let workspaceNotifications: [Notification.Name] = [
            NSWorkspace.didActivateApplicationNotification,
            NSWorkspace.didHideApplicationNotification,
            NSWorkspace.didTerminateApplicationNotification,
            NSWorkspace.activeSpaceDidChangeNotification
        ]
        tokens = workspaceNotifications.map { name in
            NotificationToken(
                ws.addObserver(forName: name, object: nil, queue: .main) { [weak self] _ in
                    Task { @MainActor [weak self] in self?.restack(force: true) }
                }, center: ws)
        }
        tokens.append(
            NotificationToken(
                nc.addObserver(
                    forName: NSApplication.didChangeScreenParametersNotification, object: nil,
                    queue: .main
                ) { [weak self] _ in
                    Task { @MainActor [weak self] in
                        self?.rebuildOverlays()
                        self?.restack(force: true)
                    }
                }, center: nc))
    }

    private func rebuildOverlays() {
        for window in overlays {
            window.orderOut(nil)
            window.close()
        }
        lastStackedWindowNumber = nil
        overlays = NSScreen.screens.map { screen in
            let window = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false)
            // Plain NSWindow defaults to releasing itself on close(), which crashes under ARC.
            window.isReleasedWhenClosed = false
            window.isOpaque = false
            window.backgroundColor = NSColor.black.withAlphaComponent(settings.windowDimmerOpacity)
            window.ignoresMouseEvents = true
            window.hasShadow = false
            window.level = .normal
            window.collectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
            return window
        }
    }

    private func updateOverlayAlpha() {
        let color = NSColor.black.withAlphaComponent(settings.windowDimmerOpacity)
        for window in overlays {
            window.backgroundColor = color
        }
    }

    private func restack(force: Bool) {
        guard settings.windowDimmerEnabled, !overlays.isEmpty else { return }
        guard let front = NSWorkspace.shared.frontmostApplication,
            WindowDimmerPolicy.shouldDimBehind(
                bundleID: front.bundleIdentifier, ownBundleID: Bundle.main.bundleIdentifier),
            let topWindowNumber = Self.frontmostWindowNumber(for: front.processIdentifier)
        else {
            if lastStackedWindowNumber != nil || force {
                lastStackedWindowNumber = nil
                for window in overlays { window.orderOut(nil) }
            }
            return
        }
        guard force || topWindowNumber != lastStackedWindowNumber else { return }
        lastStackedWindowNumber = topWindowNumber
        for window in overlays {
            window.order(.below, relativeTo: topWindowNumber)
        }
    }

    private static func frontmostWindowNumber(for pid: pid_t) -> Int? {
        guard let list = CGWindowListCopyWindowInfo(
            [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]]
        else { return nil }
        for info in list {
            guard let owner = info[kCGWindowOwnerPID as String] as? Int32, owner == pid,
                let layer = info[kCGWindowLayer as String] as? Int, layer == 0,
                let number = info[kCGWindowNumber as String] as? Int
            else { continue }
            return number
        }
        return nil
    }
}
