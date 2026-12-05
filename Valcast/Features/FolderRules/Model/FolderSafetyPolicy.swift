import Foundation

/// Blocks dangerous root paths from being watched or pruned automatically.
enum FolderSafetyPolicy {
    static let forbiddenPaths: Set<String> = [
        "/", "/System", "/Applications", "/Library", "/Users", "/usr", "/bin", "/sbin",
        "/private", "/var", "/etc", "/Volumes"
    ]

    /// macOS folder metadata entries that custom rules must never move, rename, or trash.
    static let systemMetadataFiles: Set<String> = [
        ".DS_Store", ".localized", "Icon\r", ".fseventsd", ".Spotlight-V100",
        ".Trashes", ".TemporaryItems"
    ]

    static func isSystemMetadataFile(_ fileName: String) -> Bool {
        systemMetadataFiles.contains(fileName)
    }

    static func isSafeWatchedFolder(path: String, homePath: String) -> Bool {
        let normalizedHome = URL(filePath: homePath).standardizedFileURL.path
        let expandedRaw: String
        if path == "~" {
            expandedRaw = normalizedHome
        } else if path.hasPrefix("~/") {
            expandedRaw = normalizedHome + String(path.dropFirst())
        } else {
            expandedRaw = path
        }
        let expanded = URL(filePath: expandedRaw).standardizedFileURL.path

        if forbiddenPaths.contains(expanded) { return false }
        if expanded == normalizedHome { return false }
        if expanded.hasPrefix("/System/") || expanded.hasPrefix("/Library/") { return false }
        if expanded == "\(normalizedHome)/Library" || expanded.hasPrefix("\(normalizedHome)/Library/") {
            return false
        }
        return !expanded.isEmpty
    }
}
