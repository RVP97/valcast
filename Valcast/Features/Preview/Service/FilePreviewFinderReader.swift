import AppKit
import Foundation

/// Resolves files to preview from Finder selection, clipboard URLs, or an open panel.
enum FilePreviewFinderReader {
    static func selectedFinderURLs() async -> [URL] {
        await Task.detached(priority: .userInitiated) {
            let script = """
                tell application "Finder"
                    set sel to selection
                    set out to ""
                    repeat with itemRef in sel
                        set out to out & (POSIX path of (itemRef as alias)) & linefeed
                    end repeat
                    return out
                end tell
                """
            var error: NSDictionary?
            guard let output = NSAppleScript(source: script)?
                .executeAndReturnError(&error)
                .stringValue
            else { return [] }

            return output
                .split(whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty && FileManager.default.fileExists(atPath: $0) }
                .map { URL(fileURLWithPath: $0) }
        }.value
    }

    @MainActor
    static func clipboardFileURLs() -> [URL] {
        let board = NSPasteboard.general
        let options: [NSPasteboard.ReadingOptionKey: Any] = [.urlReadingFileURLsOnly: true]
        guard let urls = board.readObjects(forClasses: [NSURL.self], options: options) as? [URL]
        else { return [] }
        return urls.filter { FileManager.default.fileExists(atPath: $0.path) }
    }

    @MainActor
    static func chooseFiles() -> [URL] {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = true
        panel.resolvesAliases = true
        panel.prompt = String(localized: "Preview")
        panel.title = String(localized: "Choose Files to Preview")
        NSApp.activate()
        guard panel.runModal() == .OK else { return [] }
        return panel.urls
    }

    nonisolated static func listDirectoryPreviewTargets(at directoryURL: URL, limit: Int = 200) -> [URL] {
        let fm = FileManager.default
        guard let items = try? fm.contentsOfDirectory(
            at: directoryURL,
            includingPropertiesForKeys: [.isDirectoryKey, .isHiddenKey],
            options: [.skipsHiddenFiles]
        ) else { return [] }
        return items
            .sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
            .prefix(limit)
            .map { $0 }
    }
}
