import Foundation

enum KeyboardCleanPhase: Equatable, Sendable {
    case idle
    case locked
}

enum KeyboardCleanUnlockReason: Equatable, Sendable {
    case button
    case shortcut
    case timeout
    case disabled
    case terminated
}

enum KeyboardCleanEventCategory: Equatable, Sendable {
    case keyboard
    case mediaKey
    case pointer
}

struct KeyboardCleanUnlockSummary: Equatable, Sendable {
    let reason: KeyboardCleanUnlockReason
    let blockedTotal: Int
    let elapsed: TimeInterval
}

struct KeyboardCleanSessionSnapshot: Equatable, Sendable {
    var phase: KeyboardCleanPhase = .idle
    var lockPointer = false
    var unlockShortcut: KeyboardCleanUnlockShortcut = .commandOptionControlEscape
    var startedAt: Date?
    var deadline: Date?
    var totalDuration: TimeInterval?
    var blockedKeyCount = 0
    var blockedMediaCount = 0
    var blockedPointerCount = 0
    var rapidEscapeProgress = 0

    var isLocked: Bool { phase == .locked }
    var totalBlockedCount: Int { blockedKeyCount + blockedMediaCount + blockedPointerCount }

    func remainingSeconds(at now: Date) -> TimeInterval? {
        guard isLocked, let deadline else { return nil }
        return max(0, deadline.timeIntervalSince(now))
    }

    func progressFraction(at now: Date) -> Double? {
        guard let remaining = remainingSeconds(at: now),
            let totalDuration, totalDuration > 0
        else { return nil }
        return min(1, max(0, remaining / totalDuration))
    }
}

/// Pure state machine for a cleaning lock session, driving countdowns, extensions and counters.
struct KeyboardCleanStateMachine: Equatable, Sendable {
    private(set) var snapshot = KeyboardCleanSessionSnapshot()

    mutating func engage(
        lockPointer: Bool,
        configuredDuration: Int,
        shortcut: KeyboardCleanUnlockShortcut,
        now: Date
    ) {
        let duration = KeyboardCleanSafetyPolicy.effectiveDuration(
            configuredSeconds: configuredDuration, lockPointer: lockPointer)
        snapshot = KeyboardCleanSessionSnapshot(
            phase: .locked,
            lockPointer: lockPointer,
            unlockShortcut: shortcut,
            startedAt: now,
            deadline: duration.map { now.addingTimeInterval(TimeInterval($0)) },
            totalDuration: duration.map(TimeInterval.init),
            blockedKeyCount: 0,
            blockedMediaCount: 0,
            blockedPointerCount: 0,
            rapidEscapeProgress: 0
        )
    }

    mutating func recordBlocked(keys: Int = 0, media: Int = 0, pointer: Int = 0) {
        guard snapshot.isLocked else { return }
        snapshot.blockedKeyCount += max(0, keys)
        snapshot.blockedMediaCount += max(0, media)
        snapshot.blockedPointerCount += max(0, pointer)
    }

    mutating func setRapidEscapeProgress(_ count: Int) {
        guard snapshot.isLocked else { return }
        snapshot.rapidEscapeProgress = min(
            max(0, count), KeyboardCleanUnlockDetector.rapidEscapeRequiredCount)
    }

    @discardableResult
    mutating func extend(
        by stepSeconds: Int = KeyboardCleanSafetyPolicy.extendStepSeconds,
        now: Date
    ) -> Bool {
        guard snapshot.isLocked, let currentDeadline = snapshot.deadline else { return false }
        let nextDeadline = KeyboardCleanSafetyPolicy.extendedDeadline(
            current: currentDeadline, now: now, stepSeconds: stepSeconds)
        guard nextDeadline > currentDeadline else { return false }
        snapshot.deadline = nextDeadline
        let remaining = max(0, nextDeadline.timeIntervalSince(now))
        snapshot.totalDuration = max(snapshot.totalDuration ?? remaining, remaining)
        return true
    }

    mutating func isExpired(at now: Date) -> Bool {
        guard snapshot.isLocked, let deadline = snapshot.deadline else { return false }
        return now >= deadline
    }

    @discardableResult
    mutating func unlock(reason: KeyboardCleanUnlockReason, now: Date) -> KeyboardCleanUnlockSummary?
    {
        guard snapshot.isLocked else { return nil }
        let elapsed = snapshot.startedAt.map { max(0, now.timeIntervalSince($0)) } ?? 0
        let summary = KeyboardCleanUnlockSummary(
            reason: reason,
            blockedTotal: snapshot.totalBlockedCount,
            elapsed: elapsed
        )
        snapshot = KeyboardCleanSessionSnapshot()
        return summary
    }
}
