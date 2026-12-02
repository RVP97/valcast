import Foundation

@main
struct AlfredImportTests {
    nonisolated(unsafe) static var failures = 0
    nonisolated(unsafe) static var passes = 0

    static let home = URL(fileURLWithPath: "/Users/alfred-harness")
    static let synced = URL(fileURLWithPath: "/Users/alfred-harness/Dropbox/Alfred.alfredpreferences")
    static let now = Date(timeIntervalSince1970: 1_800_000_000)

    static func main() {
        locatesTheSyncedBundle()
        fallsBackToTheDefaultBundle()
        rejectsAFolderThatIsNotPreferences()
        parsesSnippetsWithCollectionAffixes()
        rewritesSnippetPlaceholders()
        parsesCustomWebSearches()
        mapsOnlyPlainAppHotkeys()
        selectingTrimsCategories()

        print("\(passes)/\(passes + failures) passed")
        if failures > 0 { exit(1) }
    }

    // MARK: - Locating

    static func locatesTheSyncedBundle() {
        let source = fixture()
        let found = AlfredImport.preferencesBundle(home: home, source: source)
        expect(found?.path == synced.path, "prefs.json's current bundle wins")
    }

    static func fallsBackToTheDefaultBundle() {
        let local = home.appending(path: "Library/Application Support/Alfred/Alfred.alfredpreferences")
        let source = FakeDisk([local.appending(path: "snippets/x/info.plist").path: Data()]).source
        expect(
            AlfredImport.preferencesBundle(home: home, source: source)?.path == local.path,
            "no prefs.json means the default location")
        expect(
            AlfredImport.preferencesBundle(home: home, source: FakeDisk([:]).source) == nil,
            "no Alfred at all finds nothing")
    }

    static func rejectsAFolderThatIsNotPreferences() {
        let source = fixture()
        expect(
            !AlfredImport.isPreferencesBundle(home.appending(path: "Dropbox"), source: source),
            "a folder without the extension is not a bundle")
        expect(AlfredImport.isPreferencesBundle(synced, source: source), "the synced bundle is one")
    }

    // MARK: - Snippets

    static func parsesSnippetsWithCollectionAffixes() {
        let snippets = AlfredImport.snippets(in: synced, source: fixture())
        expect(snippets.map(\.name) == ["Address", "Sign-off", "Untitled"], "collections in order, bad file skipped")
        expect(snippets.first?.keyword == "::addr;", "prefix and suffix wrap the keyword")
        expect(snippets.first?.text == "1 Infinite Loop", "text is kept")
        expect(snippets[1].keyword == nil, "a don't-auto-expand snippet keeps no keyword")
        expect(snippets[2].keyword == "zz", "an affix-free collection keeps the bare keyword")
    }

    static func rewritesSnippetPlaceholders() {
        let cases: [(String, String)] = [
            ("{clipboard}", "{clipboard}"),
            ("{clipboard:2}", "{clipboard offset=2}"),
            ("{date:short} {time:long}", "{date} {time}"),
            ("{date:yyyy-MM-dd}", "{date format=\"yyyy-MM-dd\"}"),
            ("Hi {cursor}!", "Hi {cursor}!"),
            ("{snippet:sig}", "{snippet:sig}"),
            ("{random:a,b}", "{random:a,b}"),
            ("unbalanced {", "unbalanced {")
        ]
        for (input, expected) in cases {
            expect(AlfredImport.rewrittenSnippet(input) == expected, "rewrites \(input)")
        }
    }

    // MARK: - Web searches

    static func parsesCustomWebSearches() {
        let links = AlfredImport.webSearches(in: synced, source: fixture(), now: now)
        expect(links.count == 2, "a disabled site is skipped")
        expect(links.first?.name == "Search Jira", "the query is dropped from the title")
        expect(links.first?.link == "https://jira.example.com/search?q={argument}", "{query} → {argument}")
        expect(links.last?.name == "wiki", "a missing title falls back to the keyword")
        expect(links.allSatisfy { $0.createdAt == now }, "the injected clock stamps them")
    }

    // MARK: - Hotkeys

    static func mapsOnlyPlainAppHotkeys() {
        let hotkeys = AlfredImport.appHotkeys(in: synced, source: fixture())
        expect(hotkeys.count == 1, "only the hotkey wired to one app maps")
        expect(hotkeys.first?.appPath == "/Applications/Safari.app", "the launched app is kept")
        expect(hotkeys.first?.keyCode == 1, "the virtual key code is kept")
        let flags = AlfredImport.commandFlag | AlfredImport.optionFlag
        expect(hotkeys.first?.modifierFlags == flags, "Cocoa modifier flags are kept, extras masked")
    }

    static func selectingTrimsCategories() {
        let result = AlfredImport.parse(bundle: synced, source: fixture(), now: now)
        expect(!result.isEmpty, "the fixture yields something")
        let snippetsOnly = result.selecting(.snippets)
        expect(
            snippetsOnly.quicklinks.isEmpty && snippetsOnly.hotkeys.isEmpty && !snippetsOnly.snippets.isEmpty,
            "selecting keeps only the chosen category")
        expect(result.selecting([]).isEmpty, "selecting nothing keeps nothing")
    }

