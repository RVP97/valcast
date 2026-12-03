import Foundation

/// The per-emoji tones picked from the variant strip, persisted beside pins and history.
@MainActor
@Observable
final class EmojiToneStore {
    private let fileURL: URL
    private(set) var memory: EmojiToneMemory
    @ObservationIgnored var onPersistenceFailure: (() -> Void)?

    init(fileURL: URL = AppPaths.applicationSupport().appendingPathComponent("emoji-tones.json")) {
        self.fileURL = fileURL
        memory = (try? Data(contentsOf: fileURL)).map(EmojiToneMemory.decode) ?? EmojiToneMemory()
    }

    func remember(_ tone: EmojiSkinTone, for entry: EmojiEntry) {
        guard memory.remember(tone, for: entry) else { return }
        do {
            try memory.encoded().write(to: fileURL, options: .atomic)
        } catch {
            onPersistenceFailure?()
        }
    }
}
