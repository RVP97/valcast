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

        if config.dockEnabled, dockRects.contains(where: { $0.contains(cursor) }) {
            return .dock(cursor: cursor)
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
