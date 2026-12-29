import Foundation

enum TranslateSourceChoice: Equatable, Hashable, Sendable {
    case auto
    case language(String)

    var identifier: String? {
        switch self {
        case .auto: nil
        case .language(let id): id
        }
    }
}

/// Pure language-pair state for the side-by-side translator.
struct TranslateLanguagePair: Equatable, Sendable {
    var source: TranslateSourceChoice
    var targetIdentifier: String
    var detectedSourceIdentifier: String?

    var canSwap: Bool {
        guard let effectiveSource = source.identifier ?? detectedSourceIdentifier else {
            return false
        }
        return !Self.sameBaseLanguage(effectiveSource, targetIdentifier)
    }

    @discardableResult
    mutating func swap() -> Bool {
        guard let effectiveSource = source.identifier ?? detectedSourceIdentifier,
            !Self.sameBaseLanguage(effectiveSource, targetIdentifier)
        else { return false }
        let previousTarget = targetIdentifier
        source = .language(previousTarget)
        targetIdentifier = effectiveSource
        detectedSourceIdentifier = nil
        return true
    }

    static func defaultTargetIdentifier(preferredLanguages: [String], stored: String) -> String {
        let trimmed = stored.trimmingCharacters(in: .whitespacesAndNewlines)
        if !trimmed.isEmpty { return trimmed }
        let primary = preferredLanguages.first?.lowercased() ?? "en"
        return primary.hasPrefix("en") ? "es" : "en"
    }

    static func sameBaseLanguage(_ lhs: String, _ rhs: String) -> Bool {
        let left = Locale.Language(identifier: lhs)
        let right = Locale.Language(identifier: rhs)
        return left.languageCode == right.languageCode && left.script == right.script
    }
}
