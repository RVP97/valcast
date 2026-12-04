import AppKit
import Foundation
import PDFKit

/// Reads the current Finder selection (when summoned over Finder) and extracts highlighted
/// content-match excerpts for files matched by Spotlight.
enum FinderSelection {
    static func currentFiles(
        homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser
    ) async -> [FileSearchResult] {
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

            let paths = output
                .split(whereSeparator: \.isNewline)
                .map { String($0).trimmingCharacters(in: .whitespacesAndNewlines) }
                .filter { !$0.isEmpty }

            var results: [FileSearchResult] = []
            results.reserveCapacity(min(paths.count, 5))
            for path in paths.prefix(5) {
                var isDir: ObjCBool = false
                guard FileManager.default.fileExists(atPath: path, isDirectory: &isDir) else {
                    continue
                }
                let url = URL(fileURLWithPath: path)
                results.append(
                    FileSearchResult(
                        url: url, isDirectory: isDir.boolValue, homeDirectory: homeDirectory))
            }
            return results
        }.value
    }
}

struct ContentMatchSnippet: Equatable, Sendable {
    let locationLabel: String?
    let text: String
    let matchedToken: String

    private static let readLimit = 256 * 1024

    nonisolated static func extract(from url: URL, query rawQuery: String) -> Self? {
        let tokens = rawQuery
            .trimmingCharacters(in: .whitespacesAndNewlines)
            .split(whereSeparator: \.isWhitespace)
            .map(String.init)
            .filter { $0.count >= 2 }
        guard !tokens.isEmpty else { return nil }

        if url.pathExtension.lowercased() == "pdf" {
            return extractFromPDF(url: url, tokens: tokens)
        }
        return extractFromTextFile(url: url, tokens: tokens)
    }

    private nonisolated static func extractFromPDF(url: URL, tokens: [String]) -> Self? {
        guard let doc = PDFDocument(url: url) else { return nil }
        for token in tokens {
            let matches = doc.findString(token, withOptions: .caseInsensitive)
            guard let first = matches.first,
                  let page = first.pages.first,
                  let pageText = page.string
            else { continue }
            let pageIndex = doc.index(for: page) + 1
            if let excerpt = excerpt(in: pageText, matching: token) {
                return Self(
                    locationLabel: String(localized: "Page \(pageIndex)"),
                    text: excerpt,
                    matchedToken: token)
            }
        }
        return nil
    }

    private nonisolated static func extractFromTextFile(url: URL, tokens: [String]) -> Self? {
        guard let handle = try? FileHandle(forReadingFrom: url) else { return nil }
        defer { try? handle.close() }
        guard let data = try? handle.read(upToCount: readLimit),
              !data.isEmpty,
              !data.contains(0),
              let content = String(data: data, encoding: .utf8)
                  ?? String(data: data, encoding: .isoLatin1)
        else { return nil }

        let lines = content.components(separatedBy: .newlines)
        for (lineIndex, line) in lines.enumerated() {
            for token in tokens where line.localizedCaseInsensitiveContains(token) {
                let start = max(0, lineIndex - 1)
                let end = min(lines.count - 1, lineIndex + 1)
                let block = lines[start...end]
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                    .joined(separator: "\n")
                let trimmed = block.count > 260 ? String(block.prefix(260)) + "…" : block
                return Self(
                    locationLabel: String(localized: "Line \(lineIndex + 1)"),
                    text: trimmed,
                    matchedToken: token)
            }
        }
        return nil
    }

    private nonisolated static func excerpt(in text: String, matching token: String) -> String? {
        guard let range = text.range(of: token, options: .caseInsensitive) else { return nil }
        let start = text.index(range.lowerBound, offsetBy: -70, limitedBy: text.startIndex) ?? text.startIndex
        let end = text.index(range.upperBound, offsetBy: 120, limitedBy: text.endIndex) ?? text.endIndex
        let raw = text[start..<end]
            .replacingOccurrences(of: "\n", with: " ")
            .replacingOccurrences(of: "  ", with: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        let prefix = start > text.startIndex ? "…" : ""
        let suffix = end < text.endIndex ? "…" : ""
        return "\(prefix)\(raw)\(suffix)"
    }
}
