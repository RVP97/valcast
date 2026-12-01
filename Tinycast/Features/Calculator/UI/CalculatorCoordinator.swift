import AppKit

/// Owns copying a calculation out: the inline card records history, a history row never re-records.
@MainActor
final class CalculatorCoordinator {
    private let calcHistory: CalculatorHistoryStore
    private let paletteCoordinator: PaletteCoordinator
    private let windowController: PaletteWindowController
    private unowned let core: AppCore

    init(
        calcHistory: CalculatorHistoryStore, paletteCoordinator: PaletteCoordinator,
        windowController: PaletteWindowController, core: AppCore
    ) {
        self.calcHistory = calcHistory
        self.paletteCoordinator = paletteCoordinator
        self.windowController = windowController
        self.core = core
    }

    /// Both the ⌃⇧X chord and the menu row land here, so neither can skip the confirmation.
    func deleteAllHistory() async {
        guard
            await core.confirm(
                title: String(localized: "Clear calculation history?"),
                message: String(localized: "Every past calculation goes. This can't be undone."),
                symbol: PaletteMode.calculatorHistory.systemImage,
                confirmTitle: String(localized: "Clear History"))
        else { return }
        calcHistory.clearAll()
    }

    /// History records the canonical answer; only what reaches the pasteboard is localized.
    private var format: CalcNumberFormat { core.calcNumberFormat }
    private var copyFormat: CalcCopyFormat { core.settings.calcCopyFormat }

    private func copyAndNotify(_ text: String) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(text)
        let message =
            text.count <= 40
            ? String(localized: "Copied \(text)")
            : String(localized: "Copied to Clipboard")
        core.showMessage(message)
    }

    func copyCalculatorResult(_ result: CalcResult) {
        guard case .value(let display, let copyText) = result.payload else { return }
        calcHistory.record(expression: result.expression, result: display)
        copyAndNotify(
            copyFormat.apply(
                expression: result.expression, display: display, copyText: copyText, format: format))
    }

    func copyFormattedResult(_ result: CalcResult) {
        guard case .value(let display, _) = result.payload else { return }
        calcHistory.record(expression: result.expression, result: display)
        copyAndNotify(format.localized(display))
    }

    func copyUnformattedResult(_ result: CalcResult) {
        guard case .value(let display, let copyText) = result.payload else { return }
        calcHistory.record(expression: result.expression, result: display)
        copyAndNotify(format.localized(CalcFormatter.unformattedAnswer(copyText)))
    }

    func copyQuestion(_ result: CalcResult) {
        copyAndNotify(format.localizedExpression(result.expression))
    }

    func pasteCalculatorResult(_ result: CalcResult) {
        guard case .value(let display, let copyText) = result.payload else { return }
        calcHistory.record(expression: result.expression, result: display)
        let previous = windowController.previousApp
        let text = copyFormat.apply(
            expression: result.expression, display: display, copyText: copyText, format: format)
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.pasteString(text, previousApp: previous)
    }

    /// `⌘↵` on the card: the answer becomes the query, so the next step chains onto it.
    @discardableResult
    func putAnswerInSearchBar(_ result: CalcResult) -> Bool {
        guard case .value(let display, let copyText) = result.payload, result.canChain,
            !core.palette.isComposing
        else { return false }
        calcHistory.record(expression: result.expression, result: display)
        core.palette.rewriteQuery(format.localized(copyText))
        return true
    }

    @discardableResult
    func swapConversionQuery() -> Bool {
        guard !core.palette.isComposing,
            let swapped = CalcFormatter.swappedConversionQuery(core.palette.query)
        else { return false }
        core.palette.rewriteQuery(swapped)
        return true
    }

    func refreshExchangeRates() {
        core.currencyRates.refresh()
    }

    func copyCalculationWithExpression(_ result: CalcResult) {
        guard case .value(let display, let copyText) = result.payload else { return }
        calcHistory.record(expression: result.expression, result: display)
        copyAndNotify(
            CalcCopyFormat.expressionAndAnswer.apply(
                expression: result.expression, display: display, copyText: copyText, format: format))
    }

    func copyHistoryEntry(_ entry: CalcHistoryEntry) {
        copyAndNotify(
            copyFormat.apply(
                expression: entry.expression, display: entry.result, copyText: entry.copyText,
                format: format))
    }

    func copyHistoryFormatted(_ entry: CalcHistoryEntry) {
        copyAndNotify(format.localized(entry.result))
    }

    func copyHistoryUnformatted(_ entry: CalcHistoryEntry) {
        copyAndNotify(format.localized(CalcFormatter.unformattedAnswer(entry.copyText)))
    }

    func copyHistoryExpression(_ entry: CalcHistoryEntry) {
        copyAndNotify(format.localizedExpression(entry.expression))
    }

    func copyHistoryCalculation(_ entry: CalcHistoryEntry) {
        copyAndNotify(
            CalcCopyFormat.expressionAndAnswer.apply(
                expression: entry.expression, display: entry.result, copyText: entry.copyText,
                format: format))
    }

    func pasteHistoryEntry(_ entry: CalcHistoryEntry) {
        let previous = windowController.previousApp
        let text = copyFormat.apply(
            expression: entry.expression, display: entry.result, copyText: entry.copyText,
            format: format)
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.pasteString(text, previousApp: previous)
    }
}
