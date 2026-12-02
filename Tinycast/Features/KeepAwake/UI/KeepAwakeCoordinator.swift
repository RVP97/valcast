import AppKit

/// Keep Awake's action surface: start, extend or end the assertion, and say so.
@MainActor
final class KeepAwakeCoordinator {
    static let presets: [Int] = [15 * 60, 3600, 2 * 3600]

    let session: KeepAwakeSession
    private let settings: AppSettings
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    private var menuBar: KeepAwakeMenuBarController?

    init(
        session: KeepAwakeSession, settings: AppSettings, paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.session = session
        self.settings = settings
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        session.onExpire = { [weak self] in self?.didExpire() }
    }

    func toggle() {
        if session.isActive {
            turnOff()
        } else {
            keepAwake(until: nil)
        }
    }

    func keepAwake(for seconds: Int) {
        keepAwake(until: Date.now.addingTimeInterval(TimeInterval(seconds)))
    }

    func keepAwake(until end: Date?) {
        dismissPalette()
        guard session.start(mode: settings.keepAwakeMode, until: end) else {
            core.showMessage(String(localized: "Couldn't Keep Your Mac Awake"), tone: .danger)
            return
        }
        applyMenuBarItem()
        core.showMessage(statusLine)
    }

    func turnOff() {
        dismissPalette()
        session.stop()
        applyMenuBarItem()
        core.showMessage(String(localized: "Keep Awake Off"), tone: .neutral)
    }

    /// The screen whose search field takes "45m" or "17:30" as the end.
    func showOptions() {
        paletteCoordinator.togglePalette(mode: .keepAwake)
    }

    func applyMode() {
        session.change(mode: settings.keepAwakeMode)
        // IOKit can refuse the new assertion, which ends the session.
        applyMenuBarItem()
    }

    func applyMenuBarItem() {
        guard session.isActive, settings.keepAwakeShowsInMenuBar else {
            menuBar?.remove()
            menuBar = nil
            return
        }
        if menuBar == nil { menuBar = KeepAwakeMenuBarController(coordinator: self) }
        menuBar?.update(status: statusLine)
    }

    func prepareForTermination() {
        session.stop()
        menuBar?.remove()
        menuBar = nil
    }

    var statusLine: String {
        guard session.isActive else { return String(localized: "Keep Awake Off") }
        guard let end = session.end else { return String(localized: "Keeping Awake Indefinitely") }
        return String(localized: "Keeping Awake Until \(Self.endTime(end))")
    }

    static func endTime(_ end: Date) -> String {
        Calendar.current.isDate(end, inSameDayAs: .now)
            ? end.formatted(date: .omitted, time: .shortened)
            : end.formatted(.dateTime.weekday(.abbreviated).hour().minute())
    }

    private func didExpire() {
        applyMenuBarItem()
        core.showMessage(String(localized: "Keep Awake Ended"), tone: .neutral)
    }

    private func dismissPalette() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette()
    }
}
