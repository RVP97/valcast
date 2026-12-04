import Foundation

/// Compact menu bar remaining-time label and tick cadence so the timer wakes only on visible changes.
enum KeepAwakeCountdown {
    /// Returns a compact label like "2h 15m", "45m", or "28s", or nil once expired.
    static func label(until end: Date, now: Date) -> String? {
        let remaining = end.timeIntervalSince(now)
        guard remaining > 0 else { return nil }
        let totalSeconds = Int(ceil(remaining))
        if totalSeconds < 60 {
            return "\(totalSeconds)s"
        }
        let totalMinutes = Int(ceil(remaining / 60))
        let hours = totalMinutes / 60
        let minutes = totalMinutes % 60
        if hours > 0 {
            return minutes > 0 ? "\(hours)h \(minutes)m" : "\(hours)h"
        }
        return "\(minutes)m"
    }

    /// Seconds to wait until the formatted label next changes, capped at 60s for wall-clock safety.
    static func nextTickDelay(until end: Date, now: Date) -> TimeInterval? {
        let remaining = end.timeIntervalSince(now)
        guard remaining > 0 else { return nil }
        if remaining <= 60 {
            let frac = remaining.truncatingRemainder(dividingBy: 1)
            return max(frac > 0.05 ? frac : 1, 0.2)
        }
        let mod = remaining.truncatingRemainder(dividingBy: 60)
        return max(mod > 0.05 ? mod : 60, 0.2)
    }
}
