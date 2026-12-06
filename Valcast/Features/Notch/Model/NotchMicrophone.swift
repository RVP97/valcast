import Foundation

/// One Core Audio client process as the HAL reports it.
struct NotchAudioInputProcess: Equatable, Sendable {
    let pid: Int32
    let bundleID: String?
    let isRunningInput: Bool
}

/// Who is recording: other apps' bundle IDs, never Valcast's own dictation.
enum NotchMicrophonePolicy {
    /// The key for input the HAL could not attribute to any process.
    static let unattributed = ""
    /// "Hey Siri" listens around the clock, and macOS shows no recording dot for it either.
    static let systemListeners: Set<String> = ["com.apple.CoreSpeech", "com.apple.corespeechd"]

    static func users(
        processes: [NotchAudioInputProcess],
        deviceRunningSomewhere: Bool,
        ownPID: Int32,
        ownBundleID: String?
    ) -> [String] {
        let recording = processes.filter(\.isRunningInput)
        guard !recording.isEmpty else {
            return deviceRunningSomewhere ? [unattributed] : []
        }
        var seen = Set<String>()
        return recording.compactMap { process in
            guard process.pid != ownPID, !isOwn(process.bundleID, ownBundleID: ownBundleID),
                !systemListeners.contains(process.bundleID ?? "")
            else { return nil }
            let key = process.bundleID ?? unattributed
            return seen.insert(key).inserted ? key : nil
        }
    }

    /// `com.google.Chrome.helper.renderer` belongs to `com.google.Chrome`: most specific first.
    static func appCandidates(for bundleID: String) -> [String] {
        var parts = bundleID.split(separator: ".").map(String.init)
        var candidates: [String] = []
        while parts.count >= 2 {
            candidates.append(parts.joined(separator: "."))
            parts.removeLast()
        }
        return candidates
    }

    private static func isOwn(_ bundleID: String?, ownBundleID: String?) -> Bool {
        guard let bundleID, let ownBundleID else { return false }
        return bundleID == ownBundleID || bundleID.hasPrefix(ownBundleID + ".")
    }
}

/// The app recording longest, and since when; a brief gap keeps the original start.
struct NotchCallTracker: Equatable, Sendable {
    let gracePeriod: TimeInterval
    private var startedAt: [String: Date] = [:]
    private var endedAt: [String: Date] = [:]

    init(gracePeriod: TimeInterval = 3) {
        self.gracePeriod = gracePeriod
    }

    mutating func update(users: [String], now: Date) {
        let active = Set(users)
        for key in active {
            if startedAt[key] == nil { startedAt[key] = now }
            endedAt[key] = nil
        }
        for key in startedAt.keys where !active.contains(key) && endedAt[key] == nil {
            endedAt[key] = now
        }
        prune(now: now)
    }

    mutating func prune(now: Date) {
        for (key, end) in endedAt where now.timeIntervalSince(end) >= gracePeriod {
            startedAt[key] = nil
            endedAt[key] = nil
        }
    }

    func current(now: Date) -> NotchCallSession? {
        let live = startedAt.filter { endedAt[$0.key] == nil }
        if let earliest = live.min(by: { $0.value < $1.value }) {
            return NotchCallSession(appKey: earliest.key, startedAt: earliest.value)
        }
        let lingering = startedAt.filter {
            guard let end = endedAt[$0.key] else { return false }
            return now.timeIntervalSince(end) < gracePeriod
        }
        return lingering.min(by: { $0.value < $1.value }).map {
            NotchCallSession(appKey: $0.key, startedAt: $0.value)
        }
    }

    func nextExpiry() -> Date? {
        endedAt.values.map { $0.addingTimeInterval(gracePeriod) }.min()
    }

    var isEmpty: Bool { startedAt.isEmpty }
}

struct NotchCallSession: Equatable, Sendable {
    /// A bundle ID, or `NotchMicrophonePolicy.unattributed`.
    let appKey: String
    let startedAt: Date

    func elapsed(at now: Date) -> TimeInterval {
        max(0, now.timeIntervalSince(startedAt))
    }

    /// `m:ss`, or `h:mm:ss` from the first hour.
    static func clock(_ seconds: TimeInterval) -> String {
        let total = Int(max(0, seconds))
        let hours = total / 3600
        let minutes = total / 60 % 60
        let secs = total % 60
        let padded = { (value: Int) in value < 10 ? "0\(value)" : "\(value)" }
        return hours > 0 ? "\(hours):\(padded(minutes)):\(padded(secs))" : "\(minutes):\(padded(secs))"
    }
}
