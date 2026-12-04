import CoreGraphics
import Foundation

enum WindowGesturePreviewVisual: Equatable, Sendable {
    case frame(rect: CGRect, title: String, symbol: String)
    case badge(anchorRect: CGRect, title: String, subtitle: String?, symbol: String, destructive: Bool)
}

struct WindowGestureResolution: Equatable, Sendable {
    let action: WindowGestureAction
    let preview: WindowGesturePreviewVisual
}

enum WindowGesturePreviewPlan {
    private static let matchTolerance: CGFloat = 12

    struct Context: Equatable, Sendable {
        var windowFrame: CGRect
        var screens: [WindowPlacementEngine.Screen]
        var gap: CGFloat
        var isFullScreen: Bool
        var restoreFrame: CGRect?
        var wrapsDisplays: Bool
        var keepsProportions: Bool
        var appName: String?
    }

    static func trigger(
        for direction: WindowGestureDirection,
        modifierFlags: UInt64,
        config: WindowGestureConfig
    ) -> WindowGestureTrigger {
        if config.displaySwipeModifier.matches(rawFlags: modifierFlags) {
            if direction == .left { return .modifiedSwipeLeft }
            if direction == .right { return .modifiedSwipeRight }
        }
        return direction.trigger
    }

    /// Swish-style secondary (Shift) and general (Control) modifier overrides for swipes.
    static func swipeAction(
        for direction: WindowGestureDirection,
        isStrong: Bool,
        modifierFlags: UInt64,
        context: Context,
        config: WindowGestureConfig
    ) -> WindowGestureAction {
        if config.displaySwipeModifier.matches(rawFlags: modifierFlags),
            direction == .left || direction == .right
        {
            return config.mappings.action(for: direction == .left ? .modifiedSwipeLeft : .modifiedSwipeRight)
        }

        let shiftHeld = (modifierFlags & CGEventFlags.maskShift.rawValue) != 0
            && config.superchargeModifier != .shift
            && config.superchargeModifier != .shiftOption
        if shiftHeld {
            switch direction {
            case .left:
                if isStrong || isApproximatelyPlaced(as: .firstThird, context: context) {
                    return .firstTwoThirds
                }
                return .firstThird
            case .right:
                if isStrong || isApproximatelyPlaced(as: .lastThird, context: context) {
                    return .lastTwoThirds
                }
                return .lastThird
            case .up:
                if isStrong || isApproximatelyPlaced(as: .topHalf, context: context) {
                    return .centerThird
                }
                return .topHalf
            case .down:
                if isStrong || isApproximatelyPlaced(as: .bottomHalf, context: context) {
                    return .almostMaximize
                }
                return .bottomHalf
            case .upLeft: return .topLeftQuarter
            case .upRight: return .topRightQuarter
            case .downLeft: return .bottomLeftQuarter
            case .downRight: return .bottomRightQuarter
            }
        }

        let controlHeld = (modifierFlags & CGEventFlags.maskControl.rawValue) != 0
            && config.superchargeModifier != .control
            && config.displaySwipeModifier != .control
        if controlHeld {
            switch direction {
            case .down: return isStrong ? .quitApp : .closeWindow
            case .up: return .toggleFullScreen
            case .left: return .previousSpace
            case .right: return .nextSpace
            default: break
            }
        }

        return config.mappings.action(for: direction.trigger)
    }

    /// Whether pushing a swipe further unlocks a distinct strong-swipe action.
    static func hasStrongVariant(
        for direction: WindowGestureDirection,
        modifierFlags: UInt64,
        context: Context,
        config: WindowGestureConfig
    ) -> Bool {
        let normalAction = swipeAction(
            for: direction,
            isStrong: false,
            modifierFlags: modifierFlags,
            context: context,
            config: config
        )
        let strongAction = swipeAction(
            for: direction,
            isStrong: true,
            modifierFlags: modifierFlags,
            context: context,
            config: config
        )
        let normalResolved = resolveCompoundAction(normalAction, isStrong: false, context: context)
        let strongResolved = resolveCompoundAction(strongAction, isStrong: true, context: context)
        return normalResolved != strongResolved && strongResolved != .none
    }

