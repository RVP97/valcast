import Foundation

/// One countdown. Running holds its end date, paused its remaining time; never both.
struct TimerItem: Codable, Equatable, Identifiable, Sendable {
    let id: UUID
    let label: String?
    let duration: Int
    private(set) var endDate: Date?
    private(set) var pausedRemaining: TimeInterval?

    init(id: UUID = UUID(), label: String?, duration: Int, startedAt now: Date) {
        self.id = id
        self.label = label
        self.duration = duration
        endDate = now.addingTimeInterval(TimeInterval(duration))
        pausedRemaining = nil
    }

    var isPaused: Bool { pausedRemaining != nil }

    func remaining(at now: Date) -> TimeInterval {
        if let pausedRemaining { return pausedRemaining }
        return max(0, endDate.map { $0.timeIntervalSince(now) } ?? 0)
    }

    func isFinished(at now: Date) -> Bool {
        !isPaused && remaining(at: now) <= 0
    }

    mutating func pause(at now: Date) {
        guard !isPaused else { return }
        pausedRemaining = remaining(at: now)
        endDate = nil
    }

    mutating func resume(at now: Date) {
        guard let pausedRemaining else { return }
        endDate = now.addingTimeInterval(pausedRemaining)
        self.pausedRemaining = nil
    }
}

enum TimerOrder {
    /// Running timers by the one ending first, then paused ones by time left.
    static func sorted(_ timers: [TimerItem], at now: Date) -> [TimerItem] {
        timers.sorted { lhs, rhs in
            if lhs.isPaused != rhs.isPaused { return !lhs.isPaused }
            let left = lhs.remaining(at: now)
            let right = rhs.remaining(at: now)
            return left == right ? lhs.id.uuidString < rhs.id.uuidString : left < right
        }
    }

    /// The soonest moment any running timer ends, which is when the store next has to wake.
    static func nextDeadline(_ timers: [TimerItem]) -> Date? {
        timers.compactMap(\.endDate).min()
    }
}

enum TimerFormatting {
    /// A countdown clock: "4:59", "1:02:03". Rounds up so a timer never reads 0:00 while running.
    static func clock(_ remaining: TimeInterval) -> String {
        let total = max(0, Int(remaining.rounded(.up)))
        let hours = total / 3600
        let minutes = total % 3600 / 60
        let seconds = total % 60
        let paddedSeconds = seconds < 10 ? "0\(seconds)" : "\(seconds)"
        guard hours > 0 else { return "\(minutes):\(paddedSeconds)" }
        let paddedMinutes = minutes < 10 ? "0\(minutes)" : "\(minutes)"
        return "\(hours):\(paddedMinutes):\(paddedSeconds)"
    }

    /// A duration as words in `locale`: "25 min", "1 hr, 30 min".
    static func duration(_ seconds: Int, locale: Locale) -> String {
        Duration.seconds(seconds).formatted(
            .units(allowed: [.hours, .minutes, .seconds], width: .abbreviated)
                .locale(locale))
    }
}
