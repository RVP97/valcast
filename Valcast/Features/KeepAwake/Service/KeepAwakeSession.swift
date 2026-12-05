import Foundation
import IOKit.pwr_mgt
import os

/// The one keep-awake power assertion, held until stopped, replaced, or its wall-clock end passes.
@MainActor
@Observable
final class KeepAwakeSession {
    private static let activityNudgeInterval: Duration = .seconds(45)

    private(set) var isActive = false
    /// Nil while active means no timed expiry (indefinite, app-bound, download-bound, or trigger).
    private(set) var end: Date?
    private(set) var mode: KeepAwakeMode = .display

    @ObservationIgnored private var assertions: [IOPMAssertionID] = []
    @ObservationIgnored private var activityAssertion: IOPMAssertionID = IOPMAssertionID(
        kIOPMNullAssertionID)
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored private var warningTask: Task<Void, Never>?
    @ObservationIgnored private var activityTask: Task<Void, Never>?
    @ObservationIgnored private var nudgesActivity = false
    @ObservationIgnored private var warningMinutes = 0
    @ObservationIgnored private var sessionToken: UInt64 = 0
    @ObservationIgnored var onExpire: (() -> Void)?
    @ObservationIgnored var onEndingSoon: ((Int) -> Void)?
    @ObservationIgnored private let log = Logger(subsystem: "com.rovapin.valcast", category: "KeepAwake")

    isolated deinit {
        releaseAll()
    }

    /// False when IOKit refused the assertion, which leaves the session off.
    @discardableResult
    func start(
        mode: KeepAwakeMode,
        until end: Date?,
        nudgeActivity: Bool = false,
        warningMinutes: Int = 0
    ) -> Bool {
        releaseAll()
        var created: [IOPMAssertionID] = []
        for assertionType in mode.assertionTypes {
            var id = IOPMAssertionID(kIOPMNullAssertionID)
            let result = IOPMAssertionCreateWithName(
                assertionType as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
                "Valcast Keep Awake" as CFString, &id)
            guard result == kIOReturnSuccess else {
                log.error("IOPMAssertionCreateWithName(\(assertionType)) failed: \(result)")
                for held in created { IOPMAssertionRelease(held) }
                stop()
                return false
            }
            created.append(id)
        }
        sessionToken &+= 1
        assertions = created
        isActive = true
        self.mode = mode
        self.end = end
        self.nudgesActivity = nudgeActivity
        self.warningMinutes = warningMinutes
        scheduleExpiry()
        scheduleWarning()
        syncActivityNudge()
        return true
    }

    /// Swaps the assertion's type in place, keeping the same end and options.
    @discardableResult
    func change(mode: KeepAwakeMode) -> Bool {
        guard isActive else { return false }
        return start(
            mode: mode, until: end, nudgeActivity: nudgesActivity, warningMinutes: warningMinutes)
    }

    /// Extends a timed session by `seconds`, or starts a timed end from now if untimed.
    func extend(by seconds: Int) {
        guard isActive, seconds > 0 else { return }
        let base = max(end ?? .now, .now)
        end = base.addingTimeInterval(TimeInterval(seconds))
        sessionToken &+= 1
        expiry?.cancel()
        expiry = nil
        warningTask?.cancel()
        warningTask = nil
        scheduleExpiry()
        scheduleWarning()
    }

    func updateNudgeActivity(_ enabled: Bool) {
        nudgesActivity = enabled
        guard isActive else { return }
        syncActivityNudge()
    }

    func updateWarningMinutes(_ minutes: Int) {
        warningMinutes = minutes
        guard isActive else { return }
        warningTask?.cancel()
        warningTask = nil
        scheduleWarning()
    }

    func stop() {
        releaseAll()
        isActive = false
        end = nil
    }

    private func releaseAll() {
        expiry?.cancel()
        expiry = nil
        warningTask?.cancel()
        warningTask = nil
        stopActivityNudge()
        guard !assertions.isEmpty else { return }
        for id in assertions {
            IOPMAssertionRelease(id)
        }
        assertions.removeAll()
    }

    private func scheduleExpiry() {
        guard let end else { return }
        let token = sessionToken
        expiry = Task { [weak self] in
            // A wall-clock end: a sleep that slept through it wakes and releases at once.
            while !Task.isCancelled, Date.now < end {
                let wait = min(end.timeIntervalSinceNow, 30)
                try? await Task.sleep(for: .seconds(max(wait, 0.05)))
            }
            guard !Task.isCancelled, let self, self.sessionToken == token, self.end == end else {
                return
            }
            self.stop()
            self.onExpire?()
        }
    }

    private func scheduleWarning() {
        guard let end, warningMinutes > 0 else { return }
        let leadSeconds = TimeInterval(warningMinutes * 60)
        let fireAt = end.addingTimeInterval(-leadSeconds)
        // Skip warning if the session already started inside the lead window.
        guard fireAt > .now else { return }
        let token = sessionToken
        let minutes = warningMinutes
        warningTask = Task { [weak self] in
            while !Task.isCancelled, Date.now < fireAt {
                let wait = min(fireAt.timeIntervalSinceNow, 30)
                try? await Task.sleep(for: .seconds(max(wait, 0.05)))
            }
            guard !Task.isCancelled, let self, self.sessionToken == token, self.isActive else {
                return
            }
            self.onEndingSoon?(minutes)
        }
    }

    private func syncActivityNudge() {
        guard nudgesActivity else {
            stopActivityNudge()
            return
        }
        guard activityTask == nil else { return }
        declareUserActivity()
        activityTask = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: Self.activityNudgeInterval)
                guard !Task.isCancelled, let self, self.isActive, self.nudgesActivity else { return }
                self.declareUserActivity()
            }
        }
    }

    private func stopActivityNudge() {
        activityTask?.cancel()
        activityTask = nil
        guard activityAssertion != IOPMAssertionID(kIOPMNullAssertionID) else { return }
        IOPMAssertionRelease(activityAssertion)
        activityAssertion = IOPMAssertionID(kIOPMNullAssertionID)
    }

    private func declareUserActivity() {
        var id = activityAssertion
        let result = IOPMAssertionDeclareUserActivity(
            "Valcast Keep Awake Activity" as CFString, kIOPMUserActiveLocal, &id)
        if result == kIOReturnSuccess {
            activityAssertion = id
        }
    }
}
