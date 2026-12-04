import Foundation

struct MouseScrollAcceleration: Equatable, Sendable {
    /// Ticks spaced further apart than this stay at 1.0x for crisp single-notch precision.
    static let streakWindow: TimeInterval = 0.16
    /// Consecutive rapid ticks needed to reach the configured acceleration ceiling.
    static let fullRampTicks: Double = 6.0

    private var lastTimestamp: TimeInterval?
    private var lastDirectionX: Int = 0
    private var lastDirectionY: Int = 0
    private var streak: Int = 0

    mutating func reset() {
        lastTimestamp = nil
        lastDirectionX = 0
        lastDirectionY = 0
        streak = 0
    }

    mutating func sample(
        directionX: Int,
        directionY: Int,
        at timestamp: TimeInterval,
        maxMultiplier: Double
    ) -> Double {
        let clampedCeiling = max(1.0, maxMultiplier)
        let sameDirection = directionX == lastDirectionX && directionY == lastDirectionY
        let isRapid: Bool
        if let lastTimestamp {
            let delta = timestamp - lastTimestamp
            isRapid = delta >= 0 && delta <= Self.streakWindow && sameDirection
        } else {
            isRapid = false
        }

        self.lastTimestamp = timestamp
        self.lastDirectionX = directionX
        self.lastDirectionY = directionY

        if isRapid {
            streak = min(streak + 1, Int(Self.fullRampTicks) + 4)
        } else {
            streak = 0
            return 1.0
        }

        let progress = min(1.0, Double(streak) / Self.fullRampTicks)
        // Ease-out quadratic curve ramps quickly during flicks without sudden spikes.
        let eased = 1.0 - (1.0 - progress) * (1.0 - progress)
        return 1.0 + (clampedCeiling - 1.0) * eased
    }
}
