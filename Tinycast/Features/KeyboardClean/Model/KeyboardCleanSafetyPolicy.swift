import Foundation

/// Safety bounds guaranteeing a user can never lock themselves out of their Mac.
enum KeyboardCleanSafetyPolicy {
    static let defaultDurationSeconds = 60
    static let mandatoryPointerLockSeconds = 60
    static let extendStepSeconds = 30
    static let minimumTimeoutSeconds = 15
    static let maximumConfiguredSeconds = 300
    static let maximumSessionSeconds = 600
    static let durationPresets = [30, 60, 120, 300]

    static func clampedConfiguredDuration(_ seconds: Int) -> Int {
        guard seconds > 0 else { return 0 }
        return min(max(seconds, minimumTimeoutSeconds), maximumConfiguredSeconds)
    }

    /// Pointer lock always enforces a finite countdown so a stuck pointer cannot brick the session.
    static func effectiveDuration(configuredSeconds: Int, lockPointer: Bool) -> Int? {
        let clamped = clampedConfiguredDuration(configuredSeconds)
        if lockPointer {
            return clamped > 0 ? clamped : mandatoryPointerLockSeconds
        }
        return clamped > 0 ? clamped : nil
    }

    static func extendedDeadline(
        current: Date?,
        now: Date,
        stepSeconds: Int = extendStepSeconds
    ) -> Date {
        let step = max(1, stepSeconds)
        let base = max(current ?? now, now)
        let proposed = base.addingTimeInterval(TimeInterval(step))
        let cap = now.addingTimeInterval(TimeInterval(maximumSessionSeconds))
        return min(proposed, cap)
    }
}
