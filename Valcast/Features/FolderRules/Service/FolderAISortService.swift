import Foundation

/// On-device Apple Intelligence categorizer for the optional "Sort with AI" rule action.
nonisolated enum FolderAISortService {
    static func availabilityStatus() -> AppleIntelligenceStatus {
        AppleIntelligenceProvider.status()
    }

    static func suggestSubfolder(
        for file: FolderFileSnapshot,
        existingSubfolders: [String],
        config: AISortConfig
    ) async -> String? {
        guard AppleIntelligenceProvider.status().isAvailable else { return nil }
        let excerpt = FileContentInspector.extractText(from: file.url)
        let prompt = AISortPrompt.userPrompt(
            fileName: file.fullName,
            fileExtension: file.fileExtension,
            kindTitle: file.kind.title,
            existingSubfolders: existingSubfolders,
            textExcerpt: excerpt,
            hint: config.instructionHint)

        let request = AIRequest(
            instructions: AISortPrompt.systemInstructions,
            messages: [AIMessage(role: .user, text: prompt)],
            maxOutputTokens: 48)

        let provider = AppleIntelligenceProvider()
        var collected = ""
        do {
            for try await chunk in provider.stream(request) {
                try Task.checkCancellation()
                if case .text(let delta) = chunk {
                    collected.append(delta)
                }
            }
        } catch {
            return nil
        }
        return AISortPrompt.sanitizeResponse(collected, existingSubfolders: existingSubfolders)
    }
}
