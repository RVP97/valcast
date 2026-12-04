import CoreGraphics
import Foundation

enum WindowGestureSwipeUpdate: Equatable, Sendable {
    case idle
    case preview(direction: WindowGestureDirection, isStrong: Bool, progress: Double)
    case commit(direction: WindowGestureDirection, isStrong: Bool)
    case cancelled
}

struct WindowGestureSwipeRecognizer: Equatable, Sendable {
    private(set) var accumulatedDelta: CGVector = .zero
    private(set) var lockedDirection: WindowGestureDirection?
    private(set) var isStrong = false
    private(set) var isActive = false

    mutating func begin() {
        accumulatedDelta = .zero
        lockedDirection = nil
        isStrong = false
        isActive = true
    }

    mutating func update(
        fingerDeltaX: CGFloat,
        fingerDeltaY: CGFloat,
        sensitivity: WindowGestureSensitivity,
        diagonalsEnabled: Bool
    ) -> WindowGestureSwipeUpdate {
        guard isActive else { return .idle }

        accumulatedDelta.dx += fingerDeltaX
        accumulatedDelta.dy += fingerDeltaY

        let distance = hypot(accumulatedDelta.dx, accumulatedDelta.dy)
        let deadzone = sensitivity.deadzoneDistance
        let cancelThreshold = deadzone * sensitivity.cancelReturnRatio

        if lockedDirection == nil {
            guard distance >= deadzone else { return .idle }
            lockedDirection = Self.resolveDirection(
                dx: accumulatedDelta.dx,
                dy: accumulatedDelta.dy,
                previous: nil,
                diagonalsEnabled: diagonalsEnabled,
                hysteresisDegrees: sensitivity.hysteresisDegrees
            )
        } else if distance < cancelThreshold {
            lockedDirection = nil
            isStrong = false
            return .idle
        } else {
            lockedDirection = Self.resolveDirection(
                dx: accumulatedDelta.dx,
                dy: accumulatedDelta.dy,
                previous: lockedDirection,
                diagonalsEnabled: diagonalsEnabled,
                hysteresisDegrees: sensitivity.hysteresisDegrees
            )
        }

        guard let direction = lockedDirection else { return .idle }

        let strongThreshold = sensitivity.strongSwipeDistance
        if !isStrong && distance >= strongThreshold {
            isStrong = true
        } else if isStrong && distance < strongThreshold * 0.80 {
            isStrong = false
        }

        let progress = min(1.0, max(0.0, Double((distance - deadzone) / max(1, strongThreshold - deadzone))))
        return .preview(direction: direction, isStrong: isStrong, progress: progress)
    }

    mutating func end() -> WindowGestureSwipeUpdate {
        defer { reset() }
        guard isActive, let direction = lockedDirection else { return .cancelled }
        return .commit(direction: direction, isStrong: isStrong)
    }

    mutating func cancel() -> WindowGestureSwipeUpdate {
        reset()
        return .cancelled
    }

    mutating func reset() {
        accumulatedDelta = .zero
        lockedDirection = nil
        isStrong = false
        isActive = false
    }

    static func resolveDirection(
        dx: CGFloat,
        dy: CGFloat,
        previous: WindowGestureDirection?,
        diagonalsEnabled: Bool,
        hysteresisDegrees: Double
    ) -> WindowGestureDirection {
        let angle = atan2(Double(dy), Double(dx)) * 180.0 / .pi
        let candidates: [WindowGestureDirection] =
            diagonalsEnabled
            ? WindowGestureDirection.allCases
            : [.right, .down, .left, .up]
        let halfSector = diagonalsEnabled ? 22.5 : 45.0

        if let previous, candidates.contains(previous) {
            let delta = angularDistance(angle, previous.centerAngleDegrees)
            if delta <= halfSector + hysteresisDegrees {
                return previous
            }
        }

        var best = candidates[0]
        var bestDistance = angularDistance(angle, best.centerAngleDegrees)
        for candidate in candidates.dropFirst() {
            let distance = angularDistance(angle, candidate.centerAngleDegrees)
            if distance < bestDistance {
                best = candidate
                bestDistance = distance
            }
        }
        return best
    }

    static func angularDistance(_ a: Double, _ b: Double) -> Double {
        var diff = (a - b).truncatingRemainder(dividingBy: 360.0)
        if diff > 180.0 { diff -= 360.0 }
        if diff < -180.0 { diff += 360.0 }
        return abs(diff)
    }
}

enum WindowGesturePinchUpdate: Equatable, Sendable {
    case idle
    case preview(trigger: WindowGestureTrigger, progress: Double)
    case commit(trigger: WindowGestureTrigger)
    case cancelled
}

struct WindowGesturePinchRecognizer: Equatable, Sendable {
    private(set) var accumulatedMagnification: CGFloat = 0
    private(set) var activeTrigger: WindowGestureTrigger?
    private(set) var isActive = false

    mutating func begin() {
        accumulatedMagnification = 0
        activeTrigger = nil
        isActive = true
    }

    mutating func update(
        magnificationDelta: CGFloat,
        sensitivity: WindowGestureSensitivity,
        strongPinchEnabled: Bool
    ) -> WindowGesturePinchUpdate {
        guard isActive else { return .idle }

        accumulatedMagnification += magnificationDelta

        let pinchIn = sensitivity.pinchInThreshold
        let strongPinchIn = sensitivity.strongPinchInThreshold
        let pinchOut = sensitivity.pinchOutThreshold
        let cancelMargin = abs(pinchIn) * 0.55

        if strongPinchEnabled && accumulatedMagnification <= strongPinchIn {
            activeTrigger = .strongPinchIn
        } else if accumulatedMagnification <= pinchIn {
            // Keep strong pinch sticky slightly past its threshold to avoid flicker near the edge.
            if activeTrigger == .strongPinchIn && strongPinchEnabled
                && accumulatedMagnification <= strongPinchIn * 0.85
            {
                activeTrigger = .strongPinchIn
            } else {
                activeTrigger = .pinchIn
            }
        } else if accumulatedMagnification >= pinchOut {
            activeTrigger = .pinchOut
        } else if abs(accumulatedMagnification) < cancelMargin {
            activeTrigger = nil
        }

        guard let trigger = activeTrigger else { return .idle }

        let targetThreshold: CGFloat
        switch trigger {
        case .strongPinchIn: targetThreshold = abs(strongPinchIn)
        case .pinchIn: targetThreshold = abs(pinchIn)
        case .pinchOut: targetThreshold = abs(pinchOut)
        default: targetThreshold = abs(pinchIn)
        }
        let progress = min(1.0, max(0.0, Double(abs(accumulatedMagnification) / max(0.01, targetThreshold))))
        return .preview(trigger: trigger, progress: progress)
    }

    mutating func end() -> WindowGesturePinchUpdate {
        defer { reset() }
        guard isActive, let trigger = activeTrigger else { return .cancelled }
        return .commit(trigger: trigger)
    }

    mutating func cancel() -> WindowGesturePinchUpdate {
        reset()
        return .cancelled
    }

    mutating func reset() {
        accumulatedMagnification = 0
        activeTrigger = nil
        isActive = false
    }
}
