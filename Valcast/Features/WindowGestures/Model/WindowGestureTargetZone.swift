import CoreGraphics
import Foundation

struct WindowGestureCandidate: Equatable, Sendable {
    let windowID: UInt32
    let pid: Int32
    let bundleID: String?
    let frame: CGRect
    let layer: Int
}

enum WindowGestureTargetZone: Equatable, Sendable {
    case menuBar(screenID: Int)
    case dock(cursor: CGPoint)
    case titlebar(window: WindowGestureCandidate)
    case supercharge(window: WindowGestureCandidate)
    case none

    var isActive: Bool {
        if case .none = self { return false }
        return true
    }

    var windowCandidate: WindowGestureCandidate? {
        switch self {
        case .titlebar(let window), .supercharge(let window):
            return window
        case .menuBar, .dock, .none:
            return nil
        }
    }
}

enum WindowGestureTargetClassifier {
    static let defaultTitlebarHeight: CGFloat = 46
    static let minimumMenuBarHeight: CGFloat = 24
    static let minimumWindowDimension: CGFloat = 60

    static func classify(
        cursor: CGPoint,
        screens: [WindowPlacementEngine.Screen],
        windows: [WindowGestureCandidate],
        dockRects: [CGRect],
        modifierFlags: UInt64,
        config: WindowGestureConfig,
        ownBundleID: String? = nil,
        excludedRects: [CGRect] = []
    ) -> WindowGestureTargetZone {
        if excludedRects.contains(where: { $0.contains(cursor) }) {
            return .none
        }

        if config.menuBarEnabled, let screen = menuBarScreen(at: cursor, in: screens) {
            return .menuBar(screenID: screen.id)
        }

        if config.dockEnabled {
            let validDockRects = dockRects.filter { Self.isPlausibleDockRect($0, in: screens) }
            let effectiveDockRects = validDockRects.isEmpty ? Self.dockStripRects(from: screens) : validDockRects
            if effectiveDockRects.contains(where: { $0.contains(cursor) }) {
                return .dock(cursor: cursor)
            }
        }

        guard let topWindow = topmostWindow(at: cursor, in: windows) else {
            return .none
        }

        if let ownBundleID,
            let candidateBundle = topWindow.bundleID,
            candidateBundle.caseInsensitiveCompare(ownBundleID) == .orderedSame
        {
            return .none
        }

        if WindowGestureExclusionPolicy.isExcluded(
            bundleID: topWindow.bundleID,
            excludedBundleIDs: config.excludedBundleIDs
        ) {
            return .none
        }

        if config.superchargeModifier.matches(rawFlags: modifierFlags) {
            return .supercharge(window: topWindow)
        }

        if config.titlebarEnabled, isInTitlebarBand(cursor: cursor, windowFrame: topWindow.frame) {
            return .titlebar(window: topWindow)
        }

        return .none
    }

    static func menuBarScreen(
        at cursor: CGPoint,
        in screens: [WindowPlacementEngine.Screen]
    ) -> WindowPlacementEngine.Screen? {
        for screen in screens {
            guard cursor.x >= screen.frame.minX && cursor.x <= screen.frame.maxX else { continue }
            let barHeight = max(
                screen.visibleFrame.minY - screen.frame.minY,
                minimumMenuBarHeight
            )
            let barTop = screen.frame.minY
            let barBottom = barTop + barHeight
            if cursor.y >= barTop && cursor.y <= barBottom {
                return screen
            }
        }
        return nil
    }

    static func isInTitlebarBand(
        cursor: CGPoint,
        windowFrame: CGRect,
        bandHeight: CGFloat = defaultTitlebarHeight
    ) -> Bool {
        guard windowFrame.contains(cursor) else { return false }
        let clampedBand = min(bandHeight, windowFrame.height * 0.4)
        return cursor.y >= windowFrame.minY && cursor.y <= windowFrame.minY + clampedBand
    }

    /// Rejects macOS's full-screen transparent Dock overlay window so scrolling never locks up.
    static func isPlausibleDockRect(
        _ rect: CGRect,
        in screens: [WindowPlacementEngine.Screen]
    ) -> Bool {
        guard rect.width >= 20, rect.height >= 20 else { return false }
        // A real Dock strip is always thin along one axis; full-screen overlays exceed 220pt on both.
        guard min(rect.width, rect.height) <= 220 else { return false }
        if screens.isEmpty { return true }
        return screens.contains { screen in
            let intersection = rect.intersection(screen.frame)
            guard !intersection.isNull, intersection.width >= 10, intersection.height >= 10 else {
                return false
            }
            let screenArea = max(1, screen.frame.width * screen.frame.height)
            return (intersection.width * intersection.height) < screenArea * 0.45
        }
    }

    /// Derives visible Dock strips from the gap between each screen's full and visible frames.
    static func dockStripRects(from screens: [WindowPlacementEngine.Screen]) -> [CGRect] {
        var strips: [CGRect] = []
        for screen in screens {
            let full = screen.frame
            let vis = screen.visibleFrame
            let bottomGap = full.maxY - vis.maxY
            if bottomGap > 4 && bottomGap <= 220 {
                strips.append(CGRect(x: full.minX, y: vis.maxY, width: full.width, height: bottomGap))
            }
            let leftGap = vis.minX - full.minX
            if leftGap > 4 && leftGap <= 220 {
                strips.append(CGRect(x: full.minX, y: vis.minY, width: leftGap, height: vis.height))
            }
            let rightGap = full.maxX - vis.maxX
            if rightGap > 4 && rightGap <= 220 {
                strips.append(CGRect(x: vis.maxX, y: vis.minY, width: rightGap, height: vis.height))
            }
        }
        return strips
    }

    static func topmostWindow(
        at cursor: CGPoint,
        in windows: [WindowGestureCandidate]
    ) -> WindowGestureCandidate? {
        windows.first { candidate in
            candidate.layer == 0
                && candidate.frame.width >= minimumWindowDimension
                && candidate.frame.height >= minimumWindowDimension
                && candidate.frame.contains(cursor)
        }
    }
}
