import AppKit

@MainActor
@Observable
final class BatteryHealthSession {
    private let settings: AppSettings
    private(set) var report: BatteryHealthReport?
    @ObservationIgnored private var notifiedForTarget = false
    @ObservationIgnored private var monitorTask: Task<Void, Never>?
    @ObservationIgnored var onChargeLimitReached: ((Int) -> Void)?

    var chargeGuardTarget: BatteryChargeGuardTarget { settings.batteryChargeGuardTarget }

    init(settings: AppSettings) {
        self.settings = settings
    }

    func startIfNeeded() {
        guard settings.batteryChargeGuardTarget != .off else {
            stopMonitoring()
            return
        }
        guard monitorTask == nil else { return }
        monitorTask = Task { [weak self] in
            while !Task.isCancelled, let self {
                await self.refresh(checkGuard: true)
                try? await Task.sleep(for: .seconds(60))
            }
        }
    }

    func stopMonitoring() {
        monitorTask?.cancel()
        monitorTask = nil
    }

    func setChargeGuardTarget(_ target: BatteryChargeGuardTarget) {
        settings.batteryChargeGuardTarget = target
        notifiedForTarget = false
        if target == .off {
            stopMonitoring()
        } else {
            startIfNeeded()
        }
    }

    func refresh(checkGuard: Bool = false) async {
        let raw = await Self.readBattery()
        guard !Task.isCancelled else { return }
        let snapshot = SystemStatsBatteryMath.compute(raw)
        report = BatteryHealthReport(
            snapshot: snapshot,
            nominalMaxCapacity: raw.nominalMaxCapacity,
            designCapacity: raw.designCapacity)
        if checkGuard {
            let decision = BatteryChargeGuardPolicy.evaluate(
                snapshot: snapshot, target: settings.batteryChargeGuardTarget,
                alreadyNotified: notifiedForTarget)
            notifiedForTarget = decision.nextNotified
            if decision.shouldNotify {
                onChargeLimitReached?(settings.batteryChargeGuardTarget.rawValue)
            }
        }
    }

    @concurrent private static func readBattery() async -> SystemStatsRawBattery {
        SystemStatsBatteryReader.read()
    }
}

@MainActor
final class BatteryCoordinator {
    let session: BatteryHealthSession
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(settings: AppSettings, paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.session = BatteryHealthSession(settings: settings)
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        session.onChargeLimitReached = { [weak core] target in
            core?.showMessage(
                String(localized: "Battery reached \(target)% — unplug to protect battery health"),
                tone: .neutral)
        }
    }

    func start() {
        session.startIfNeeded()
    }

    func show() {
        paletteCoordinator.togglePalette(mode: .batteryHealth)
    }

    func refresh() {
        Task { await session.refresh(checkGuard: true) }
    }

    func setChargeGuardTarget(_ target: BatteryChargeGuardTarget) {
        session.setChargeGuardTarget(target)
        if target == .off {
            core.showMessage(String(localized: "Charge alert turned off"), tone: .neutral)
        } else {
            core.showMessage(String(localized: "Charge alert set to \(target.label)"))
        }
    }

    func copyReport() {
        guard let report = session.report else { return }
        Paster.copyPlainText(report.summaryText)
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(String(localized: "Copied Battery Report"))
    }
}