    // MARK: - Fixture

    static func fixture() -> AlfredImport.FileSource {
        let support = home.appending(path: "Library/Application Support/Alfred")
        var files: [String: Data] = [:]
        files[support.appending(path: "prefs.json").path] = json([
            "current": "~/Dropbox/Alfred.alfredpreferences", "syncfolders": ["5": "~/Dropbox"]
        ])
        let snippets = synced.appending(path: "snippets")
        files[snippets.appending(path: "Personal/info.plist").path] = plist([
            "snippetkeywordprefix": "::", "snippetkeywordsuffix": ";"
        ])
        files[snippets.appending(path: "Personal/Address [A1].json").path] = json([
            "alfredsnippet": ["snippet": "1 Infinite Loop", "name": "Address", "keyword": "addr", "uid": "A1"]
        ])
        files[snippets.appending(path: "Personal/Sign-off [A2].json").path] = json([
            "alfredsnippet": ["snippet": "Cheers", "name": "Sign-off", "keyword": "bye", "dontautoexpand": true]
        ])
        files[snippets.appending(path: "Personal/broken.json").path] = Data("{".utf8)
        files[snippets.appending(path: "Work/[B1].json").path] = json([
            "alfredsnippet": ["snippet": "Untitled", "keyword": "zz", "name": "Untitled"]
        ])
        files[synced.appending(path: "preferences/features/websearch/prefs.plist").path] = plist([
            "customSites": [
                "1-AAA": [
                    "enabled": true, "keyword": "jira", "text": "Search Jira for '{query}'",
                    "url": "https://jira.example.com/search?q={query}"
                ],
                "2-BBB": ["enabled": false, "keyword": "off", "text": "Off", "url": "https://off.example/{query}"],
                "3-CCC": ["keyword": "wiki", "url": "https://wiki.example/{query}"]
            ]
        ])
        let workflow = synced.appending(path: "workflows/user.workflow.ONE/info.plist")
        files[workflow.path] = plist([
            "objects": [
                hotkey(uid: "T1", key: 1, mods: 1_572_864 | 256),
                launch(uid: "L1", paths: ["/Applications/Safari.app"]),
                hotkey(uid: "T2", key: 2, mods: 1_048_576),
                launch(uid: "L2", paths: ["/Applications/Mail.app", "/Applications/Notes.app"]),
                hotkey(uid: "T3", key: 3, mods: 131_072),
                launch(uid: "L3", paths: ["/Applications/Maps.app"]),
                hotkey(uid: "T4", key: 4, mods: 1_048_576, action: 1),
                launch(uid: "L4", paths: ["/Applications/Music.app"])
            ],
            "connections": [
                "T1": [["destinationuid": "L1"]], "T2": [["destinationuid": "L2"]],
                "T3": [["destinationuid": "L3"]], "T4": [["destinationuid": "L4"]]
            ]
        ])
        files[synced.appending(path: "workflows/user.workflow.OFF/info.plist").path] = plist([
            "disabled": true,
            "objects": [hotkey(uid: "X", key: 9, mods: 1_048_576), launch(uid: "Y", paths: ["/Applications/X.app"])],
            "connections": ["X": [["destinationuid": "Y"]]]
        ])
        return FakeDisk(files).source
    }

    static func hotkey(uid: String, key: Int, mods: Int, action: Int = 0) -> [String: Any] {
        [
            "uid": uid, "type": "alfred.workflow.trigger.hotkey",
            "config": ["hotkey": key, "hotmod": mods, "action": action, "hotstring": "x"]
        ]
    }

    static func launch(uid: String, paths: [String]) -> [String: Any] {
        ["uid": uid, "type": "alfred.workflow.action.launchfiles", "config": ["paths": paths]]
    }

    static func json(_ object: Any) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data()
    }

    static func plist(_ object: Any) -> Data {
        (try? PropertyListSerialization.data(fromPropertyList: object, format: .xml, options: 0)) ?? Data()
    }

    static func expect(_ condition: Bool, _ label: String) {
        if condition {
            passes += 1
        } else {
            failures += 1
            print("FAIL  \(label)")
        }
    }
}

/// Files by absolute path; a directory is any prefix of a stored path.
struct FakeDisk {
    let files: [String: Data]

    init(_ files: [String: Data]) {
        self.files = files
    }

    var source: AlfredImport.FileSource {
        let files = files
        return AlfredImport.FileSource(
            contents: { files[$0.path] },
            children: { directory in
                let prefix = directory.path + "/"
                let names = Set(
                    files.keys.filter { $0.hasPrefix(prefix) }
                        .compactMap { $0.dropFirst(prefix.count).split(separator: "/").first.map(String.init) })
                return names.map { directory.appending(path: $0) }
            })
    }
}
