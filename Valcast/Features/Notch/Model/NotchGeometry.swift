import CoreGraphics
import Foundation

struct NotchScreenMetrics: Equatable, Hashable, Sendable {
    let displayID: UInt32
    let frame: CGRect
    let safeAreaTop: CGFloat
    let auxiliaryTopLeftWidth: CGFloat
    let auxiliaryTopRightWidth: CGFloat
    let menuBarHeight: CGFloat
    let isBuiltIn: Bool
    let isMain: Bool

    var hasHardwareNotch: Bool { safeAreaTop > 0 }
}

enum NotchSilhouette: Equatable, Sendable {
    case attachedNotch
    case floatingPill
}

struct NotchCornerRadii: Equatable, Sendable {
    let top: CGFloat
    let bottom: CGFloat
}

enum NotchGeometry {
    static let defaultNotchWidth: CGFloat = 186
    static let defaultNotchHeight: CGFloat = 32
    static let pillWidth: CGFloat = 136
    static let pillHeight: CGFloat = 26
    static let pillTopInset: CGFloat = 5
    static let expandedWidth: CGFloat = 520
    static let expandedHeight: CGFloat = 206
    static let expandedPillTopInset: CGFloat = 6
    static let dragZonePaddingX: CGFloat = 104
    static let dragZonePaddingBottom: CGFloat = 96
    static let hoverExitMargin: CGFloat = 18
    static let hostPaddingX: CGFloat = 40
    static let hostPaddingBottom: CGFloat = 40

    static let closedNotchCorners = NotchCornerRadii(top: 6, bottom: 11)
    static let expandedNotchCorners = NotchCornerRadii(top: 16, bottom: 24)
    static let closedPillCorners = NotchCornerRadii(top: 13, bottom: 13)
    static let expandedPillCorners = NotchCornerRadii(top: 24, bottom: 24)

    static func silhouette(
        for screen: NotchScreenMetrics, nonNotchStyle: NotchNonNotchStyle
    ) -> NotchSilhouette? {
        if screen.hasHardwareNotch { return .attachedNotch }
        switch nonNotchStyle {
        case .pill: return .floatingPill
        case .fauxNotch: return .attachedNotch
        case .hidden: return nil
        }
    }

    static func selectScreens(
        from screens: [NotchScreenMetrics],
        mode: NotchScreenMode,
        nonNotchStyle: NotchNonNotchStyle
    ) -> [NotchScreenMetrics] {
        let candidates: [NotchScreenMetrics]
        switch mode {
        case .builtIn:
            let builtIn = screens.filter(\.isBuiltIn)
            candidates = builtIn.isEmpty ? screens.filter(\.isMain) : builtIn
        case .main:
            let main = screens.filter(\.isMain)
            candidates = main.isEmpty ? Array(screens.prefix(1)) : main
        case .all:
            candidates = screens
        }
        return candidates.filter { silhouette(for: $0, nonNotchStyle: nonNotchStyle) != nil }
    }

    /// Physical notch dimensions derived from AppKit's safe area and auxiliary menu-bar rects.
    static func hardwareNotchSize(for screen: NotchScreenMetrics) -> CGSize {
        guard screen.hasHardwareNotch else {
            let height = screen.menuBarHeight > 0 ? min(screen.menuBarHeight, 34) : defaultNotchHeight
            return CGSize(width: defaultNotchWidth, height: height)
        }
        let gap = screen.frame.width - screen.auxiliaryTopLeftWidth - screen.auxiliaryTopRightWidth
        let hasValidGap =
            screen.auxiliaryTopLeftWidth > 0 && screen.auxiliaryTopRightWidth > 0
            && gap >= 120 && gap <= 320
        // Slight horizontal cushion covers the physical bevel curve on Apple Silicon displays.
        let width = hasValidGap ? ceil(gap) + 4 : defaultNotchWidth
        return CGSize(width: width, height: ceil(screen.safeAreaTop))
    }

    static func closedSize(
        for screen: NotchScreenMetrics, nonNotchStyle: NotchNonNotchStyle
    ) -> CGSize {
        switch silhouette(for: screen, nonNotchStyle: nonNotchStyle) {
        case .attachedNotch, .none:
            return hardwareNotchSize(for: screen)
        case .floatingPill:
            return CGSize(width: pillWidth, height: pillHeight)
        }
    }

    static func topInset(
        for screen: NotchScreenMetrics,
        nonNotchStyle: NotchNonNotchStyle,
        expanded: Bool
    ) -> CGFloat {
        guard silhouette(for: screen, nonNotchStyle: nonNotchStyle) == .floatingPill else {
            return 0
        }
        return expanded ? expandedPillTopInset : pillTopInset
    }

    static func corners(
        for screen: NotchScreenMetrics,
        nonNotchStyle: NotchNonNotchStyle,
        expanded: Bool
    ) -> NotchCornerRadii {
        switch silhouette(for: screen, nonNotchStyle: nonNotchStyle) {
        case .attachedNotch, .none:
            return expanded ? expandedNotchCorners : closedNotchCorners
        case .floatingPill:
            return expanded ? expandedPillCorners : closedPillCorners
        }
    }

