import Foundation

struct KeyboardCleanPoint: Equatable, Sendable {
    let x: Double
    let y: Double
}

struct KeyboardCleanRect: Equatable, Sendable {
    let x: Double
    let y: Double
    let width: Double
    let height: Double

    func contains(_ point: KeyboardCleanPoint) -> Bool {
        width > 0 && height > 0
            && point.x >= x && point.x <= x + width
            && point.y >= y && point.y <= y + height
    }

    /// Converts an AppKit global rect (bottom-left) to Quartz display space (top-left).
    static func fromAppKit(
        x: Double,
        y: Double,
        width: Double,
        height: Double,
        primaryScreenHeight: Double
    ) -> Self {
        Self(x: x, y: primaryScreenHeight - (y + height), width: width, height: height)
    }
}

enum KeyboardCleanPointerEventKind: Equatable, Sendable {
    case leftDown
    case leftDragged
    case leftUp
    case secondaryDown
    case secondaryDragged
    case secondaryUp
    case scroll
}

enum KeyboardCleanPointerDecision: Equatable, Sendable {
    case allow
    case block
}

/// Blocks pointer clicks and scrolls while always passing left clicks aimed at Unlock controls.
struct KeyboardCleanPointerFilter: Equatable, Sendable {
    var allowedRects: [KeyboardCleanRect]
    private(set) var activeAllowedLeftPress = false

    init(allowedRects: [KeyboardCleanRect] = []) {
        self.allowedRects = allowedRects
    }

    mutating func reset() {
        activeAllowedLeftPress = false
    }

    mutating func evaluate(
        kind: KeyboardCleanPointerEventKind,
        location: KeyboardCleanPoint
    ) -> KeyboardCleanPointerDecision {
        switch kind {
        case .leftDown:
            if allowedRects.contains(where: { $0.contains(location) }) {
                activeAllowedLeftPress = true
                return .allow
            }
            activeAllowedLeftPress = false
            return .block

        case .leftDragged:
            return activeAllowedLeftPress ? .allow : .block

        case .leftUp:
            guard activeAllowedLeftPress else { return .block }
            activeAllowedLeftPress = false
            return .allow

        case .secondaryDown, .secondaryDragged, .secondaryUp, .scroll:
            return .block
        }
    }
}
