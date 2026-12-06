import Foundation

/// One thing the Home page has to say, and the page a click on it opens.
enum NotchHomeTile: Equatable, Hashable, Sendable {
    case agents(needsYou: Int, working: Int)
    case microphone
    case nowPlaying
    case timer
    case calendar
    case arrival
    case keepAwake
    case charging

    var moduleID: NotchModuleID {
        switch self {
        case .agents: .agents
        case .microphone: .microphone
        case .nowPlaying: .nowPlaying
        case .timer: .timers
        case .calendar: .calendar
        case .arrival: .dropTray
        case .keepAwake: .keepAwake
        case .charging: .battery
        }
    }

    /// Breaks ties when more tiles have news than fit; it never reorders what shows.
    var urgency: Int {
        switch self {
        case .agents(let needsYou, _): needsYou > 0 ? 100 : 60
        case .microphone: 90
        case .timer: 70
        case .calendar: 65
        case .nowPlaying: 55
        case .arrival: 50
        case .keepAwake: 30
        case .charging: 20
        }
    }
}

enum NotchHomeTiles {
    static let limit = 4
    /// A file stays news on Home for this long after it lands in the tray.
    static let arrivalWindow: TimeInterval = 10 * 60
    /// An event shows from this long before it starts until it ends.
    static let calendarLead: TimeInterval = 60 * 60

    /// The most urgent tiles whose page is in `moduleOrder`, laid out in that order.
    static func arrange(
        _ candidates: [NotchHomeTile], moduleOrder: [String], limit: Int = limit
    ) -> [NotchHomeTile] {
        let positions = Dictionary(
            moduleOrder.enumerated().map { ($1, $0) }, uniquingKeysWith: { first, _ in first })
        var seen = Set<NotchModuleID>()
        let eligible = candidates.filter { tile in
            positions[tile.moduleID.rawValue] != nil && seen.insert(tile.moduleID).inserted
        }
        let kept = eligible
            .sorted { lhs, rhs in
                if lhs.urgency != rhs.urgency { return lhs.urgency > rhs.urgency }
                return positions[lhs.moduleID.rawValue, default: 0] < positions[rhs.moduleID.rawValue, default: 0]
            }
            .prefix(max(0, limit))
        return kept.sorted {
            positions[$0.moduleID.rawValue, default: 0] < positions[$1.moduleID.rawValue, default: 0]
        }
    }

    static func isRecentArrival(addedAt: Date, now: Date) -> Bool {
        let age = now.timeIntervalSince(addedAt)
        return age >= 0 && age < arrivalWindow
    }

    static func isEventWorthShowing(start: Date, end: Date, isAllDay: Bool, now: Date) -> Bool {
        guard !isAllDay, end > now else { return false }
        return start.timeIntervalSince(now) <= calendarLead
    }
}