    /// AppKit screen-space rect for the closed island, widened symmetrically for live-activity wings.
    static func closedFrame(
        on screen: NotchScreenMetrics,
        nonNotchStyle: NotchNonNotchStyle,
        leadingWing: CGFloat = 0,
        trailingWing: CGFloat = 0
    ) -> CGRect {
        let base = closedSize(for: screen, nonNotchStyle: nonNotchStyle)
        let wing = max(0, max(leadingWing, trailingWing))
        let maxWidth = max(base.width, screen.frame.width - 24)
        let width = min(base.width + wing * 2, maxWidth)
        let inset = topInset(for: screen, nonNotchStyle: nonNotchStyle, expanded: false)
        return CGRect(
            x: round(screen.frame.midX - width / 2),
            y: screen.frame.maxY - inset - base.height,
            width: width,
            height: base.height)
    }

    /// AppKit screen-space rect for the expanded island, keeping clearance below the physical notch.
    static func expandedSize(for screen: NotchScreenMetrics) -> CGSize {
        let width = min(expandedWidth, max(280, screen.frame.width - 32))
        let clearance = screen.hasHardwareNotch ? ceil(screen.safeAreaTop) : 12
        let height = expandedHeight + max(0, clearance - 12)
        return CGSize(width: width, height: height)
    }

    static func expandedFrame(
        on screen: NotchScreenMetrics, nonNotchStyle: NotchNonNotchStyle
    ) -> CGRect {
        let size = expandedSize(for: screen)
        let inset = topInset(for: screen, nonNotchStyle: nonNotchStyle, expanded: true)
        return CGRect(
            x: round(screen.frame.midX - size.width / 2),
            y: screen.frame.maxY - inset - size.height,
            width: size.width,
            height: size.height)
    }

    /// Host NSPanel frame used during expansion so SwiftUI spring overshoot never clips.
    static func expandedHostFrame(
        on screen: NotchScreenMetrics, nonNotchStyle: NotchNonNotchStyle
    ) -> CGRect {
        let expanded = expandedFrame(on: screen, nonNotchStyle: nonNotchStyle)
        let inset = topInset(for: screen, nonNotchStyle: nonNotchStyle, expanded: true)
        let width = min(expanded.width + hostPaddingX * 2, screen.frame.width)
        let height = expanded.height + inset + hostPaddingBottom
        return CGRect(
            x: round(screen.frame.midX - width / 2),
            y: screen.frame.maxY - height,
            width: width,
            height: height)
    }

    /// Screen-space activation zone that opens the drop tray when dragging files toward the notch.
    static func dragActivationRect(
        on screen: NotchScreenMetrics, nonNotchStyle: NotchNonNotchStyle
    ) -> CGRect {
        let closed = closedFrame(on: screen, nonNotchStyle: nonNotchStyle)
        return CGRect(
            x: closed.minX - dragZonePaddingX,
            y: closed.minY - dragZonePaddingBottom,
            width: closed.width + dragZonePaddingX * 2,
            height: screen.frame.maxY - (closed.minY - dragZonePaddingBottom))
    }

    /// Expanded hit rect padded slightly outward so grazing an edge never causes collapse jitter.
    static func hoverKeepOpenRect(
        on screen: NotchScreenMetrics, nonNotchStyle: NotchNonNotchStyle
    ) -> CGRect {
        let expanded = expandedFrame(on: screen, nonNotchStyle: nonNotchStyle)
        return CGRect(
            x: expanded.minX - hoverExitMargin,
            y: expanded.minY - hoverExitMargin,
            width: expanded.width + hoverExitMargin * 2,
            height: screen.frame.maxY - (expanded.minY - hoverExitMargin))
    }

    /// Screen-space safe zone that Window Gestures and drag-to-snap stay out of around the notch.
    static func safeZoneRect(
        on screen: NotchScreenMetrics,
        nonNotchStyle: NotchNonNotchStyle,
        expanded: Bool,
        isDraggingFiles: Bool
    ) -> CGRect {
        if expanded {
            let keep = hoverKeepOpenRect(on: screen, nonNotchStyle: nonNotchStyle)
            let drag = dragActivationRect(on: screen, nonNotchStyle: nonNotchStyle)
            return keep.union(drag)
        }
        if isDraggingFiles {
            return dragActivationRect(on: screen, nonNotchStyle: nonNotchStyle)
        }
        let closed = closedFrame(on: screen, nonNotchStyle: nonNotchStyle)
        let padX: CGFloat = 44
        let height = max(closed.height, screen.menuBarHeight) + 6
        return CGRect(
            x: closed.minX - padX,
            y: screen.frame.maxY - height,
            width: closed.width + padX * 2,
            height: height)
    }

    /// Keeps file drags just below the menu bar over the notch so macOS never triggers Mission Control.
    static func dragTopBarrierClampY(for screen: NotchScreenMetrics) -> CGFloat {
        ceil(max(screen.menuBarHeight, screen.safeAreaTop, 36)) + 6
    }

    struct DragTopBarrier: Equatable, Sendable {
        let minX: CGFloat
        let maxX: CGFloat
        let screenTopY: CGFloat
        let clampY: CGFloat
    }

    static func clampedDragLocation(_ point: CGPoint, barriers: [DragTopBarrier]) -> CGPoint? {
        for barrier in barriers {
            guard point.x >= barrier.minX, point.x <= barrier.maxX else { continue }
            if point.y >= barrier.screenTopY && point.y < barrier.clampY {
                return CGPoint(x: point.x, y: barrier.clampY)
            }
        }
        return nil
    }
}