    static func resolve(
        configuredAction: WindowGestureAction,
        isStrong: Bool,
        context: Context
    ) -> WindowGestureResolution? {
        guard configuredAction != .none else { return nil }

        let effective = resolveCompoundAction(
            configuredAction,
            isStrong: isStrong,
            context: context
        )
        guard effective != .none else { return nil }

        if let command = effective.windowCommand,
            let catalogued = WindowCommandCatalog.command(id: command),
            catalogued.kind == .geometry || catalogued.kind == .restore
        {
            let placement = WindowPlacementEngine.placement(
                for: WindowPlacementEngine.Input(
                    command: command,
                    windowFrame: context.windowFrame,
                    screens: context.screens,
                    gap: context.gap,
                    step: 0,
                    cycle: .off,
                    originScreenID: nil,
                    restoreFrame: context.restoreFrame,
                    lastTileCommand: nil,
                    wrapsDisplays: context.wrapsDisplays,
                    keepsProportions: context.keepsProportions
                )
            )
            if let placement {
                return WindowGestureResolution(
                    action: effective,
                    preview: .frame(
                        rect: placement.frame,
                        title: effective.shortPreviewTitle,
                        symbol: effective.sfSymbol
                    )
                )
            }
            if command == .nextDisplay || command == .previousDisplay {
                return nil
            }
        }

        return WindowGestureResolution(
            action: effective,
            preview: .badge(
                anchorRect: context.windowFrame,
                title: effective.shortPreviewTitle,
                subtitle: context.appName,
                symbol: effective.sfSymbol,
                destructive: effective.isDestructive
            )
        )
    }

    static func resolveCompoundAction(
        _ action: WindowGestureAction,
        isStrong: Bool,
        context: Context
    ) -> WindowGestureAction {
        switch action {
        case .leftHalfOrThird:
            if isApproximatelyPlaced(as: .firstThird, context: context) {
                return .firstTwoThirds
            }
            if isStrong || isApproximatelyPlaced(as: .leftHalf, context: context) {
                return .firstThird
            }
            return .leftHalf
        case .leftHalfOrPreviousDisplay:
            if isStrong || isApproximatelyPlaced(as: .leftHalf, context: context) {
                return context.screens.count > 1 ? .previousDisplay : .leftHalf
            }
            return .leftHalf
        case .rightHalfOrThird:
            if isApproximatelyPlaced(as: .lastThird, context: context) {
                return .lastTwoThirds
            }
            if isStrong || isApproximatelyPlaced(as: .rightHalf, context: context) {
                return .lastThird
            }
            return .rightHalf
        case .rightHalfOrNextDisplay:
            if isStrong || isApproximatelyPlaced(as: .rightHalf, context: context) {
                return context.screens.count > 1 ? .nextDisplay : .rightHalf
            }
            return .rightHalf
        case .maximizeOrFullScreen:
            if context.isFullScreen {
                return .toggleFullScreen
            }
            if !isStrong {
                if isApproximatelyPlaced(as: .leftHalf, context: context) {
                    return .topLeftQuarter
                }
                if isApproximatelyPlaced(as: .rightHalf, context: context) {
                    return .topRightQuarter
                }
            }
            if isStrong || isApproximatelyPlaced(as: .maximize, context: context) {
                return .toggleFullScreen
            }
            return .maximize
        case .restoreOrMinimize:
            if context.isFullScreen {
                return .toggleFullScreen
            }
            if isStrong {
                return .hideApp
            }
            if let restore = context.restoreFrame,
                !approximatelyEqual(context.windowFrame, restore)
            {
                return .restore
            }
            if isApproximatelyPlaced(as: .leftHalf, context: context) {
                return .bottomLeftQuarter
            }
            if isApproximatelyPlaced(as: .rightHalf, context: context) {
                return .bottomRightQuarter
            }
            return .minimize
        case .minimizeOrHide:
            return isStrong ? .hideApp : .minimize
        default:
            return action
        }
    }

    static func dockPreview(
        action: WindowGestureDockAction,
        cursor: CGPoint,
        appName: String?
    ) -> WindowGesturePreviewVisual? {
        guard action != .none else { return nil }
        let anchor = CGRect(x: cursor.x - 120, y: cursor.y - 120, width: 240, height: 100)
        return .badge(
            anchorRect: anchor,
            title: action.title,
            subtitle: appName,
            symbol: action.sfSymbol,
            destructive: action.isDestructive
        )
    }

    private static func isApproximatelyPlaced(
        as command: WindowCommand.ID,
        context: Context
    ) -> Bool {
        guard let placement = WindowPlacementEngine.placement(
            for: WindowPlacementEngine.Input(
                command: command,
                windowFrame: context.windowFrame,
                screens: context.screens,
                gap: context.gap,
                step: 0,
                cycle: .off,
                wrapsDisplays: context.wrapsDisplays,
                keepsProportions: context.keepsProportions
            )
        ) else { return false }
        return approximatelyEqual(context.windowFrame, placement.frame)
    }

    private static func approximatelyEqual(_ a: CGRect, _ b: CGRect) -> Bool {
        abs(a.minX - b.minX) <= matchTolerance
            && abs(a.minY - b.minY) <= matchTolerance
            && abs(a.width - b.width) <= matchTolerance
            && abs(a.height - b.height) <= matchTolerance
    }
}
