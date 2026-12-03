import AppKit
import Foundation

/// Reads every selected file or folder from Finder via Apple Events off the main actor.
enum ShelfFinderReader {
    static func selectedURLs() async -> [URL] {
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
}
