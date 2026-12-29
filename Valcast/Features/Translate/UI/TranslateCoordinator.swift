import AppKit

@MainActor
final class TranslateCoordinator {
    let session = TranslateSession()
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func show(initialText: String? = nil) {
        let defaultTarget = TranslateLanguagePair.defaultTargetIdentifier(
            preferredLanguages: SystemLanguages.preferred,
            stored: core.quickActionSettings.settings.targetLanguage)
        session.prepareIfNeeded(defaultTarget: defaultTarget)
        if let initialText, !initialText.isEmpty {
            session.updateInput(initialText)
        }
        paletteCoordinator.togglePalette(mode: .translator)
    }

    func copyTranslation() {
        let text = session.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        Paster.copyPlainText(text)
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(String(localized: "Copied Translation"))
    }

    func pasteTranslation() {
        let text = session.outputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { return }
        let previous = paletteCoordinator.targetApp
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.pasteString(text, previousApp: previous)
    }

    func pasteFromClipboard() {
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            core.showMessage(String(localized: "Clipboard has no text"), tone: .neutral)
            return
        }
        session.updateInput(text)
    }

    func swapLanguages() {
        session.swapLanguages()
    }

    func clear() {
        session.clear()
    }
}
