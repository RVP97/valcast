import Foundation

/// Groups curated extensions, UTTypes and URL schemes in the Settings and Palette browsers.
enum DefaultAppCategory: String, CaseIterable, Identifiable, Sendable {
    case code
    case documents
    case images
    case video
    case audio
    case archives
    case data
    case urlSchemes

    var id: String { rawValue }

    static let fileTypeCategories: [DefaultAppCategory] = [
        .code, .documents, .images, .video, .audio, .archives, .data
    ]

    var title: String {
        switch self {
        case .code: String(localized: "Code")
        case .documents: String(localized: "Documents")
        case .images: String(localized: "Images")
        case .video: String(localized: "Video")
        case .audio: String(localized: "Audio")
        case .archives: String(localized: "Archives")
        case .data: String(localized: "Data")
        case .urlSchemes: String(localized: "URL Schemes")
        }
    }

    var sfSymbol: String {
        switch self {
        case .code: "chevron.left.forwardslash.chevron.right"
        case .documents: "doc.text.fill"
        case .images: "photo.fill"
        case .video: "film.fill"
        case .audio: "music.note"
        case .archives: "doc.zipper"
        case .data: "curlybraces"
        case .urlSchemes: "link"
        }
    }
}

/// Distinguishes a file content type (UTType / extension) from a URL scheme.
enum DefaultAppTargetKind: Hashable, Sendable {
    case contentType(identifier: String, fileExtension: String?)
    case urlScheme(String)
}

/// One addressable file extension, UTType or URL scheme whose default handler can be changed.
struct DefaultAppTarget: Identifiable, Hashable, Sendable {
    let id: String
    let displayName: String
    let subtitle: String
    let kind: DefaultAppTargetKind
    let category: DefaultAppCategory
    let searchKeywords: [String]
    let isCustom: Bool

    init(
        id: String,
        displayName: String,
        subtitle: String,
        kind: DefaultAppTargetKind,
        category: DefaultAppCategory,
        searchKeywords: [String] = [],
        isCustom: Bool = false
    ) {
        self.id = id
        self.displayName = displayName
        self.subtitle = subtitle
        self.kind = kind
        self.category = category
        self.searchKeywords = searchKeywords
        self.isCustom = isCustom
    }

    var fileExtension: String? {
        if case .contentType(_, let ext) = kind { return ext }
        return nil
    }

    var utTypeIdentifier: String? {
        if case .contentType(let identifier, _) = kind { return identifier.isEmpty ? nil : identifier }
        return nil
    }

    var urlScheme: String? {
        if case .urlScheme(let scheme) = kind { return scheme }
        return nil
    }

    /// Canonical token shown as a compact badge (e.g. `.json`, `mailto://`, or a UTI).
    var badgeLabel: String {
        switch kind {
        case .contentType(let identifier, let ext):
            if let ext, !ext.isEmpty { return ".\(ext)" }
            return identifier
        case .urlScheme(let scheme):
            return "\(scheme)://"
        }
    }
}
