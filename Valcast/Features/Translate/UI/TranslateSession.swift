import Foundation

@MainActor
@Observable
final class TranslateSession {
    var inputText = ""
    private(set) var outputText = ""
    private(set) var translatedSourceText = ""
    var pair = TranslateLanguagePair(source: .auto, targetIdentifier: "es")

    var hasFreshTranslation: Bool {
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        return !isTranslating && !outputText.isEmpty && translatedSourceText == trimmed
    }
    private(set) var supportedLanguages: [Locale.Language] = []
    private(set) var isTranslating = false
    private(set) var errorMessage: String?

    @ObservationIgnored private var translationTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0
    @ObservationIgnored private var didInitializeTarget = false

    func prepareIfNeeded(defaultTarget: String) {
        if !didInitializeTarget {
            pair.targetIdentifier = defaultTarget
            didInitializeTarget = true
        }
        guard supportedLanguages.isEmpty else { return }
        Task { [weak self] in
            let languages = await TextTranslator.supportedLanguages()
            guard let self else { return }
            self.supportedLanguages = languages
        }
    }

    func updateInput(_ text: String) {
        inputText = text
        scheduleTranslation()
    }

    func setSource(_ choice: TranslateSourceChoice) {
        pair.source = choice
        if choice != .auto { pair.detectedSourceIdentifier = nil }
        scheduleTranslation(immediate: true)
    }

    func setTarget(_ identifier: String) {
        pair.targetIdentifier = identifier
        scheduleTranslation(immediate: true)
    }

    func swapLanguages() {
        guard pair.swap() else { return }
        if !outputText.isEmpty {
            inputText = outputText
            outputText = ""
        }
        scheduleTranslation(immediate: true)
    }

    func clear() {
        translationTask?.cancel()
        inputText = ""
        outputText = ""
        translatedSourceText = ""
        errorMessage = nil
        pair.detectedSourceIdentifier = nil
        isTranslating = false
    }

    func scheduleTranslation(immediate: Bool = false) {
        translationTask?.cancel()
        generation += 1
        let expected = generation
        let trimmed = inputText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            outputText = ""
            translatedSourceText = ""
            errorMessage = nil
            pair.detectedSourceIdentifier = nil
            isTranslating = false
            return
        }
        let sourceLanguage = pair.source.identifier.map(Locale.Language.init(identifier:))
        let targetLanguage = Locale.Language(identifier: pair.targetIdentifier)
        isTranslating = true
        errorMessage = nil
        translationTask = Task { [weak self] in
            if !immediate {
                try? await Task.sleep(for: .milliseconds(220))
            }
            guard !Task.isCancelled, let self, self.generation == expected else { return }
            do {
                let result = try await TextTranslator.translate(
                    trimmed, from: sourceLanguage, to: targetLanguage)
                guard !Task.isCancelled, self.generation == expected else { return }
                self.outputText = result.text
                self.translatedSourceText = trimmed
                if self.pair.source == .auto {
                    self.pair.detectedSourceIdentifier = result.detectedSource.minimalIdentifier
                }
                self.errorMessage = nil
                self.isTranslating = false
            } catch is CancellationError {
                return
            } catch {
                guard !Task.isCancelled, self.generation == expected else { return }
                self.outputText = ""
                self.errorMessage = error.localizedDescription
                self.isTranslating = false
            }
        }
    }
}
