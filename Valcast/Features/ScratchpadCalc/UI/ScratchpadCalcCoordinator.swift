import AppKit
import SwiftUI
import UniformTypeIdentifiers

@MainActor
@Observable
final class ScratchpadCalcCoordinator {
    let store: ScratchpadCalcStore
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let currencyRates: CurrencyRateStore
    private unowned let core: AppCore

    @ObservationIgnored private var windowController: ScratchpadCalcWindowController?
    @ObservationIgnored private var menuBarController: ScratchpadCalcMenuBarController?
    @ObservationIgnored private var copyFlashTask: Task<Void, Never>?

    private(set) var sheetResult: ScratchpadSheetResult = .empty
    private(set) var copiedLineIndex: Int?
    var searchQuery = ""
    var isSidebarVisible = false

    init(
        settings: AppSettings,
        appIndex: AppIndex,
        currencyRates: CurrencyRateStore,
        core: AppCore,
        store: ScratchpadCalcStore = ScratchpadCalcStore()
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.currencyRates = currencyRates
        self.core = core
        self.store = store
    }

    var isEnabled: Bool { settings.scratchpadCalcEnabled }
    var isFloatingOnTop: Bool { settings.scratchpadCalcFloatOnTop }
    var fontSize: Double { settings.scratchpadCalcFontSize }
    var hasLiveRates: Bool { currencyRates.rates != nil }
    var isRefreshingRates: Bool { currencyRates.isRefreshing }

    var activeConfig: ScratchpadCalcConfig {
        let resolvedCurrency: String
        if settings.scratchpadCalcDefaultCurrency == "AUTO" {
            resolvedCurrency = Locale.current.currency?.identifier ?? "USD"
        } else {
            resolvedCurrency = settings.scratchpadCalcDefaultCurrency
        }
        let rateTable: ScratchpadRateTable
        if let rates = currencyRates.rates {
            rateTable = ScratchpadRateTable(
                base: rates.base, rates: rates.rates, fetchedAt: rates.fetchedAt)
        } else {
            rateTable = .empty
        }
        return ScratchpadCalcConfig(
            defaultCurrency: resolvedCurrency,
            baseFontSizePx: settings.scratchpadCalcCSSBaseFontSize,
            screenPPI: settings.scratchpadCalcScreenPPI,
            precision: settings.scratchpadCalcPrecision,
            groupThousands: settings.scratchpadCalcGroupThousands,
            rates: rateTable
        )
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(
            [.scratchpadCalc, .newCalculationSheet], settings.scratchpadCalcEnabled)
        applyMenuBarItem()
        guard !settings.scratchpadCalcEnabled else { return }
        teardownAll()
    }

    func applyMenuBarItem() {
        let shows = settings.scratchpadCalcEnabled && settings.scratchpadCalcShowInMenuBar
        guard shows != (menuBarController != nil) else { return }
        menuBarController?.remove()
        menuBarController = shows ? ScratchpadCalcMenuBarController(coordinator: self) : nil
    }

    func applySettings() {
        guard settings.scratchpadCalcEnabled else { return }
        windowController?.applyFloatingLevel(settings.scratchpadCalcFloatOnTop)
        if store.isLoaded {
            recompute()
        }
    }

    func toggleWindow() {
        guard settings.scratchpadCalcEnabled else { return }
        if windowController?.isVisible == true {
            hideWindow()
        } else {
            showWindow()
        }
    }

    func showWindow() {
        guard settings.scratchpadCalcEnabled else { return }
        menuBarController?.closePopover()
        prepareSurface()
        let controller = windowController
            ?? ScratchpadCalcWindowController(coordinator: self, activation: core.activationPolicy)
        windowController = controller
        controller.show()
    }

    func hideWindow() {
        windowController?.hide()
    }

    func windowDidClose() {
        copyFlashTask?.cancel()
        copyFlashTask = nil
        copiedLineIndex = nil
        store.flush()
        // Release view state when neither window nor menu bar popover is active.
        if menuBarController?.isPopoverShown != true {
            sheetResult = .empty
            windowController = nil
        }
    }

