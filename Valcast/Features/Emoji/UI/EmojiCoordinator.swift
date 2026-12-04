import AppKit

/// Owns emoji delivery: frequency tallies the base glyph, the configured tone applies at copy time.
@MainActor
final class EmojiCoordinator {
    private let frequentEmoji: FrequentEmojiStore
    private let tones: EmojiToneStore
    private let settings: AppSettings
    private let windowController: PaletteWindowController
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(
        frequentEmoji: FrequentEmojiStore,
        tones: EmojiToneStore,
        settings: AppSettings,
        windowController: PaletteWindowController,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.frequentEmoji = frequentEmoji
        self.tones = tones
        self.settings = settings
        self.windowController = windowController
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    /// `picked` comes from the variant strip and becomes this emoji's tone from then on.
    func pasteEmoji(_ entry: EmojiEntry, tone picked: EmojiSkinTone? = nil) {
        let text = deliver(entry, picked: picked)
        let previous = windowController.previousApp
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.pasteString(text, previousApp: previous)
    }

    func copyEmoji(_ entry: EmojiEntry, tone picked: EmojiSkinTone? = nil) {
        let text = deliver(entry, picked: picked)
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyString(text)
    }

    /// The palette stays up and covers the target, so the HUD is what says the paste landed.
    func pasteEmojiKeepingWindowOpen(_ entry: EmojiEntry, tone picked: EmojiSkinTone? = nil) {
        windowController.pasteStringKeepingWindowOpen(deliver(entry, picked: picked))
        core.showMessage(String(localized: "Pasted"))
    }

    private func deliver(_ entry: EmojiEntry, picked: EmojiSkinTone?) -> String {
        frequentEmoji.record(entry.glyph)
        guard let picked else { return tones.memory.display(entry, default: settings.emojiSkinTone) }
        tones.remember(picked, for: entry)
        return entry.display(tone: picked)
    }
}
