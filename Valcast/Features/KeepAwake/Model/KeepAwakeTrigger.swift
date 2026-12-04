import Foundation

/// A weekly recurring window; `weekdays` uses Calendar's 1 (Sunday) through 7 (Saturday).
struct KeepAwakeSchedule: Codable, Equatable, Hashable, Sendable {
    static let allWeekdays: Set<Int> = [1, 2, 3, 4, 5, 6, 7]
    static let workdays: Set<Int> = [2, 3, 4, 5, 6]
    static let minutesPerDay = 24 * 60

    var weekdays: Set<Int>
    /// Minutes since midnight (0..<1440).
    var startMinutes: Int
    /// Minutes since midnight (0..<1440); `<= startMinutes` spans past midnight into the next day.
    var endMinutes: Int

    init(weekdays: Set<Int> = Self.workdays, startMinutes: Int = 9 * 60, endMinutes: Int = 17 * 60) {
        self.weekdays = weekdays.filter { (1...7).contains($0) }
        self.startMinutes = Self.clampMinute(startMinutes)
        self.endMinutes = Self.clampMinute(endMinutes)
    }

    var isOvernight: Bool { endMinutes <= startMinutes }

    func matches(date: Date, calendar: Calendar) -> Bool {
        guard !weekdays.isEmpty else { return false }
        let components = calendar.dateComponents([.weekday, .hour, .minute], from: date)
        guard let weekday = components.weekday,
            let hour = components.hour,
            let minute = components.minute
        else { return false }
        let current = hour * 60 + minute

        if !isOvernight {
            return weekdays.contains(weekday) && current >= startMinutes && current < endMinutes
        }
        if weekdays.contains(weekday) && current >= startMinutes {
            return true
        }
        let previousWeekday = weekday == 1 ? 7 : weekday - 1
        return weekdays.contains(previousWeekday) && current < endMinutes
    }

    /// Seconds until the next start or end boundary strictly after `date`, or nil when empty.
    func secondsUntilNextTransition(after date: Date, calendar: Calendar) -> TimeInterval? {
        guard !weekdays.isEmpty else { return nil }
        let components = calendar.dateComponents([.weekday, .hour, .minute, .second], from: date)
        guard let weekday = components.weekday,
            let hour = components.hour,
            let minute = components.minute,
            let second = components.second
        else { return nil }

        let nowSeconds = (hour * 60 + minute) * 60 + second
        let daySeconds = Self.minutesPerDay * 60
        var best: Int?

        for offset in 0...7 {
            let day = ((weekday - 1 + offset) % 7) + 1
            let previousDay = day == 1 ? 7 : day - 1
            var boundaries: [Int] = []
            if weekdays.contains(day) {
                boundaries.append(startMinutes * 60)
                if !isOvernight { boundaries.append(endMinutes * 60) }
            }
            if isOvernight && weekdays.contains(previousDay) {
                boundaries.append(endMinutes * 60)
            }
            for boundary in boundaries {
                let delta = offset * daySeconds + boundary - nowSeconds
                if delta > 0, best == nil || delta < best! {
                    best = delta
                }
            }
        }
        return best.map(TimeInterval.init)
    }

    private static func clampMinute(_ value: Int) -> Int {
        min(max(value, 0), minutesPerDay - 1)
    }
}

enum KeepAwakeTriggerKind: Codable, Equatable, Hashable, Sendable {
    case app(bundleID: String, onlyWhenFrontmost: Bool)
    case powerAdapter
    case externalDisplay
    case schedule(KeepAwakeSchedule)
}

struct KeepAwakeTrigger: Identifiable, Codable, Equatable, Hashable, Sendable {
    var id: UUID
    var isEnabled: Bool
    var kind: KeepAwakeTriggerKind
    var allowClosedLid: Bool

    init(
        id: UUID = UUID(),
        isEnabled: Bool = true,
        kind: KeepAwakeTriggerKind,
        allowClosedLid: Bool = false
    ) {
        self.id = id
        self.isEnabled = isEnabled
        self.kind = kind
        self.allowClosedLid = allowClosedLid
    }

    func matches(snapshot: KeepAwakeSystemSnapshot, calendar: Calendar) -> Bool {
        guard isEnabled else { return false }
        switch kind {
        case .app(let bundleID, let onlyWhenFrontmost):
            if onlyWhenFrontmost {
                return snapshot.frontmostBundleID == bundleID
            }
            return snapshot.runningBundleIDs.contains(bundleID)
        case .powerAdapter:
            return snapshot.powerSource == .ac
        case .externalDisplay:
            return snapshot.hasExternalDisplay
        case .schedule(let schedule):
            return schedule.matches(date: snapshot.now, calendar: calendar)
        }
    }
}
