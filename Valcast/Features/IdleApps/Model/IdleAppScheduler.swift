import Foundation

/// A rule whose idle threshold has elapsed and is ready for execution.
struct DueIdleAction: Equatable, Sendable {
    let rule: IdleAppRule
    let normalizedBundleID: String
    let idleDuration: TimeInterval
}

/// User-facing live status computed from a rule and its runtime snapshot.
enum IdleAppLiveState: Equatable, Sendable {
    case disabled
    case notRunning
    case activeNow
    case paused(idleElapsed: TimeInterval?)
    case hidden
    case protected(IdleAppProtectionReason, idleElapsed: TimeInterval)
    case countingDown(idleElapsed: TimeInterval, remaining: TimeInterval, action: IdleAppAction)
    case due(idleElapsed: TimeInterval, action: IdleAppAction)
}

/// Pure deadline computation and due-action evaluation for Idle Apps.
enum IdleAppScheduler {
    static func dueActions(
        rules: [IdleAppRule],
        tracker: IdleAppTracker,
        now: Date,
        isPaused: Bool,
        selfBundleID: String?
    ) -> [DueIdleAction] {
        guard !isPaused, !tracker.isPaused, !tracker.isAsleep else { return [] }
        let excludedSelf = selfBundleID.map(IdleAppRule.normalizeBundleID)
        var due: [(deadline: Date, action: DueIdleAction)] = []

        for rule in rules {
            guard rule.isEnabled else { continue }
            let key = rule.id
            guard key != excludedSelf else { continue }
            guard tracker.frontmostBundleID != key else { continue }
            guard let app = tracker.apps[key] else { continue }
            if rule.action == .hide, app.isHidden { continue }
            guard let idleSince = app.idleSince else { continue }

            let baseDeadline = idleSince.addingTimeInterval(rule.timeoutInterval)
            let effectiveDeadline = max(baseDeadline, app.deferredUntil ?? .distantPast)
            guard effectiveDeadline <= now else { continue }

            let elapsed = max(0, now.timeIntervalSince(idleSince))
            due.append(
                (
                    effectiveDeadline,
                    DueIdleAction(rule: rule, normalizedBundleID: key, idleDuration: elapsed)
                ))
        }

        return due
            .sorted { lhs, rhs in
                if lhs.deadline != rhs.deadline { return lhs.deadline < rhs.deadline }
                return lhs.action.normalizedBundleID < rhs.action.normalizedBundleID
            }
            .map(\.action)
    }

    /// Earliest date any enabled rule could fire, or nil when no timer should run.
    static func nextDeadline(
        rules: [IdleAppRule],
        tracker: IdleAppTracker,
        now: Date,
        isPaused: Bool,
        selfBundleID: String?
    ) -> Date? {
        guard !isPaused, !tracker.isPaused, !tracker.isAsleep else { return nil }
        let excludedSelf = selfBundleID.map(IdleAppRule.normalizeBundleID)
        var earliest: Date?

        for rule in rules {
            guard rule.isEnabled else { continue }
            let key = rule.id
            guard key != excludedSelf else { continue }
            guard tracker.frontmostBundleID != key else { continue }
            guard let app = tracker.apps[key] else { continue }
            if rule.action == .hide, app.isHidden { continue }
            guard let idleSince = app.idleSince else { continue }

            let baseDeadline = idleSince.addingTimeInterval(rule.timeoutInterval)
            let candidate = max(baseDeadline, app.deferredUntil ?? .distantPast)
            if let current = earliest {
                if candidate < current { earliest = candidate }
            } else {
                earliest = candidate
            }
        }

        if let earliest, earliest < now {
            return now
        }
        return earliest
    }

    /// Running, visible, non-frontmost ruled apps for an explicit "Hide Idle Apps Now" invocation.
    static func immediateHideCandidates(
        rules: [IdleAppRule],
        tracker: IdleAppTracker,
        selfBundleID: String?
    ) -> [IdleAppRule] {
        let excludedSelf = selfBundleID.map(IdleAppRule.normalizeBundleID)
        return rules.filter { rule in
            guard rule.isEnabled else { return false }
            let key = rule.id
            guard key != excludedSelf, tracker.frontmostBundleID != key else { return false }
            guard let app = tracker.apps[key] else { return false }
            return !app.isHidden
        }
    }

    static func liveState(
        for rule: IdleAppRule,
        snapshot: IdleAppRuntimeSnapshot?,
        now: Date,
        isPaused: Bool,
        pausedAt: Date? = nil
    ) -> IdleAppLiveState {
        guard rule.isEnabled else { return .disabled }
        guard let snapshot, snapshot.isRunning else { return .notRunning }
        if snapshot.isFrontmost { return .activeNow }
        if rule.action == .hide, snapshot.isHidden { return .hidden }

        let referenceTime = (isPaused ? pausedAt : nil) ?? now
        let elapsed = snapshot.idleSince.map { max(0, referenceTime.timeIntervalSince($0)) }

        if isPaused {
            return .paused(idleElapsed: elapsed)
        }

        guard let idleSince = snapshot.idleSince else { return .activeNow }
        let idleElapsed = max(0, now.timeIntervalSince(idleSince))

        if let reason = snapshot.protectionReason,
            let deferredUntil = snapshot.deferredUntil,
            deferredUntil > now
        {
            return .protected(reason, idleElapsed: idleElapsed)
        }

        let remaining = rule.timeoutInterval - idleElapsed
        if remaining <= 0 {
            return .due(idleElapsed: idleElapsed, action: rule.action)
        }
        return .countingDown(idleElapsed: idleElapsed, remaining: remaining, action: rule.action)
    }

    static func statusLabel(for state: IdleAppLiveState, locale: Locale = .current) -> String {
        switch state {
        case .disabled:
            return String(localized: "Rule disabled")
        case .notRunning:
            return String(localized: "Not running")
        case .activeNow:
            return String(localized: "Active now")
        case .paused(let elapsed):
            if let elapsed, elapsed >= 60 {
                let elapsedText = IdleAppsBounds.formatElapsed(elapsed, locale: locale)
                return String(localized: "Paused (idle \(elapsedText))")
            }
            return String(localized: "Paused")
        case .hidden:
            return String(localized: "Hidden")
        case .protected(let reason, _):
            switch reason {
            case .playingAudio:
                return String(localized: "Skipped — playing audio")
            case .fullscreenWindow:
                return String(localized: "Skipped — fullscreen")
            case .terminationRefused:
                return String(localized: "Skipped — unsaved changes")
            }
        case .countingDown(let elapsed, let remaining, let action):
            let remainingText = IdleAppsBounds.formatRemaining(remaining, locale: locale)
            if elapsed >= 60 {
                let elapsedText = IdleAppsBounds.formatElapsed(elapsed, locale: locale)
                switch action {
                case .hide:
                    return String(localized: "Idle \(elapsedText) — hides in \(remainingText)")
                case .quit:
                    return String(localized: "Idle \(elapsedText) — quits in \(remainingText)")
                }
            }
            switch action {
            case .hide:
                return String(localized: "Hides in \(remainingText)")
            case .quit:
                return String(localized: "Quits in \(remainingText)")
            }
        case .due(_, let action):
            switch action {
            case .hide:
                return String(localized: "Hiding soon")
            case .quit:
                return String(localized: "Quitting soon")
            }
        }
    }
}
