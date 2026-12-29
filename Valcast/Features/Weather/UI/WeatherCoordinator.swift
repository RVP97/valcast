import AppKit

@MainActor
final class WeatherCoordinator {
    let store: WeatherStore
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(settings: AppSettings, paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.store = WeatherStore(settings: settings)
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func show() {
        store.refreshIfStale()
        paletteCoordinator.togglePalette(mode: .weather)
    }

    func select(_ location: WeatherLocation) {
        core.palette.query = ""
        core.palette.selection = 0
        store.select(location)
    }

    func refresh() {
        store.refresh()
    }

    func toggleUnit() {
        store.toggleUnit()
    }

    func copySummary() {
        guard let forecast = store.forecast else { return }
        Paster.copyPlainText(forecast.summaryLine(unit: store.unit))
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(String(localized: "Copied Weather"))
    }
}
