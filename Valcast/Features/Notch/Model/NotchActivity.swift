import Foundation

struct NotchActivityFilter: Equatable, Sendable {
    var showsNowPlaying: Bool = true
    var showsTimers: Bool = true
    var showsKeepAwake: Bool = true
    var showsCharging: Bool = true
    var showsVolumeHUD: Bool = true
    var showsBatteryHUD: Bool = true
    var showsTimerFinishedHUD: Bool = true
    var showsMicrophone: Bool = true
    var showsDownloadsHUD: Bool = true
    var showsScreenshotsHUD: Bool = true
}

enum NotchLiveActivity: Equatable, Sendable {
    case nowPlaying(title: String, artist: String, isPlaying: Bool)
    case timer(id: UUID, label: String?, endDate: Date, duration: Int)
    case keepAwake(end: Date?)
    case charging(percentage: Int, isCharged: Bool)
    /// `mood` is set only while the agent face is on, which also keeps a resting session showing.
    case agents(needsYou: Int, working: Int, mood: NotchAgentMood?)
    case microphone(NotchCallSession)

    var priority: Int {
        switch self {
        case .agents(let needsYou, _, let mood): mood?.priority ?? (needsYou > 0 ? 50 : 25)
        case .microphone: 45
        case .timer: 40
        case .nowPlaying: 30
        case .keepAwake: 20
        case .charging: 10
        }
    }

    var wingWidth: Double {
        switch self {
        case .nowPlaying: 44
        case .timer: 62
        case .keepAwake: 52
        case .charging: 54
        case .agents: 48
        case .microphone: 58
        }
    }
}

enum NotchTransientHUD: Equatable, Sendable {
    case volume(level: Double, isMuted: Bool)
    case battery(percentage: Int, isCharging: Bool, isPluggedIn: Bool)
    case timerFinished(title: String)
    case agentFinished(AgentFinishedBanner)
    case fileArrived(NotchFileArrival)

    var defaultDuration: TimeInterval {
        switch self {
        case .fileArrived: 4
        case .volume: 1.5
        case .battery: 2.2
        case .timerFinished: 3.5
        case .agentFinished: 5
        }
    }

    var priority: Int {
        switch self {
        case .agentFinished: 35
        case .fileArrived: 25
        case .timerFinished: 30
        case .battery: 20
        case .volume: 10
        }
    }

    var wingWidth: Double {
        switch self {
        case .volume: 74
        case .battery: 76
        case .timerFinished: 86
        case .agentFinished, .fileArrived: 120
        }
    }

    var kind: Kind {
        switch self {
        case .volume: .volume
        case .battery: .battery
        case .timerFinished: .timerFinished
        case .agentFinished: .agentFinished
        case .fileArrived: .fileArrived
        }
    }

    enum Kind: Equatable, Sendable {
        case volume, battery, timerFinished, agentFinished, fileArrived
    }
}

/// A coding agent's finished turn; the line counts are the working tree's uncommitted diff.
struct AgentFinishedBanner: Equatable, Sendable {
    let project: String
    let duration: TimeInterval?
    let insertions: Int?
    let deletions: Int?
}

struct NotchActiveHUD: Equatable, Sendable {
    let hud: NotchTransientHUD
    let expiresAt: Date
}

enum NotchClosedPresentation: Equatable, Sendable {
    case idle
    case dragHint
    case live(NotchLiveActivity)
    case transient(NotchTransientHUD)

    var wingWidth: Double {
        switch self {
        case .idle: 0
        case .dragHint: 64
        case .live(let activity): activity.wingWidth
        case .transient(let hud): hud.wingWidth
        }
    }
}

/// Pure priority queue for transient HUD notifications and closed-state live activities.
struct NotchActivityQueue: Equatable, Sendable {
    private(set) var currentHUD: NotchActiveHUD?
    private(set) var pendingHUDs: [NotchTransientHUD] = []

    /// Enqueues or coalesces a transient HUD; higher-priority or same-kind updates take over immediately.
    mutating func enqueue(_ hud: NotchTransientHUD, now: Date, filter: NotchActivityFilter) {
        guard isAllowed(hud, filter: filter) else { return }
        expire(at: now)
        if let active = currentHUD {
            if active.hud.kind == hud.kind || hud.priority >= active.hud.priority {
                currentHUD = NotchActiveHUD(
                    hud: hud, expiresAt: now.addingTimeInterval(hud.defaultDuration))
                return
            }
            pendingHUDs.removeAll { $0.kind == hud.kind }
            pendingHUDs.append(hud)
            return
        }
        currentHUD = NotchActiveHUD(
            hud: hud, expiresAt: now.addingTimeInterval(hud.defaultDuration))
    }

    /// Drops an expired HUD and promotes the highest-priority pending item, if any.
    mutating func expire(at now: Date) {
        guard let active = currentHUD, active.expiresAt <= now else { return }
        currentHUD = nil
        guard let nextIndex = pendingHUDs.indices.max(by: {
            pendingHUDs[$0].priority < pendingHUDs[$1].priority
        }) else { return }
        let next = pendingHUDs.remove(at: nextIndex)
        currentHUD = NotchActiveHUD(
            hud: next, expiresAt: now.addingTimeInterval(next.defaultDuration))
    }

    /// Ends the showing HUD now, as a click on it has answered it.
    mutating func dismissCurrent(now: Date) {
        guard let active = currentHUD else { return }
        currentHUD = NotchActiveHUD(hud: active.hud, expiresAt: now)
        expire(at: now)
    }

    mutating func clear() {
        currentHUD = nil
        pendingHUDs = []
    }

    func nextExpiration(after now: Date) -> Date? {
        guard let active = currentHUD, active.expiresAt > now else { return nil }
        return active.expiresAt
    }

    func presentation(
        liveActivities: [NotchLiveActivity],
        isDraggingFiles: Bool,
        filter: NotchActivityFilter,
        now: Date
    ) -> NotchClosedPresentation {
        if isDraggingFiles { return .dragHint }
        if let active = currentHUD, active.expiresAt > now, isAllowed(active.hud, filter: filter) {
            return .transient(active.hud)
        }
        let eligible = liveActivities.filter { isAllowed($0, filter: filter) }
        if let top = eligible.max(by: { $0.priority < $1.priority }) {
            return .live(top)
        }
        return .idle
    }

    private func isAllowed(_ activity: NotchLiveActivity, filter: NotchActivityFilter) -> Bool {
        switch activity {
        case .nowPlaying: filter.showsNowPlaying
        case .timer: filter.showsTimers
        case .keepAwake: filter.showsKeepAwake
        case .charging: filter.showsCharging
        case .agents: true
        case .microphone: filter.showsMicrophone
        }
    }

    private func isAllowed(_ hud: NotchTransientHUD, filter: NotchActivityFilter) -> Bool {
        switch hud {
        case .volume: filter.showsVolumeHUD
        case .battery: filter.showsBatteryHUD
        case .timerFinished: filter.showsTimerFinishedHUD
        case .agentFinished: true
        case .fileArrived(let arrival):
            arrival.kind == .download ? filter.showsDownloadsHUD : filter.showsScreenshotsHUD
        }
    }
}
