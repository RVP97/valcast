import Foundation

/// A browser the Browser feature reads. The raw value is the persisted spelling in settings.
enum BrowserApp: String, CaseIterable, Identifiable, Sendable, Codable {
    case safari
    case chrome
    case arc
    case brave
    case edge
    case vivaldi
    case orion

    /// How the browser's scripting dictionary names its tabs and windows.
    enum ScriptDialect: Sendable {
        /// `name`, `URL` and `current tab`: Safari's dictionary, which Orion copies.
        case webKit
        /// `title`, `URL` and `active tab index`.
        case chromium
        /// Chromium's names, but no active tab index; a tab is focused with `select`.
        case arc
    }

    var id: String { rawValue }

    var bundleID: String {
        switch self {
        case .safari: "com.apple.Safari"
        case .chrome: "com.google.Chrome"
        case .arc: "company.thebrowser.Browser"
        case .brave: "com.brave.Browser"
        case .edge: "com.microsoft.edgemac"
        case .vivaldi: "com.vivaldi.Vivaldi"
        case .orion: "com.kagi.kagimacOS"
        }
    }

    /// A product name, so it is never localized.
    var name: String {
        switch self {
        case .safari: "Safari"
        case .chrome: "Google Chrome"
        case .arc: "Arc"
        case .brave: "Brave"
        case .edge: "Microsoft Edge"
        case .vivaldi: "Vivaldi"
        case .orion: "Orion"
        }
    }

    var scriptDialect: ScriptDialect {
        switch self {
        case .safari, .orion: .webKit
        case .chrome, .brave, .edge, .vivaldi: .chromium
        case .arc: .arc
        }
    }

    /// The Chromium user-data folder under the home directory, holding one folder per profile.
    var chromiumDataPath: String? {
        switch self {
        case .chrome: "Library/Application Support/Google/Chrome"
        case .arc: "Library/Application Support/Arc/User Data"
        case .brave: "Library/Application Support/BraveSoftware/Brave-Browser"
        case .edge: "Library/Application Support/Microsoft Edge"
        case .vivaldi: "Library/Application Support/Vivaldi"
        case .safari, .orion: nil
        }
    }

    /// Safari keeps its library under `~/Library/Safari`, which Full Disk Access guards.
    var needsFullDiskAccess: Bool { self == .safari }

    var readsBookmarks: Bool { self == .safari || chromiumDataPath != nil }

    var readsHistory: Bool { self == .safari || chromiumDataPath != nil }

    static func with(bundleID: String) -> BrowserApp? {
        allCases.first { $0.bundleID == bundleID }
    }

    /// Settings stores the raw values; an unknown one, from a newer build, is skipped.
    static func decode(_ rawValues: [String]) -> [BrowserApp] {
        let chosen = Set(rawValues.compactMap(BrowserApp.init(rawValue:)))
        return allCases.filter(chosen.contains)
    }
}
