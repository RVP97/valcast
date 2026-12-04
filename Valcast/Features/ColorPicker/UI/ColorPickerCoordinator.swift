import AppKit

/// Drives macOS's native magnifying-glass eyedropper (`NSColorSampler`) and Color Picker History.
@MainActor
final class ColorPickerCoordinator {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let store: ColorPickerStore
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator
    private let windowController: PaletteWindowController
    private unowned let core: AppCore

    init(
        settings: AppSettings,
        appIndex: AppIndex,
        store: ColorPickerStore,
        palette: PaletteState,
        paletteCoordinator: PaletteCoordinator,
        windowController: PaletteWindowController,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.store = store
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.windowController = windowController
        self.core = core
    }

    func applyEnabled() {
        appIndex.setCommandsVisible([.pickColor, .colorHistory], settings.colorPickerEnabled)
        guard !settings.colorPickerEnabled else { return }
        if palette.mode == .colorHistory {
            palette.prepare(mode: .launcher)
        }
    }

    func showHistory() {
        guard settings.colorPickerEnabled else { return }
        paletteCoordinator.togglePalette(mode: .colorHistory)
    }

    func pickColor() {
        guard settings.colorPickerEnabled else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        let sampler = NSColorSampler()
        sampler.show { [weak self] selected in
            Task { @MainActor [weak self] in
                guard let self, let selected else { return }
                guard let srgb = selected.usingColorSpace(.sRGB) else { return }
                let value = ColorValue(
                    red: Double(srgb.redComponent),
                    green: Double(srgb.greenComponent),
                    blue: Double(srgb.blueComponent),
                    alpha: Double(srgb.alphaComponent))
                _ = self.store.record(value)
                let format = ColorPickerFormat(rawValue: self.settings.colorPickerFormat) ?? .hex
                let text = format.formatted(value)
                Paster.copyPlainText(text)
                self.core.showMessage(String(localized: "Copied \(text)"))
            }
        }
    }

    func copy(_ item: PickedColor, as format: ColorPickerFormat? = nil) {
        let resolved = format ?? (ColorPickerFormat(rawValue: settings.colorPickerFormat) ?? .hex)
        let text = resolved.formatted(item.value)
        Paster.copyPlainText(text)
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(String(localized: "Copied \(text)"))
    }

    func paste(_ item: PickedColor, as format: ColorPickerFormat? = nil) {
        let resolved = format ?? (ColorPickerFormat(rawValue: settings.colorPickerFormat) ?? .hex)
        let text = resolved.formatted(item.value)
        let previous = windowController.previousApp
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.pasteString(text, previousApp: previous)
    }

    func remove(_ item: PickedColor) {
        store.remove(item)
    }

    func clearHistory() {
        store.clear()
        core.showMessage(String(localized: "Cleared color history"))
    }
}
