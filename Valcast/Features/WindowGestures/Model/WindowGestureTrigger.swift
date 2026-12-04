import Foundation

enum WindowGestureTrigger: String, CaseIterable, Codable, Sendable, Identifiable {
    enum Group: String, CaseIterable, Sendable, Identifiable {
        case cardinalSwipes
        case diagonalSwipes
        case pinchAndTap
        case modifiedSwipes

        var id: Self { self }

        var title: String {
            switch self {
            case .cardinalSwipes: return String(localized: "Two-Finger Swipes")
            case .diagonalSwipes: return String(localized: "Diagonal Swipes")
            case .pinchAndTap: return String(localized: "Pinch & Double-Tap")
            case .modifiedSwipes: return String(localized: "Modifier Swipes")
            }
        }
    }

    case swipeLeft = "swipe-left"
    case swipeRight = "swipe-right"
    case swipeUp = "swipe-up"
    case swipeDown = "swipe-down"
    case swipeUpLeft = "swipe-up-left"
    case swipeUpRight = "swipe-up-right"
    case swipeDownLeft = "swipe-down-left"
    case swipeDownRight = "swipe-down-right"
    case pinchIn = "pinch-in"
    case strongPinchIn = "strong-pinch-in"
    case pinchOut = "pinch-out"
    case doubleTap = "double-tap"
    case modifiedSwipeLeft = "modified-swipe-left"
    case modifiedSwipeRight = "modified-swipe-right"

    var id: Self { self }

    var group: Group {
        switch self {
        case .swipeLeft, .swipeRight, .swipeUp, .swipeDown:
            return .cardinalSwipes
        case .swipeUpLeft, .swipeUpRight, .swipeDownLeft, .swipeDownRight:
            return .diagonalSwipes
        case .pinchIn, .strongPinchIn, .pinchOut, .doubleTap:
            return .pinchAndTap
        case .modifiedSwipeLeft, .modifiedSwipeRight:
            return .modifiedSwipes
        }
    }

    var title: String {
        switch self {
        case .swipeLeft: return String(localized: "Swipe Left")
        case .swipeRight: return String(localized: "Swipe Right")
        case .swipeUp: return String(localized: "Swipe Up")
        case .swipeDown: return String(localized: "Swipe Down")
        case .swipeUpLeft: return String(localized: "Swipe Up-Left")
        case .swipeUpRight: return String(localized: "Swipe Up-Right")
        case .swipeDownLeft: return String(localized: "Swipe Down-Left")
        case .swipeDownRight: return String(localized: "Swipe Down-Right")
        case .pinchIn: return String(localized: "Pinch In")
        case .strongPinchIn: return String(localized: "Strong Pinch In")
        case .pinchOut: return String(localized: "Pinch Out")
        case .doubleTap: return String(localized: "Two-Finger Double-Tap")
        case .modifiedSwipeLeft: return String(localized: "Modifier + Swipe Left")
        case .modifiedSwipeRight: return String(localized: "Modifier + Swipe Right")
        }
    }

    var sfSymbol: String {
        switch self {
        case .swipeLeft: return "arrow.left"
        case .swipeRight: return "arrow.right"
        case .swipeUp: return "arrow.up"
        case .swipeDown: return "arrow.down"
        case .swipeUpLeft: return "arrow.up.left"
        case .swipeUpRight: return "arrow.up.right"
        case .swipeDownLeft: return "arrow.down.left"
        case .swipeDownRight: return "arrow.down.right"
        case .pinchIn: return "arrow.down.right.and.arrow.up.left"
        case .strongPinchIn: return "xmark.circle.fill"
        case .pinchOut: return "arrow.up.left.and.arrow.down.right"
        case .doubleTap: return "hand.tap.fill"
        case .modifiedSwipeLeft: return "arrow.left.to.line"
        case .modifiedSwipeRight: return "arrow.right.to.line"
        }
    }

    var defaultAction: WindowGestureAction {
        switch self {
        case .swipeLeft: return .leftHalfOrThird
        case .swipeRight: return .rightHalfOrThird
        case .swipeUp: return .maximizeOrFullScreen
        case .swipeDown: return .restoreOrMinimize
        case .swipeUpLeft: return .topLeftQuarter
        case .swipeUpRight: return .topRightQuarter
        case .swipeDownLeft: return .bottomLeftQuarter
        case .swipeDownRight: return .bottomRightQuarter
        case .pinchIn: return .closeWindow
        case .strongPinchIn: return .none
        case .pinchOut: return .toggleFullScreen
        case .doubleTap: return .center
        case .modifiedSwipeLeft: return .previousDisplay
        case .modifiedSwipeRight: return .nextDisplay
        }
    }

    static func grouped() -> [(group: Group, triggers: [WindowGestureTrigger])] {
        Group.allCases.compactMap { group in
            let triggers = allCases.filter { $0.group == group }
            return triggers.isEmpty ? nil : (group, triggers)
        }
    }
}
