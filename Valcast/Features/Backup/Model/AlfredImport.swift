import Foundation

/// The independently importable categories in Alfred's preferences.
struct AlfredImportOptions: OptionSet, Codable, Sendable {
    let rawValue: Int
    static let snippets = AlfredImportOptions(rawValue: 1 << 0)
    static let webSearches = AlfredImportOptions(rawValue: 1 << 1)
    static let appHotkeys = AlfredImportOptions(rawValue: 1 << 2)
    static let all: AlfredImportOptions = [.snippets, .webSearches, .appHotkeys]
}

/// What an `Alfred.alfredpreferences` bundle yields. See docs/features/alfred-import.md.
enum AlfredImport {
    /// Reads only; every fact about the disk arrives through it, so fixtures can stand in.
    struct FileSource: Sendable {
        var contents: @Sendable (URL) -> Data?
        var children: @Sendable (URL) -> [URL]
    }

    /// An app hotkey still in Alfred's terms: a virtual key code and Cocoa modifier flags.
    struct AppHotkey: Sendable, Hashable {
        var appPath: String
        var keyCode: Int
        var modifierFlags: UInt
    }

    struct Result: Sendable {
        var snippets: [Snippet] = []
        var quicklinks: [Quicklink] = []
        var hotkeys: [AppHotkey] = []

        var isEmpty: Bool { snippets.isEmpty && quicklinks.isEmpty && hotkeys.isEmpty }

        func selecting(_ options: AlfredImportOptions) -> Result {
            Result(
                snippets: options.contains(.snippets) ? snippets : [],
                quicklinks: options.contains(.webSearches) ? quicklinks : [],
                hotkeys: options.contains(.appHotkeys) ? hotkeys : [])
        }
    }

    static let bundleExtension = "alfredpreferences"
    static let commandFlag: UInt = 1 << 20
    static let optionFlag: UInt = 1 << 19
    static let controlFlag: UInt = 1 << 18
    static let shiftFlag: UInt = 1 << 17
    private static let chordFlags = commandFlag | optionFlag | controlFlag

    // MARK: - Locating

