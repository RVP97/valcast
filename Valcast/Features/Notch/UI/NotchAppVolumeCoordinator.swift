import AppKit

/// The Sound page's action surface: per-app levels, process discovery, and the taps behind them.
@MainActor
@Observable
final class NotchAppVolumeCoordinator {
    private(set) var apps: [NotchAudioApp] = []
    /// Set when a fresh tap stays silent, which is how a missing System Audio Recording grant shows.
    private(set) var needsCapturePermission = false
    let store: NotchAppVolumeStore

    @ObservationIgnored private let monitor = NotchAudioProcessMonitor()
    @ObservationIgnored private let ownBundleID = Bundle.main.bundleIdentifier ?? ""
    @ObservationIgnored private var isEnabled = false
    @ObservationIgnored private var isPageVisible = false
    @ObservationIgnored private var isMonitoring = false
    @ObservationIgnored private var taps: [String: NotchAudioProcessTap] = [:]
    @ObservationIgnored private var suspended: Set<String> = []
    @ObservationIgnored private var captureVerified = false
    @ObservationIgnored private var engineTask: Task<Void, Never>?
    @ObservationIgnored private var engineQueued = false
    @ObservationIgnored private var silenceChecks: [String: Task<Void, Never>] = [:]
    @ObservationIgnored private var iconCache: [String: NSImage] = [:]

    /// Long enough for a playing app's first buffers; a tap that hears nothing by then is denied.
    private static let silenceWindow: Duration = .seconds(3)

    init(store: NotchAppVolumeStore = NotchAppVolumeStore()) {
        self.store = store
        monitor.onChange = { [weak self] in self?.monitorDidChange() }
    }

    var hasOverrides: Bool { store.hasOverrides }

    func update(isEnabled: Bool, isPageVisible: Bool) {
        self.isEnabled = isEnabled
        self.isPageVisible = isPageVisible
        reconcileMonitoring()
    }

    func stop() {
        update(isEnabled: false, isPageVisible: false)
        store.flush()
        iconCache = [:]
    }

    func level(for bundleID: String) -> NotchAppVolumeLevel {
        store.level(for: bundleID)
    }

    func setGain(_ gain: Double, for bundleID: String) {
        store.set(store.level(for: bundleID).withGain(gain), for: bundleID)
        levelDidChange(bundleID)
    }

    func toggleMute(for bundleID: String) {
        store.set(store.level(for: bundleID).togglingMute(), for: bundleID)
        levelDidChange(bundleID)
    }

    func resetAll() {
        store.resetAll()
        suspended = []
        reconcileMonitoring()
        scheduleEngine()
    }

    func icon(for bundleID: String) -> NSImage? {
        if let cached = iconCache[bundleID] { return cached }
        let image =
            NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).first?.icon
            ?? NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            .map { NSWorkspace.shared.icon(forFile: $0.path) }
        iconCache[bundleID] = image
        return image
    }

    func openCapturePermissionSettings() {
        Permissions.openSystemAudioRecordingSettings()
    }

    // MARK: - Discovery

    private func reconcileMonitoring() {
        let needed = NotchAppVolumePolicy.needsMonitoring(
            isEnabled: isEnabled, isPageVisible: isPageVisible, hasOverrides: store.hasOverrides)
        guard needed != isMonitoring else { return }
        isMonitoring = needed
        if needed {
            monitor.start()
        } else {
            monitor.stop()
            apps = []
            suspended = []
            scheduleEngine()
        }
    }

    private func monitorDidChange() {
        guard isMonitoring else { return }
        var running: [String: String] = [:]
        for app in NSWorkspace.shared.runningApplications where app.activationPolicy != .prohibited {
            guard let bundleID = app.bundleIdentifier else { continue }
            running[bundleID] = app.localizedName ?? bundleID
        }
        let next = NotchAppVolumePolicy.apps(
            processes: monitor.processes, runningApps: running, ownBundleID: ownBundleID)
        // A suspended app gets another try the next time it starts playing.
        suspended.formIntersection(next.map(\.bundleID))
        if next != apps { apps = next }
        scheduleEngine()
    }

    private func levelDidChange(_ bundleID: String) {
        suspended.remove(bundleID)
        reconcileMonitoring()
        if let tap = taps[bundleID], case .gain(let gain) = store.level(for: bundleID).route {
            tap.setGain(gain)
        }
        scheduleEngine()
    }

    // MARK: - Taps

    private func currentPlans() -> [NotchAudioTapPlan] {
        guard isMonitoring else { return [] }
        return NotchAppVolumePolicy.plans(
            apps: apps, levels: store.levels, outputDeviceUID: monitor.outputDeviceUID,
            suspended: suspended)
    }

    /// One pass at a time, each reading the latest plans, so builds and teardowns never interleave.
    private func scheduleEngine() {
        guard !engineQueued else { return }
        engineQueued = true
        let previous = engineTask
        engineTask = Task { [weak self] in
            await previous?.value
            guard let self else { return }
            self.engineQueued = false
            await self.applyPlans()
        }
    }

    private func applyPlans() async {
        let plans = Dictionary(currentPlans().map { ($0.bundleID, $0) }, uniquingKeysWith: { $1 })
        for (bundleID, tap) in taps {
            if let plan = plans[bundleID], !plan.needsRebuild(from: tap.plan) {
                tap.setGain(plan.gain)
                continue
            }
            taps[bundleID] = nil
            silenceChecks.removeValue(forKey: bundleID)?.cancel()
            await tap.teardown()
        }
        for plan in plans.values where taps[plan.bundleID] == nil {
            guard let tap = await NotchAudioProcessTap.make(plan: plan) else { continue }
            let latest = currentPlans().first { $0.bundleID == plan.bundleID }
            guard let latest, !latest.needsRebuild(from: plan), taps[plan.bundleID] == nil else {
                await tap.teardown()
                continue
            }
            tap.setGain(latest.gain)
            taps[plan.bundleID] = tap
            if !plan.isMuted, !captureVerified { scheduleSilenceCheck(for: plan.bundleID, tap: tap) }
        }
    }

    private func scheduleSilenceCheck(for bundleID: String, tap: NotchAudioProcessTap) {
        silenceChecks[bundleID]?.cancel()
        silenceChecks[bundleID] = Task { [weak self] in
            try? await Task.sleep(for: Self.silenceWindow)
            guard !Task.isCancelled, let self, self.taps[bundleID] === tap else { return }
            self.silenceChecks[bundleID] = nil
            if tap.hasHeardSignal {
                self.captureVerified = true
                self.needsCapturePermission = false
                return
            }
            // A silent tap still mutes its app, so hand the audio back rather than swallow it.
            self.suspended.insert(bundleID)
            self.needsCapturePermission = true
            self.scheduleEngine()
        }
    }
}
