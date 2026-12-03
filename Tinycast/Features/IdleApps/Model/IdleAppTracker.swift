import Foundation

/// Reason an otherwise-due idle action was deferred by a safety guard.
enum IdleAppProtectionReason: String, Codable, Equatable, Sendable {
    case playingAudio
    case fullscreenWindow
    case terminationRefused
}

/// Snapshot of a tracked application's runtime idle state, mirrored to Settings.
struct IdleAppRuntimeSnapshot: Codable, Equatable, Sendable {
    var bundleID: String
    var isRunning: Bool
    var isFrontmost: Bool
    var isHidden: Bool
    var idleSince: Date?
    var deferredUntil: Date?
    var protectionReason: IdleAppProtectionReason?
}

/// Details of the most recently auto-quit app so the user can reopen it with one click.
struct IdleAppReopenRecord: Codable, Equatable, Sendable {
    let bundleID: String
    let appName: String
    let bundlePath: String?
    let quitAt: Date
}

/// Pure per-app idle clock with sleep-gap and pause-gap exclusion.
struct IdleAppTracker: Equatable, Sendable {
    struct RunningAppDescriptor: Equatable, Sendable {
        let bundleID: String
        let isHidden: Bool
        let isFrontmost: Bool
    }

    struct AppState: Equatable, Sendable {
        var bundleID: String
        var isHidden: Bool
        var idleSince: Date?
        var deferredUntil: Date?
        var protectionReason: IdleAppProtectionReason?
    }

    private(set) var apps: [String: AppState] = [:]
    private(set) var frontmostBundleID: String?
    private(set) var sleepStartedAt: Date?
    private(set) var pausedAt: Date?

    var isAsleep: Bool { sleepStartedAt != nil }
    var isPaused: Bool { pausedAt != nil }

    mutating func reset() {
        apps = [:]
        frontmostBundleID = nil
        sleepStartedAt = nil
        pausedAt = nil
    }

    /// Seeds currently running apps without treating prior uptime as already idle.
    mutating func seed(runningApps: [RunningAppDescriptor], at now: Date) {
        var nextApps: [String: AppState] = [:]
        var nextFrontmost: String?

        for descriptor in runningApps {
            let key = IdleAppRule.normalizeBundleID(descriptor.bundleID)
            guard !key.isEmpty else { continue }
            if descriptor.isFrontmost {
                nextFrontmost = key
                nextApps[key] = AppState(
                    bundleID: descriptor.bundleID,
                    isHidden: false,
                    idleSince: nil,
                    deferredUntil: nil,
                    protectionReason: nil)
            } else {
                let existing = apps[key]
                nextApps[key] = AppState(
                    bundleID: descriptor.bundleID,
                    isHidden: descriptor.isHidden,
                    idleSince: existing?.idleSince ?? now,
                    deferredUntil: existing?.deferredUntil,
                    protectionReason: existing?.protectionReason)
            }
        }

        apps = nextApps
        frontmostBundleID = nextFrontmost
    }

    mutating func handleActivate(bundleID: String, at now: Date) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard !key.isEmpty else { return }

        if let previous = frontmostBundleID, previous != key, var priorState = apps[previous] {
            if priorState.idleSince == nil {
                priorState.idleSince = now
            }
            apps[previous] = priorState
        }

