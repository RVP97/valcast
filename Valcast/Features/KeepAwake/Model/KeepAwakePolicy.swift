import Foundation

enum KeepAwakePowerSource: Equatable, Hashable, Sendable {
    case ac
    case battery(percent: Int)
    case unknown

    var isBattery: Bool {
        if case .battery = self { return true }
        return false
    }

    var batteryPercent: Int? {
        if case .battery(let percent) = self { return percent }
        return nil
    }
}

struct KeepAwakeSystemSnapshot: Equatable, Sendable {
    var now: Date
    var runningBundleIDs: Set<String>
    var frontmostBundleID: String?
    var powerSource: KeepAwakePowerSource
    var hasExternalDisplay: Bool

    init(
        now: Date = .now,
        runningBundleIDs: Set<String> = [],
        frontmostBundleID: String? = nil,
        powerSource: KeepAwakePowerSource = .unknown,
        hasExternalDisplay: Bool = false
    ) {
        self.now = now
        self.runningBundleIDs = runningBundleIDs
        self.frontmostBundleID = frontmostBundleID
        self.powerSource = powerSource
        self.hasExternalDisplay = hasExternalDisplay
    }
}

enum KeepAwakeManualReason: Codable, Equatable, Hashable, Sendable {
    case indefinite
    case until(Date)
    case whileAppRunning(bundleID: String, name: String)
    case whileDownloading
}

/// Snapshot persisted across relaunches and updates so an active manual session resumes automatically.
struct KeepAwakePersistedSession: Codable, Equatable, Sendable {
    var reason: KeepAwakeManualReason

    /// Returns the reason and optional end date if still valid at relaunch, or nil when expired.
    func restorable(
        now: Date, runningBundleIDs: Set<String>
    ) -> (reason: KeepAwakeManualReason, end: Date?)? {
        switch reason {
        case .indefinite:
            (.indefinite, nil)
        case .until(let end):
            end > now ? (.until(end), end) : nil
        case .whileAppRunning(let bundleID, let name):
            runningBundleIDs.contains(bundleID) ? (.whileAppRunning(bundleID: bundleID, name: name), nil) : nil
        case .whileDownloading:
            (.whileDownloading, nil)
        }
    }
}

enum KeepAwakeSessionSource: Equatable, Hashable, Sendable {
    case manual(KeepAwakeManualReason)
    case trigger(UUID)

    var isManual: Bool {
        if case .manual = self { return true }
        return false
    }
}

struct KeepAwakeBatteryPolicy: Equatable, Sendable {
    var endOnLowBattery: Bool
    var lowBatteryThreshold: Int
    var endOnPowerDisconnect: Bool
    var endClosedLidOnLowBattery: Bool
    var closedLidBatteryThreshold: Int

    init(
        endOnLowBattery: Bool = false,
        lowBatteryThreshold: Int = 20,
        endOnPowerDisconnect: Bool = false,
        endClosedLidOnLowBattery: Bool = true,
        closedLidBatteryThreshold: Int = 25
    ) {
        self.endOnLowBattery = endOnLowBattery
        self.lowBatteryThreshold = lowBatteryThreshold
        self.endOnPowerDisconnect = endOnPowerDisconnect
        self.endClosedLidOnLowBattery = endClosedLidOnLowBattery
        self.closedLidBatteryThreshold = closedLidBatteryThreshold
    }
}

enum KeepAwakeEndReason: Equatable, Sendable {
    case lowBattery(percent: Int)
    case powerDisconnected
    case appQuit(name: String)
    case downloadsFinished
}

/// Pure policy engine: session precedence, trigger matching, and battery/power cutoffs.
enum KeepAwakePolicy {
    enum Action: Equatable, Sendable {
        case keepCurrent
        case startTrigger(KeepAwakeTrigger)
        case stop(KeepAwakeEndReason?)
    }

    static func matchingTrigger(
        from triggers: [KeepAwakeTrigger],
        suppressed: Set<UUID>,
        snapshot: KeepAwakeSystemSnapshot,
        calendar: Calendar
    ) -> KeepAwakeTrigger? {
        triggers.first { trigger in
            !suppressed.contains(trigger.id) && trigger.matches(snapshot: snapshot, calendar: calendar)
        }
    }

    /// Drops suppression once a trigger stops matching so it fires again on its next activation.
    static func prunedSuppressed(
        _ suppressed: Set<UUID>,
        triggers: [KeepAwakeTrigger],
        snapshot: KeepAwakeSystemSnapshot,
        calendar: Calendar
    ) -> Set<UUID> {
        let stillMatching = Set(
            triggers.filter { $0.matches(snapshot: snapshot, calendar: calendar) }.map(\.id))
        return suppressed.intersection(stillMatching)
    }

