import Foundation
import IOKit.pwr_mgt
import os

/// The one keep-awake power assertion, held until it is stopped, replaced, or its end passes.
@MainActor
@Observable
final class KeepAwakeSession {
    private(set) var isActive = false
    /// Nil while active means indefinitely.
    private(set) var end: Date?
    @ObservationIgnored private var assertion: IOPMAssertionID = IOPMAssertionID(kIOPMNullAssertionID)
    @ObservationIgnored private var expiry: Task<Void, Never>?
    @ObservationIgnored var onExpire: (() -> Void)?
    @ObservationIgnored private let log = Logger(subsystem: "com.tinycast", category: "KeepAwake")

    isolated deinit {
        releaseAssertion()
    }

    /// False when IOKit refused the assertion, which leaves the session off.
    @discardableResult
    func start(mode: KeepAwakeMode, until end: Date?) -> Bool {
        releaseAssertion()
        var id = IOPMAssertionID(kIOPMNullAssertionID)
        let result = IOPMAssertionCreateWithName(
            mode.assertionType as CFString, IOPMAssertionLevel(kIOPMAssertionLevelOn),
            "Valcast Keep Awake" as CFString, &id)
        guard result == kIOReturnSuccess else {
            log.error("IOPMAssertionCreateWithName failed: \(result)")
            stop()
            return false
        }
        assertion = id
        isActive = true
        self.end = end
        scheduleExpiry()
        return true
    }

    /// Swaps the assertion's type in place, keeping the same end.
    func change(mode: KeepAwakeMode) {
        guard isActive else { return }
        start(mode: mode, until: end)
    }

    func stop() {
        releaseAssertion()
        isActive = false
        end = nil
    }

    private func releaseAssertion() {
        expiry?.cancel()
        expiry = nil
        guard assertion != IOPMAssertionID(kIOPMNullAssertionID) else { return }
        IOPMAssertionRelease(assertion)
        assertion = IOPMAssertionID(kIOPMNullAssertionID)
    }

    private func scheduleExpiry() {
        guard let end else { return }
        expiry = Task { [weak self] in
            // A wall-clock end: a sleep that slept through it wakes and releases at once.
            while !Task.isCancelled, Date.now < end {
                let wait = min(end.timeIntervalSinceNow, 30)
                try? await Task.sleep(for: .seconds(max(wait, 0.05)))
            }
            guard !Task.isCancelled, let self, self.end == end else { return }
            self.stop()
            self.onExpire?()
        }
    }
}