        frontmostBundleID = key
        apps[key] = AppState(
            bundleID: bundleID,
            isHidden: false,
            idleSince: nil,
            deferredUntil: nil,
            protectionReason: nil)
    }

    mutating func handleDeactivate(bundleID: String, at now: Date) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard !key.isEmpty else { return }

        if frontmostBundleID == key {
            frontmostBundleID = nil
        }

        if var state = apps[key] {
            state.idleSince = now
            apps[key] = state
        } else {
            apps[key] = AppState(
                bundleID: bundleID,
                isHidden: false,
                idleSince: now,
                deferredUntil: nil,
                protectionReason: nil)
        }
    }

    mutating func handleLaunch(
        bundleID: String,
        isHidden: Bool = false,
        isFrontmost: Bool = false,
        at now: Date
    ) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard !key.isEmpty else { return }
        if isFrontmost {
            handleActivate(bundleID: bundleID, at: now)
            return
        }
        if apps[key] == nil {
            apps[key] = AppState(
                bundleID: bundleID,
                isHidden: isHidden,
                idleSince: now,
                deferredUntil: nil,
                protectionReason: nil)
        }
    }

    mutating func handleTerminate(bundleID: String) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        apps.removeValue(forKey: key)
        if frontmostBundleID == key {
            frontmostBundleID = nil
        }
    }

    mutating func handleHide(bundleID: String) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard var state = apps[key] else { return }
        state.isHidden = true
        state.deferredUntil = nil
        state.protectionReason = nil
        apps[key] = state
    }

    /// Unhiding gives the app a fresh idle window so it does not immediately vanish again.
    mutating func handleUnhide(bundleID: String, at now: Date) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard var state = apps[key] else { return }
        state.isHidden = false
        if frontmostBundleID != key {
            state.idleSince = now
        }
        state.deferredUntil = nil
        state.protectionReason = nil
        apps[key] = state
    }

    mutating func handleWillSleep(at now: Date) {
        if sleepStartedAt == nil {
            sleepStartedAt = now
        }
    }

    mutating func handleDidWake(at now: Date) {
        guard let started = sleepStartedAt else { return }
        sleepStartedAt = nil
        let gap = max(0, now.timeIntervalSince(started))
        shiftTimestamps(by: gap)
    }

    mutating func handlePause(at now: Date) {
        if pausedAt == nil {
            pausedAt = now
        }
    }

    mutating func handleResume(at now: Date) {
        guard let started = pausedAt else { return }
        pausedAt = nil
        let gap = max(0, now.timeIntervalSince(started))
        shiftTimestamps(by: gap)
    }

    mutating func markProtected(
        bundleID: String,
        reason: IdleAppProtectionReason,
        until deadline: Date
    ) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard var state = apps[key] else { return }
        state.deferredUntil = deadline
        state.protectionReason = reason
        apps[key] = state
    }

    mutating func markActedHide(bundleID: String) {
        handleHide(bundleID: bundleID)
    }

    /// Resets the idle window when an app declines graceful termination to avoid save-prompt loops.
    mutating func markTerminationRefused(bundleID: String, at now: Date) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard var state = apps[key] else { return }
        state.idleSince = now
        state.deferredUntil = nil
        state.protectionReason = .terminationRefused
        apps[key] = state
    }

    mutating func clearProtection(bundleID: String) {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard var state = apps[key] else { return }
        state.deferredUntil = nil
        state.protectionReason = nil
        apps[key] = state
    }

    func snapshot(for bundleID: String) -> IdleAppRuntimeSnapshot {
        let key = IdleAppRule.normalizeBundleID(bundleID)
        guard let state = apps[key] else {
            return IdleAppRuntimeSnapshot(
                bundleID: bundleID,
                isRunning: false,
                isFrontmost: false,
                isHidden: false,
                idleSince: nil,
                deferredUntil: nil,
                protectionReason: nil)
        }
        return IdleAppRuntimeSnapshot(
            bundleID: state.bundleID,
            isRunning: true,
            isFrontmost: frontmostBundleID == key,
            isHidden: state.isHidden,
            idleSince: state.idleSince,
            deferredUntil: state.deferredUntil,
            protectionReason: state.protectionReason)
    }

    func snapshots(for rules: [IdleAppRule]) -> [String: IdleAppRuntimeSnapshot] {
        var result: [String: IdleAppRuntimeSnapshot] = [:]
        for rule in rules {
            result[rule.id] = snapshot(for: rule.bundleID)
        }
        return result
    }

    private mutating func shiftTimestamps(by interval: TimeInterval) {
        guard interval > 0 else { return }
        for (key, var state) in apps {
            if let idleSince = state.idleSince {
                state.idleSince = idleSince.addingTimeInterval(interval)
            }
            if let deferredUntil = state.deferredUntil {
                state.deferredUntil = deferredUntil.addingTimeInterval(interval)
            }
            apps[key] = state
        }
    }
}
