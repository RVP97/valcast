import AppKit

/// Timers' action surface: start one from typed text, pause, resume, cancel, and announce the end.
@MainActor
final class TimerCoordinator {
    let store: TimerStore
    private let settings: AppSettings
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(
        store: TimerStore, settings: AppSettings, paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.store = store
        self.settings = settings
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        store.onFinish = { [weak self] in self?.finished($0) }
    }

    func show() {
        paletteCoordinator.togglePalette(mode: .timers)
    }

    func start(_ request: TimerRequest) {
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette() }
        let timer = store.start(request)
        TimerAlertRunner.requestAuthorization()
        core.showMessage(String(localized: "Timer Started: \(Self.title(timer))"))
    }

    func togglePause(_ timer: TimerItem) {
        if timer.isPaused {
            store.resume(id: timer.id)
        } else {
            store.pause(id: timer.id)
        }
    }

    func cancel(_ timer: TimerItem) {
        store.cancel(id: timer.id)
    }

    func prepareForTermination() {
        store.stop()
    }

    /// The label when there is one, otherwise the length it was set for.
    static func title(_ timer: TimerItem) -> String {
        timer.label ?? TimerFormatting.duration(timer.duration, locale: .current)
    }

    private func finished(_ timer: TimerItem) {
        let title = Self.title(timer)
        core.showMessage(String(localized: "Timer Done: \(title)"))
        if settings.notchEnabled { core.notchCoordinator.notifyTimerFinished(title: title) }
        if settings.timersPlaySound { TimerAlertRunner.playSound() }
        TimerAlertRunner.post(title: String(localized: "Timer Done"), body: title, id: timer.id)
    }
}
