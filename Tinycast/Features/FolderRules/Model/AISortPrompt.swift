import Foundation

/// Builds bounded prompts and sanitizes folder suggestions for on-device Apple Intelligence sort.
enum AISortPrompt {
    static let maxTextExcerptCharacters = 2_000

    static let systemInstructions = """
        You organize files into concise category subfolder names.
        Reply with ONLY a single relative folder path (1 or 2 levels, e.g. "Invoices" or "Finance/Bank Statements").
        Prefer reusing one of the existing folders when it fits.
        No quotes, no explanation, no punctuation other than "/" between levels, no leading slash.
        """

    static func userPrompt(
        fileName: String,
        fileExtension: String,
        kindTitle: String,
        existingSubfolders: [String],
        textExcerpt: String?,
        hint: String
    ) -> String {
        var lines: [String] = []
        lines.append("File name: \(fileName)")
        if !fileExtension.isEmpty { lines.append("Extension: .\(fileExtension)") }
        lines.append("Kind: \(kindTitle)")
        if !existingSubfolders.isEmpty {
            let capped = Array(existingSubfolders.prefix(24)).joined(separator: ", ")
            lines.append("Existing folders: \(capped)")
        }
        let trimmedHint = hint.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmedHint.isEmpty {
            lines.append("User guidance: \(trimmedHint)")
        }
        if let excerpt = textExcerpt?.trimmingCharacters(in: .whitespacesAndNewlines),
            !excerpt.isEmpty
        {
            let bounded = String(excerpt.prefix(maxTextExcerptCharacters))
            lines.append("Content excerpt:\n\(bounded)")
        }
        lines.append("Folder path:")
        return lines.joined(separator: "\n")
    }

    /// Cleans a model reply into a safe 1-2 segment relative subfolder name, or nil if unusable.
    static func sanitizeResponse(
        _ raw: String, existingSubfolders: [String] = []
    ) -> String? {
        let firstLine = raw
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isNewline)
            .first
            .map(String.init) ?? ""

        var cleaned = firstLine
            .trimmingCharacters(in: CharacterSet(charactersIn: "\"'`*•- "))
        if let colonRange = cleaned.range(of: "Folder:", options: .caseInsensitive) {
            cleaned = String(cleaned[colonRange.upperBound...])
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'` "))
        }

        let segments = cleaned
            .split(separator: "/")
            .map { PatternTokenExpander.sanitizePathComponent(String($0)) }
            .filter { !$0.isEmpty }
            .prefix(2)
        guard !segments.isEmpty else { return nil }

        let joined = segments.joined(separator: "/")
        guard joined.count <= 60 else { return nil }

        // Prefer exact case of an existing folder when the model matched case-insensitively.
        if let existing = existingSubfolders.first(where: { $0.caseInsensitiveCompare(joined) == .orderedSame }) {
            return existing
        }
        return joined
    }
}