    static func powerEndReason(
        previousPower: KeepAwakePowerSource?,
        currentPower: KeepAwakePowerSource,
        policy: KeepAwakeBatteryPolicy
    ) -> KeepAwakeEndReason? {
        if policy.endOnPowerDisconnect, previousPower == .ac, currentPower.isBattery {
            return .powerDisconnected
        }
        if policy.endOnLowBattery, case .battery(let percent) = currentPower,
            percent < policy.lowBatteryThreshold
        {
            return .lowBattery(percent: percent)
        }
        return nil
    }

    static func shouldEndClosedLid(
        powerSource: KeepAwakePowerSource,
        policy: KeepAwakeBatteryPolicy
    ) -> Bool {
        guard policy.endClosedLidOnLowBattery, case .battery(let percent) = powerSource else {
            return false
        }
        return percent < policy.closedLidBatteryThreshold
    }

    /// Evaluates what the session should do; manual sessions always take precedence over triggers.
    static func evaluate(
        currentSource: KeepAwakeSessionSource?,
        triggers: [KeepAwakeTrigger],
        suppressed: Set<UUID>,
        previousPower: KeepAwakePowerSource?,
        snapshot: KeepAwakeSystemSnapshot,
        policy: KeepAwakeBatteryPolicy,
        calendar: Calendar
    ) -> Action {
        if let currentSource {
            if let reason = powerEndReason(
                previousPower: previousPower, currentPower: snapshot.powerSource, policy: policy)
            {
                return .stop(reason)
            }
            switch currentSource {
            case .manual(let reason):
                if case .whileAppRunning(let bundleID, let name) = reason,
                    !snapshot.runningBundleIDs.contains(bundleID)
                {
                    return .stop(.appQuit(name: name))
                }
                return .keepCurrent
            case .trigger(let activeID):
                if let active = triggers.first(where: { $0.id == activeID }),
                    !suppressed.contains(activeID),
                    active.matches(snapshot: snapshot, calendar: calendar)
                {
                    return .keepCurrent
                }
                if let replacement = matchingTrigger(
                    from: triggers, suppressed: suppressed, snapshot: snapshot, calendar: calendar)
                {
                    return .startTrigger(replacement)
                }
                return .stop(nil)
            }
        }

        // Don't auto-start a trigger if the battery cutoff would immediately kill it.
        if powerEndReason(previousPower: nil, currentPower: snapshot.powerSource, policy: policy)
            != nil
        {
            return .keepCurrent
        }
        if let trigger = matchingTrigger(
            from: triggers, suppressed: suppressed, snapshot: snapshot, calendar: calendar)
        {
            return .startTrigger(trigger)
        }
        return .keepCurrent
    }

    /// Earliest schedule transition across enabled schedule triggers, or nil when none are enabled.
    static func nextScheduleTransition(
        for triggers: [KeepAwakeTrigger],
        after date: Date,
        calendar: Calendar
    ) -> TimeInterval? {
        var earliest: TimeInterval?
        for trigger in triggers where trigger.isEnabled {
            guard case .schedule(let schedule) = trigger.kind,
                let delta = schedule.secondsUntilNextTransition(after: date, calendar: calendar)
            else { continue }
            if earliest == nil || delta < earliest! {
                earliest = delta
            }
        }
        return earliest
    }
}

/// Detects active browser/system downloads and applies a grace period before ending a session.
struct KeepAwakeDownloadTracker: Equatable, Sendable {
    static let inProgressExtensions: Set<String> = [
        "download", "crdownload", "part", "opdownload", "filepart"
    ]

    let gracePeriod: TimeInterval
    private(set) var lastIdleSince: Date?
    private(set) var sawActiveDownload = false

    init(gracePeriod: TimeInterval = 10) {
        self.gracePeriod = gracePeriod
    }

    static func isInProgressDownload(fileName: String) -> Bool {
        guard !fileName.hasPrefix(".") else { return false }
        let ext = (fileName as NSString).pathExtension.lowercased()
        return inProgressExtensions.contains(ext)
    }

    static func hasInProgressDownloads(in fileNames: [String]) -> Bool {
        fileNames.contains(where: isInProgressDownload(fileName:))
    }

    /// Returns true once no active downloads remain for at least `gracePeriod` seconds.
    mutating func update(hasActiveDownloads: Bool, now: Date) -> Bool {
        if hasActiveDownloads {
            sawActiveDownload = true
            lastIdleSince = nil
            return false
        }
        guard let idleSince = lastIdleSince else {
            lastIdleSince = now
            return false
        }
        return now.timeIntervalSince(idleSince) >= gracePeriod
    }
}
