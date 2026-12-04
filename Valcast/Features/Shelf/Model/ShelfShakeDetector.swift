import Foundation

enum ShelfShakeSensitivity: String, CaseIterable, Codable, Equatable, Sendable {
    case low
    case medium
    case high

    var title: String {
        switch self {
        case .low: return String(localized: "Low")
        case .medium: return String(localized: "Medium")
        case .high: return String(localized: "High")
        }
    }

    var requiredReversals: Int {
        switch self {
        case .low: return 4
        case .medium: return 3
        case .high: return 2
        }
    }

    var minimumStrokeDistance: Double {
        switch self {
        case .low: return 36
        case .medium: return 24
        case .high: return 18
        }
    }

    var timeWindow: TimeInterval {
        switch self {
        case .low: return 0.65
        case .medium: return 0.75
        case .high: return 0.80
        }
    }
}

enum ShelfShakeModifier: String, CaseIterable, Codable, Equatable, Sendable {
    case none
    case shift
    case option
    case control
    case command

    var title: String {
        switch self {
        case .none: return String(localized: "None")
        case .shift: return String(localized: "Shift (⇧)")
        case .option: return String(localized: "Option (⌥)")
        case .control: return String(localized: "Control (⌃)")
        case .command: return String(localized: "Command (⌘)")
        }
    }
}

/// Detects rapid horizontal cursor reversals during an active macOS drag session.
struct ShelfShakeDetector: Equatable, Sendable {
    private enum Direction: Equatable, Sendable {
        case left
        case right
    }

    private static let idleResetGap: TimeInterval = 0.32
    private static let verticalNoiseRatio: Double = 1.55
    private static let cooldownDuration: TimeInterval = 1.0

    private var activeDragChangeCount: Int?
    private var lastX: Double?
    private var lastY: Double?
    private var lastTimestamp: TimeInterval?
    private var direction: Direction?
    private var anchorX: Double = 0
    private var strokeVerticalDelta: Double = 0
    private var reversalTimestamps: [TimeInterval] = []
    private var lastTriggeredAt: TimeInterval?

    mutating func reset() {
        activeDragChangeCount = nil
        lastX = nil
        lastY = nil
        lastTimestamp = nil
        direction = nil
        anchorX = 0
        strokeVerticalDelta = 0
        reversalTimestamps.removeAll()
    }

    mutating func record(
        x: Double,
        y: Double,
        timestamp: TimeInterval,
        dragChangeCount: Int,
        sensitivity: ShelfShakeSensitivity
    ) -> Bool {
        if let lastTriggeredAt, timestamp - lastTriggeredAt < Self.cooldownDuration {
            return false
        }
        if activeDragChangeCount != dragChangeCount {
            reset()
            activeDragChangeCount = dragChangeCount
            lastX = x
            lastY = y
            lastTimestamp = timestamp
            anchorX = x
            return false
        }
        if let prevTime = lastTimestamp, timestamp - prevTime > Self.idleResetGap {
            direction = nil
            anchorX = x
            strokeVerticalDelta = 0
            reversalTimestamps.removeAll()
        }
        guard let prevX = lastX, let prevY = lastY else {
            lastX = x
            lastY = y
            lastTimestamp = timestamp
            anchorX = x
            return false
        }

        let dx = x - prevX
        let dy = abs(y - prevY)
        lastX = x
        lastY = y
        lastTimestamp = timestamp

        guard abs(dx) >= 1.5 else { return false }
        strokeVerticalDelta += dy
        let stepDirection: Direction = dx > 0 ? .right : .left

        if direction == nil {
            direction = stepDirection
            anchorX = prevX
            strokeVerticalDelta = dy
            return false
        }

        if stepDirection != direction {
            let strokeHorizontal = abs(prevX - anchorX)
            let isHorizontalEnough = strokeVerticalDelta <= max(strokeHorizontal * Self.verticalNoiseRatio, 24)
            if strokeHorizontal >= sensitivity.minimumStrokeDistance, isHorizontalEnough {
                reversalTimestamps.append(timestamp)
                let cutoff = timestamp - sensitivity.timeWindow
                reversalTimestamps.removeAll { $0 < cutoff }
                if reversalTimestamps.count >= sensitivity.requiredReversals {
                    lastTriggeredAt = timestamp
                    reset()
                    return true
                }
            }
            direction = stepDirection
            anchorX = prevX
            strokeVerticalDelta = dy
        }
        return false
    }
}