    /// `prefs.json` names the bundle in use (it moves with a sync folder); else the default spot.
    static func preferencesBundle(home: URL, source: FileSource) -> URL? {
        let alfred = home.appending(path: "Library/Application Support/Alfred")
        var candidates: [URL] = []
        if let data = source.contents(alfred.appending(path: "prefs.json")),
            let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any]
        {
            if let current = json["current"] as? String, !current.isEmpty {
                candidates.append(URL(fileURLWithPath: expandingTilde(current, home: home)))
            }
            let folders = (json["syncfolders"] as? [String: String] ?? [:])
                .sorted { $0.key > $1.key }.map(\.value)
            for folder in folders + [json["syncfolder"] as? String].compactMap({ $0 }) {
                candidates.append(
                    URL(fileURLWithPath: expandingTilde(folder, home: home))
                        .appending(path: "Alfred.\(bundleExtension)"))
            }
        }
        candidates.append(alfred.appending(path: "Alfred.\(bundleExtension)"))
        return candidates.first { isPreferencesBundle($0, source: source) }
    }

    static func isPreferencesBundle(_ url: URL, source: FileSource) -> Bool {
        guard url.pathExtension == bundleExtension else { return false }
        return !source.children(url).isEmpty
    }

    // MARK: - Parsing

    static func parse(bundle: URL, source: FileSource, now: Date) -> Result {
        Result(
            snippets: snippets(in: bundle, source: source),
            quicklinks: webSearches(in: bundle, source: source, now: now),
            hotkeys: appHotkeys(in: bundle, source: source))
    }

    /// `snippets/<collection>/*.json`; a collection's `info.plist` adds its keyword affixes.
    static func snippets(in bundle: URL, source: FileSource) -> [Snippet] {
        let root = bundle.appending(path: "snippets")
        var result: [Snippet] = []
        for collection in sortedByName(source.children(root)) {
            let info = plist(collection.appending(path: "info.plist"), source: source) ?? [:]
            let prefix = info["snippetkeywordprefix"] as? String ?? ""
            let suffix = info["snippetkeywordsuffix"] as? String ?? ""
            for file in sortedByName(source.children(collection)) where file.pathExtension == "json" {
                guard let data = source.contents(file),
                    let json = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
                    let entry = json["alfredsnippet"] as? [String: Any],
                    let text = entry["snippet"] as? String
                else { continue }
                let keyword = trimmed(entry["keyword"])
                let name = trimmed(entry["name"]) ?? keyword ?? String(text.prefix(40))
                guard !name.isEmpty else { continue }
                // Alfred's "don't auto-expand" has no equivalent; a keyword here always expands.
                let expands = (entry["dontautoexpand"] as? Bool) != true
                result.append(
                    Snippet(
                        name: name, text: rewrittenSnippet(text),
                        keyword: expands ? keyword.map { prefix + $0 + suffix } : nil))
            }
        }
        return result
    }

    /// Custom web searches only; Alfred's built-in ones are its own and stay there.
    static func webSearches(in bundle: URL, source: FileSource, now: Date) -> [Quicklink] {
        let file = bundle.appending(path: "preferences/features/websearch/prefs.plist")
        guard let sites = plist(file, source: source)?["customSites"] as? [String: Any] else { return [] }
        return sites.sorted { $0.key < $1.key }.compactMap { _, value in
            guard let site = value as? [String: Any],
                (site["enabled"] as? Bool) != false,
                let url = trimmed(site["url"])
            else { return nil }
            let keyword = trimmed(site["keyword"])
            guard let name = displayName(site["text"]) ?? keyword else { return nil }
            return Quicklink(
                name: name, link: RaycastQuicklinkImport.rewrittenLink(url), createdAt: now)
        }
    }

    /// A hotkey trigger wired straight to a Launch Apps action on one app; anything else is a workflow.
    static func appHotkeys(in bundle: URL, source: FileSource) -> [AppHotkey] {
        var result: [AppHotkey] = []
        for workflow in sortedByName(source.children(bundle.appending(path: "workflows"))) {
            guard let info = plist(workflow.appending(path: "info.plist"), source: source),
                (info["disabled"] as? Bool) != true,
                let objects = info["objects"] as? [[String: Any]]
            else { continue }
            let byUID = Dictionary(
                objects.compactMap { object in (object["uid"] as? String).map { ($0, object) } },
                uniquingKeysWith: { first, _ in first })
            let connections = info["connections"] as? [String: [[String: Any]]] ?? [:]
            for trigger in objects where trigger["type"] as? String == "alfred.workflow.trigger.hotkey" {
                guard (trigger["disabled"] as? Bool) != true,
                    let uid = trigger["uid"] as? String,
                    let config = trigger["config"] as? [String: Any],
                    let hotkey = hotkey(config),
                    let targets = connections[uid], targets.count == 1,
                    let target = (targets[0]["destinationuid"] as? String).flatMap({ byUID[$0] }),
                    target["type"] as? String == "alfred.workflow.action.launchfiles",
                    let paths = (target["config"] as? [String: Any])?["paths"] as? [String],
                    paths.count == 1, paths[0].hasSuffix(".app")
                else { continue }
                result.append(
                    AppHotkey(appPath: paths[0], keyCode: hotkey.keyCode, modifierFlags: hotkey.flags))
            }
        }
        return result
    }

    /// Only a plain pressed chord: a double-tap or release trigger has no `.combo` counterpart.
    private static func hotkey(_ config: [String: Any]) -> (keyCode: Int, flags: UInt)? {
        guard let keyCode = integer(config["hotkey"]), keyCode >= 0,
            let raw = integer(config["hotmod"]), raw > 0,
            (integer(config["action"]) ?? 0) == 0
        else { return nil }
        let flags = UInt(raw) & (chordFlags | shiftFlag)
        guard flags & chordFlags != 0 else { return nil }
        return (keyCode, flags)
    }

    // MARK: - Placeholders

    /// Alfred's dynamic placeholders, spelled the way the snippet engine reads them.
    static func rewrittenSnippet(_ text: String) -> String {
        var result = ""
        var position = text.startIndex
        while position < text.endIndex,
            let opening = text[position...].firstIndex(of: "{"),
            let closing = text[text.index(after: opening)...].firstIndex(of: "}")
        {
            result += text[position..<opening]
            result += rewrittenToken(String(text[text.index(after: opening)..<closing]))
            position = text.index(after: closing)
        }
        result += text[position...]
        return result
    }

    private static func rewrittenToken(_ body: String) -> String {
        let parts = body.split(separator: ":", maxSplits: 1).map(String.init)
        guard parts.count == 2 else { return "{\(body)}" }
        let (name, argument) = (parts[0], parts[1])
        switch name {
        case "clipboard":
            guard let offset = Int(argument), offset > 0 else { return "{\(body)}" }
            return "{clipboard offset=\(offset)}"
        case "date", "time", "datetime":
            // The four named styles are Alfred's locale presets; the engine's default stands in.
            if ["short", "medium", "long", "full"].contains(argument) { return "{\(name)}" }
            guard !argument.contains("\"") else { return "{\(body)}" }
            return "{\(name) format=\"\(argument)\"}"
        default:
            return "{\(body)}"
        }
    }

    // MARK: - Helpers

    /// A site title often embeds the query ("Search Jira for '{query}'"); the name drops it.
    private static func displayName(_ value: Any?) -> String? {
        guard var text = trimmed(value) else { return nil }
        for token in ["'{query}'", "\"{query}\"", "‘{query}’", "“{query}”", "{query}"] {
            text = text.replacingOccurrences(of: token, with: "")
        }
        text = text.trimmingCharacters(in: .whitespacesAndNewlines.union(.punctuationCharacters))
        for suffix in [" for", " on"] where text.lowercased().hasSuffix(suffix) {
            text = String(text.dropLast(suffix.count))
        }
        return text.isEmpty ? nil : text
    }

    private static func plist(_ url: URL, source: FileSource) -> [String: Any]? {
        guard let data = source.contents(url) else { return nil }
        return try? PropertyListSerialization.propertyList(from: data, format: nil) as? [String: Any]
    }

    private static func integer(_ value: Any?) -> Int? {
        if let number = value as? Int { return number }
        if let string = value as? String { return Int(string) }
        return nil
    }

    private static func trimmed(_ value: Any?) -> String? {
        guard let string = value as? String else { return nil }
        let trimmed = string.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? nil : trimmed
    }

    private static func sortedByName(_ urls: [URL]) -> [URL] {
        urls.sorted { $0.lastPathComponent.localizedStandardCompare($1.lastPathComponent) == .orderedAscending }
    }

    private static func expandingTilde(_ path: String, home: URL) -> String {
        guard path.hasPrefix("~") else { return path }
        return home.path + path.dropFirst()
    }
}
