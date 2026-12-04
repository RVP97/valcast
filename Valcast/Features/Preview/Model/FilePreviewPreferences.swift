import Foundation

/// Code font size preset for source, raw text, and hex views inside Universal File Preview.
enum FilePreviewCodeFontSize: String, CaseIterable, Codable, Sendable, Identifiable {
    case compact
    case standard
    case comfortable
    case large

    var id: Self { self }

    var pointSize: Double {
        switch self {
        case .compact: 11.5
        case .standard: 13.0
        case .comfortable: 14.5
        case .large: 16.0
        }
    }

    var title: String {
        switch self {
        case .compact: String(localized: "Compact")
        case .standard: String(localized: "Standard")
        case .comfortable: String(localized: "Comfortable")
        case .large: String(localized: "Large")
        }
    }
}

/// Canvas backdrop behind transparent images and SVGs.
enum FilePreviewBackdropStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case checkerboard
    case dark
    case light

    var id: Self { self }

    var title: String {
        switch self {
        case .checkerboard: String(localized: "Checkerboard")
        case .dark: String(localized: "Dark")
        case .light: String(localized: "Light")
        }
    }
}

/// Hard memory and row ceilings so opening multi-gigabyte files stays instant and bounded.
enum FilePreviewLimits {
    static let maxTextBytes: Int = 2 * 1024 * 1024
    static let maxCSVRows: Int = 5_000
    static let maxCSVColumns: Int = 256
    static let hexPageBytes: Int = 256 * 1024
    static let maxArchiveEntries: Int = 20_000
    static let maxSQLitePreviewRows: Int = 500
    static let maxStructuredNodes: Int = 25_000
    static let headerSniffBytes: Int = 8 * 1024
    static let maxAutoHashBytes: Int64 = 64 * 1024 * 1024
}
