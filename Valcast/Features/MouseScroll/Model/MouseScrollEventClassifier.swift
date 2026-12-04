import Foundation

enum MouseScrollTag {
    /// ASCII "TCMS" marker stamped on synthetic events so the event tap never re-intercepts them.
    static let synthetic: Int64 = 0x5443_4D53
}

struct MouseScrollInputEvent: Equatable, Sendable {
    var deltaY: Double
    var deltaX: Double
    var isContinuous: Bool
    var scrollPhase: Int64
    var momentumPhase: Int64
    var modifierFlags: UInt64
    var userData: Int64
    var timestamp: TimeInterval

    init(
        deltaY: Double,
        deltaX: Double = 0,
        isContinuous: Bool = false,
        scrollPhase: Int64 = 0,
        momentumPhase: Int64 = 0,
        modifierFlags: UInt64 = 0,
        userData: Int64 = 0,
        timestamp: TimeInterval = 0
    ) {
        self.deltaY = deltaY
        self.deltaX = deltaX
        self.isContinuous = isContinuous
        self.scrollPhase = scrollPhase
        self.momentumPhase = momentumPhase
        self.modifierFlags = modifierFlags
        self.userData = userData
        self.timestamp = timestamp
    }
}

enum MouseScrollSourceKind: Equatable, Sendable {
    case synthetic
    case discreteMouseWheel
    case continuousDevice
}

enum MouseScrollEventClassifier {
    static func classify(_ event: MouseScrollInputEvent) -> MouseScrollSourceKind {
        if event.userData == MouseScrollTag.synthetic {
            return .synthetic
        }
        if !event.isContinuous && event.scrollPhase == 0 && event.momentumPhase == 0 {
            return .discreteMouseWheel
        }
        return .continuousDevice
    }
}
