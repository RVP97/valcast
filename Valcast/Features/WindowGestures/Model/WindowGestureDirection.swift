import Foundation

enum WindowGestureDirection: String, CaseIterable, Codable, Sendable, Identifiable {
    case left
    case right
    case up
    case down
    case upLeft = "up-left"
    case upRight = "up-right"
    case downLeft = "down-left"
    case downRight = "down-right"

    var id: Self { self }

    var isDiagonal: Bool {
        switch self {
        case .upLeft, .upRight, .downLeft, .downRight: return true
        case .left, .right, .up, .down: return false
        }
    }

    var isCardinal: Bool { !isDiagonal }

    var isHorizontal: Bool { self == .left || self == .right }

    var isVertical: Bool { self == .up || self == .down }

    var centerAngleDegrees: Double {
        switch self {
        case .right: return 0
        case .downRight: return 45
        case .down: return 90
        case .downLeft: return 135
        case .left: return 180
        case .upLeft: return -135
        case .up: return -90
        case .upRight: return -45
        }
    }

    var trigger: WindowGestureTrigger {
        switch self {
        case .left: return .swipeLeft
        case .right: return .swipeRight
        case .up: return .swipeUp
        case .down: return .swipeDown
        case .upLeft: return .swipeUpLeft
        case .upRight: return .swipeUpRight
        case .downLeft: return .swipeDownLeft
        case .downRight: return .swipeDownRight
        }
    }

    var title: String {
        switch self {
        case .left: return String(localized: "Left")
        case .right: return String(localized: "Right")
        case .up: return String(localized: "Up")
        case .down: return String(localized: "Down")
        case .upLeft: return String(localized: "Up-Left")
        case .upRight: return String(localized: "Up-Right")
        case .downLeft: return String(localized: "Down-Left")
        case .downRight: return String(localized: "Down-Right")
        }
    }

    var sfSymbol: String {
        switch self {
        case .left: return "arrow.left"
        case .right: return "arrow.right"
        case .up: return "arrow.up"
        case .down: return "arrow.down"
        case .upLeft: return "arrow.up.left"
        case .upRight: return "arrow.up.right"
        case .downLeft: return "arrow.down.left"
        case .downRight: return "arrow.down.right"
        }
    }
}
