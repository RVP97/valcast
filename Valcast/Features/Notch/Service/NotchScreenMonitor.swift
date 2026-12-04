import AppKit
import CoreGraphics

/// Tracks display topology, Spaces, sleep/wake and full-screen visibility with zero polling.
@MainActor
final class NotchScreenMonitor {
    var onTopologyChange: (() -> Void)?
    var onSpaceOrAppChange: (() -> Void)?
    var onSleep: (() -> Void)?
    var onWake: (() -> Void)?

    private var tokens: [NotificationToken] = []

    isolated deinit {
        stop()
    }

    func start() {
        guard tokens.isEmpty else { return }
        let appCenter = NotificationCenter.default
        let wsCenter = NSWorkspace.shared.notificationCenter

        let screenToken = appCenter.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onTopologyChange?() }
        }
        let spaceToken = wsCenter.addObserver(
            forName: NSWorkspace.activeSpaceDidChangeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onSpaceOrAppChange?() }
        }
        let appToken = wsCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onSpaceOrAppChange?() }
        }
        let sleepToken = wsCenter.addObserver(
            forName: NSWorkspace.willSleepNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onSleep?() }
        }
        let wakeToken = wsCenter.addObserver(
            forName: NSWorkspace.didWakeNotification, object: nil, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.onWake?() }
        }
        tokens = [
            NotificationToken(screenToken, center: appCenter),
            NotificationToken(spaceToken, center: wsCenter),
            NotificationToken(appToken, center: wsCenter),
            NotificationToken(sleepToken, center: wsCenter),
            NotificationToken(wakeToken, center: wsCenter)
        ]
    }

    func stop() {
        tokens = []
    }

    static func currentMetrics() -> [(screen: NSScreen, metrics: NotchScreenMetrics)] {
        let mainScreen = NSScreen.main ?? NSScreen.screens.first
        return NSScreen.screens.compactMap { screen in
            guard let id = displayID(of: screen) else { return nil }
            let menuBarHeight = max(0, screen.frame.maxY - screen.visibleFrame.maxY)
            let metrics = NotchScreenMetrics(
                displayID: id,
                frame: screen.frame,
                safeAreaTop: screen.safeAreaInsets.top,
                auxiliaryTopLeftWidth: screen.auxiliaryTopLeftArea?.width ?? 0,
                auxiliaryTopRightWidth: screen.auxiliaryTopRightArea?.width ?? 0,
                menuBarHeight: menuBarHeight,
                isBuiltIn: CGDisplayIsBuiltin(id) != 0,
                isMain: screen == mainScreen)
            return (screen, metrics)
        }
    }

    static func displayID(of screen: NSScreen) -> CGDirectDisplayID? {
        guard let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")]
            as? NSNumber
        else { return nil }
        return CGDirectDisplayID(number.uint32Value)
    }

    /// Detects a layer-0 app window occupying the full display bounds (native or video full-screen).
    static func hasFullScreenWindow(on screen: NSScreen) -> Bool {
        guard let primaryHeight = NSScreen.screens.first?.frame.height,
            let info = CGWindowListCopyWindowInfo(
                [.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID)
                as? [[String: Any]]
        else { return false }
        let target = CGRect(
            x: screen.frame.minX,
            y: primaryHeight - screen.frame.maxY,
            width: screen.frame.width,
            height: screen.frame.height)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        for window in info {
            guard let layer = window[kCGWindowLayer as String] as? Int, layer == 0,
                let pid = window[kCGWindowOwnerPID as String] as? Int32, pid != ownPID,
                let boundsDict = window[kCGWindowBounds as String] as? NSDictionary,
                let bounds = CGRect(dictionaryRepresentation: boundsDict)
            else { continue }
            let owner = window[kCGWindowOwnerName as String] as? String ?? ""
            if owner == "Dock" || owner == "Window Server" || owner == "Finder" { continue }
            if abs(bounds.minX - target.minX) <= 2,
                abs(bounds.minY - target.minY) <= 2,
                bounds.width >= target.width - 2,
                bounds.height >= target.height - 2
            {
                return true
            }
        }
        return false
    }
}
