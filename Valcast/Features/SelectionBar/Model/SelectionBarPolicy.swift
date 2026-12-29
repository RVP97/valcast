import Foundation

enum SelectionBarAction: String, Equatable, Identifiable, Sendable {
    case copy
    case translate
    case openURL
    case define
    case fixGrammar
    case summarize

    var id: String { rawValue }

    var title: String {
        switch self {
        case .copy: String(localized: "Copy")
        case .translate: String(localized: "Translate")
        case .openURL: String(localized: "Open URL")
        case .define: String(localized: "Define")
        case .fixGrammar: String(localized: "Fix Grammar")
        case .summarize: String(localized: "Summarize")
        }
    }

    var systemImage: String {
        switch self {
        case .copy: "doc.on.doc"
        case .translate: "translate"
        case .openURL: "safari"
        case .define: "book.closed"
        case .fixGrammar: "textformat.abc"
        case .summarize: "text.alignleft"
        }
    }
}

struct SelectionBarContext: Equatable, Sendable {
    let text: String
    let detectedURL: URL?
    let actions: [SelectionBarAction]
}

/// Pure eligibility and action-selection policy for the floating PopClip-style selection bar.
enum SelectionBarPolicy {
    static let maxTextLength = 4_000
    static let minimumDragDistance: Double = 10

    static func evaluate(
        rawText: String,
        sourceBundleID: String?,
        ownBundleID: String?,
        isSecureField: Bool,
        quickActionsEnabled: Bool
    ) -> SelectionBarContext? {
        guard !isSecureField else { return nil }
        if let sourceBundleID, let ownBundleID, sourceBundleID == ownBundleID { return nil }
        let trimmed = rawText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, trimmed.count <= maxTextLength else { return nil }

        let detectedURL = detectURL(in: trimmed)
        let wordCount = trimmed.split(whereSeparator: \.isWhitespace).count
        let isShortTerm = detectedURL == nil && wordCount <= 3 && trimmed.count <= 40

        var actions: [SelectionBarAction] = [.copy]
        if detectedURL != nil {
            actions.append(.openURL)
        }
        actions.append(.translate)
        if isShortTerm {
            actions.append(.define)
        }
        if quickActionsEnabled {
            actions.append(.fixGrammar)
            if wordCount >= 8 {
                actions.append(.summarize)
            }
        }
        return SelectionBarContext(text: trimmed, detectedURL: detectedURL, actions: actions)
    }

    private static func detectURL(in text: String) -> URL? {
        guard !text.contains(where: \.isWhitespace),
            let url = URL(string: text),
            let scheme = url.scheme?.lowercased(),
            scheme == "http" || scheme == "https",
            let host = url.host, host.contains(".")
        else { return nil }
        return url
    }
}