    func prepareSurface() {
        store.ensureLoaded()
        recompute()
    }

    func popoverDidClose() {
        copyFlashTask?.cancel()
        copyFlashTask = nil
        copiedLineIndex = nil
        store.flush()
        if windowController?.isVisible != true {
            sheetResult = .empty
        }
    }

    func createNewSheet(openWindow: Bool = true) {
        guard settings.scratchpadCalcEnabled else { return }
        store.createSheet()
        recompute()
        if openWindow {
            showWindow()
        }
    }

    func selectSheet(id: UUID) {
        store.selectSheet(id: id)
        recompute()
    }

    func selectSheet(at index: Int) {
        store.selectSheet(at: index)
        recompute()
    }

    func updateActiveContent(_ content: String) {
        store.updateActiveContent(content)
        recompute()
    }

    func renameSheet(id: UUID, to title: String) {
        store.renameSheet(id: id, to: title)
    }

    func duplicateSheet(id: UUID) {
        store.duplicateSheet(id: id)
        recompute()
    }

    func deleteSheet(id: UUID) {
        store.deleteSheet(id: id)
        recompute()
    }

    func toggleFloatOnTop() {
        settings.scratchpadCalcFloatOnTop.toggle()
        windowController?.applyFloatingLevel(settings.scratchpadCalcFloatOnTop)
    }

    func toggleSidebar() {
        isSidebarVisible.toggle()
    }

    func adjustFontSize(delta: Double) {
        let clamped = min(max(settings.scratchpadCalcFontSize + delta, 12), 24)
        settings.scratchpadCalcFontSize = clamped
    }

    func copyResult(at lineIndex: Int) {
        guard sheetResult.lines.indices.contains(lineIndex),
            let text = sheetResult.lines[lineIndex].copyValue
        else { return }
        writeToPasteboard(text)
        copiedLineIndex = lineIndex
        copyFlashTask?.cancel()
        copyFlashTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(1100))
            guard !Task.isCancelled, let self else { return }
            self.copiedLineIndex = nil
        }
    }

    func copyAllWithResults() {
        guard store.isLoaded else { return }
        let exported = ScratchpadSheetEngine.exportPlainText(
            text: store.activeContent, result: sheetResult)
        writeToPasteboard(exported)
        core.showMessage(String(localized: "Copied sheet with results"))
    }

    func exportSheet(asMarkdown: Bool) {
        guard store.isLoaded else { return }
        let title = store.activeTitle
        let body =
            asMarkdown
            ? ScratchpadSheetEngine.exportMarkdown(
                title: title, text: store.activeContent, result: sheetResult)
            : ScratchpadSheetEngine.exportPlainText(text: store.activeContent, result: sheetResult)

        let panel = NSSavePanel()
        panel.allowedContentTypes = asMarkdown ? [.plainText] : [.plainText]
        let ext = asMarkdown ? "md" : "txt"
        panel.nameFieldStringValue = "\(title).\(ext)"
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try body.write(to: url, atomically: true, encoding: .utf8)
            core.showMessage(String(localized: "Exported \(title).\(ext)"))
        } catch {
            core.showMessage(error.localizedDescription, tone: .danger)
        }
    }

    func refreshCurrencyRates() {
        currencyRates.refresh()
    }

    func openSettings() {
        core.settingsCoordinator.show(SettingsRequest(tab: .scratchpadCalc))
    }

    func prepareForTermination() {
        store.flush()
    }

    func recompute() {
        guard store.isLoaded else {
            sheetResult = .empty
            return
        }
        sheetResult = ScratchpadSheetEngine.evaluate(text: store.activeContent, config: activeConfig)
    }

    private func writeToPasteboard(_ text: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
    }

    private func teardownAll() {
        copyFlashTask?.cancel()
        copyFlashTask = nil
        copiedLineIndex = nil
        menuBarController?.remove()
        menuBarController = nil
        windowController?.closeImmediately()
        windowController = nil
        sheetResult = .empty
        searchQuery = ""
        isSidebarVisible = false
        store.stop()
    }
}
