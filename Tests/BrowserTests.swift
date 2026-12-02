import Foundation
import SQLite3

@main
@MainActor
struct BrowserTests {
    static var failures = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static let now = Date(timeIntervalSinceReferenceDate: 800_000_000)

    static func main() {
        browserChoice()
        tabScripts()
        tabItems()
        tabRemoval()
        chromiumBookmarks()
        safariBookmarks()
        profiles()
        chromiumHistory()
        safariHistory()
        unreadableHistory()
        ranking()
        habit()
        merging()
        rows()

        print(failures == 0 ? "Browser tests passed" : "\(failures) browser tests failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func page(
        _ title: String, _ url: String, browser: BrowserApp = .chrome,
        kind: BrowserItem.Kind = .bookmark(folder: "")
    ) -> BrowserItem {
        BrowserItem(browser: browser, profile: nil, title: title, url: url, kind: kind)
    }

    static func visit(_ title: String, _ url: String, visits: Int, daysAgo: Double) -> BrowserItem {
        page(
            title, url,
            kind: .history(visitCount: visits, lastVisit: now.addingTimeInterval(-daysAgo * 86_400)))
    }

    static func browserChoice() {
        expect(
            BrowserApp.decode(["vivaldi", "nope", "safari", "safari"]) == [.safari, .vivaldi],
            "unknown values drop and the order is the catalog's, once each")
        expect(BrowserApp.with(bundleID: "com.google.Chrome") == .chrome, "a bundle id finds its browser")
        expect(BrowserApp.with(bundleID: "com.example.nope") == nil, "an unknown bundle id finds nothing")
        expect(!BrowserApp.orion.readsBookmarks && !BrowserApp.orion.readsHistory, "Orion is tabs only")
        expect(BrowserApp.safari.needsFullDiskAccess, "Safari's library sits behind Full Disk Access")
        expect(!BrowserApp.chrome.needsFullDiskAccess, "Chromium's library is readable as is")
    }

    static func tabScripts() {
        let location = BrowserItem.TabLocation(windowID: "42", tabIndex: 3, isActive: false)
        for browser in BrowserApp.allCases {
            for script in [
                BrowserTabScript.listing(browser),
                BrowserTabScript.activation(browser, location: location),
                BrowserTabScript.closing(browser, location: location)
            ] {
                expect(
                    script.contains("if application id \"\(browser.bundleID)\" is running"),
                    "\(browser) scripts never launch the browser")
            }
        }
        expect(
            BrowserTabScript.activation(.safari, location: location)
                .contains("set current tab of w to tab 3 of w"),
            "Safari switches through current tab")
        expect(
            BrowserTabScript.activation(.chrome, location: location)
                .contains("set active tab index of w to 3"),
            "Chromium switches through the active tab index")
        expect(
            BrowserTabScript.closing(.brave, location: location).contains("close tab 3 of window id 42"),
            "closing names the tab by window and index")
        expect(BrowserTabScript.windowReference("7") == "window id 7", "integer ids stay bare")
        expect(
            BrowserTabScript.windowReference(#"a"b\c"#) == #"window id "a\"b\\c""#,
            "a text id is quoted and escaped, so it cannot end the literal early")
    }

    static func tabItems() {
        let items = BrowserTabScript.items(
            .chrome,
            windows: [
                .init(windowID: "1", titles: ["A", "B"], urls: ["https://a.com", "https://b.com"], activeIndex: 2),
                .init(windowID: "2", titles: ["C"], urls: ["https://c.com"], activeIndex: nil)
            ])
        expect(items.map(\.title) == ["A", "B", "C"], "tabs list in window, then tab order")
        expect(items.map { $0.tabLocation?.tabIndex } == [1, 2, 1], "tab indexes are 1-based per window")
        expect(items.map { $0.tabLocation?.isActive } == [false, true, false], "the active tab is marked")
        expect(Set(items.map(\.id)).count == 3, "every tab has its own id")
        let mismatched = BrowserTabScript.items(
            .chrome, windows: [.init(windowID: "1", titles: ["A"], urls: [], activeIndex: nil)])
        expect(mismatched.isEmpty, "a title with no address is dropped")
    }

    static func tabRemoval() {
        let items = BrowserTabScript.items(
            .chrome,
            windows: [
                .init(
                    windowID: "1", titles: ["A", "B", "C"],
                    urls: ["https://a.com", "https://b.com", "https://c.com"], activeIndex: 1),
                .init(windowID: "2", titles: ["D", "E"], urls: ["https://d.com", "https://e.com"], activeIndex: 1)
            ])
        let left = BrowserTabScript.removing(items[1], from: items)
        expect(left.map(\.title) == ["A", "C", "D", "E"], "the closed tab leaves")
        expect(
            left.map { $0.tabLocation?.tabIndex } == [1, 2, 1, 2],
            "later tabs of the same window shift down; other windows keep theirs")
        let other = page("Z", "https://z.com", browser: .safari, kind: .tab(.init(windowID: "1", tabIndex: 3, isActive: false)))
        expect(
            BrowserTabScript.removing(items[0], from: [other]) == [other],
            "another browser's window of the same id is untouched")
    }

    static func chromiumBookmarks() {
        let json = """
            {"roots": {
              "bookmark_bar": {"name": "Bookmarks bar", "type": "folder", "children": [
                {"type": "url", "name": "Swift", "url": "https://swift.org/"},
                {"type": "url", "name": "Bookmarklet", "url": "javascript:alert(1)"},
                {"type": "folder", "name": "Work", "children": [
                  {"type": "url", "name": "Tracker", "url": "https://tracker.example.com"}
                ]}
              ]},
              "other": {"name": "Other bookmarks", "type": "folder", "children": [
                {"type": "url", "name": "Notes", "url": "http://notes.example.com"}
              ]},
              "synced": {"name": "Mobile bookmarks", "type": "folder", "children": []}
            }}
            """
        let items = BrowserBookmarkParser.chromium(Data(json.utf8), browser: .brave, profile: "Work")
        expect(items.map(\.title) == ["Swift", "Tracker", "Notes"], "web bookmarks list in bar-first order")
        expect(
            items.map { item -> String in
                if case .bookmark(let folder) = item.kind { return folder }
                return "?"
            } == ["Bookmarks bar", "Bookmarks bar › Work", "Other bookmarks"],
            "folders join into a path")
        expect(items.allSatisfy { $0.browser == .brave && $0.profile == "Work" }, "rows carry their source")
        expect(BrowserBookmarkParser.chromium(Data("nope".utf8), browser: .chrome, profile: nil).isEmpty,
            "a corrupt file reads as nothing")
    }

    static func safariBookmarks() {
        let plist: [String: Any] = [
            "WebBookmarkType": "WebBookmarkTypeList",
            "Children": [
                [
                    "WebBookmarkType": "WebBookmarkTypeList", "Title": "BookmarksBar",
                    "Children": [
                        [
                            "WebBookmarkType": "WebBookmarkTypeLeaf", "URLString": "https://apple.com",
                            "URIDictionary": ["title": "Apple"]
                        ]
                    ]
                ],
                [
                    "WebBookmarkType": "WebBookmarkTypeList", "Title": "Recipes",
                    "Children": [
                        [
                            "WebBookmarkType": "WebBookmarkTypeLeaf", "URLString": "https://food.example.com",
                            "URIDictionary": ["title": "Soup"]
                        ],
                        ["WebBookmarkType": "WebBookmarkTypeProxy", "Title": "History"]
                    ]
                ]
            ]
        ]
        let data =
            (try? PropertyListSerialization.data(fromPropertyList: plist, format: .binary, options: 0)) ?? Data()
        let items = BrowserBookmarkParser.safari(data)
        expect(items.map(\.title) == ["Apple", "Soup"], "Safari leaves read, proxies skip")
        expect(
            items.map { item -> String in
                if case .bookmark(let folder) = item.kind { return folder }
                return "?"
            } == [BrowserBookmarkParser.safariFolderTitle("BookmarksBar"), "Recipes"],
            "Safari's built-in lists read by their shown name")
        expect(items.allSatisfy { $0.browser == .safari }, "Safari rows are Safari's")
    }

    static func profiles() {
        let state = """
            {"profile": {"info_cache": {"Default": {"name": "Personal"}, "Profile 2": {"name": "Work"}}}}
            """
        let found = ChromiumProfiles.profiles(
            directories: ["Profile 10", "System Profile", "Guest Profile", "Profile 2", "Default", "Crashpad"],
            localState: Data(state.utf8))
        expect(found.map(\.directory) == ["Default", "Profile 2", "Profile 10"], "profiles sort Default first")
        expect(found.map(\.name) == ["Personal", "Work", nil], "Local State names the profiles it knows")
        expect(ChromiumProfiles.label(for: found[2], among: found) == "Profile 10", "unnamed falls back")
        expect(ChromiumProfiles.label(for: found[0], among: [found[0]]) == nil, "one profile needs no label")
        expect(ChromiumProfiles.profiles(directories: ["Default"], localState: nil).count == 1, "no Local State")
    }

    static func database(_ statements: [String]) -> URL {
        let url = FileManager.default.temporaryDirectory
            .appendingPathComponent("BrowserTests-\(UUID().uuidString).db")
        var db: OpaquePointer?
        sqlite3_open(url.path, &db)
        for statement in statements { sqlite3_exec(db, statement, nil, nil, nil) }
        sqlite3_close(db)
        return url
    }

    static func chromiumHistory() {
        let microseconds = { (date: Date) in
            Int64(date.timeIntervalSince1970 * 1_000_000) + BrowserHistoryReader.chromiumEpochOffset
        }
        let recent = microseconds(now), older = microseconds(now.addingTimeInterval(-86_400))
        let url = database([
            """
            CREATE TABLE urls (id INTEGER PRIMARY KEY, url TEXT, title TEXT, visit_count INTEGER,
            typed_count INTEGER, last_visit_time INTEGER, hidden INTEGER)
            """,
            "INSERT INTO urls VALUES (1, 'https://old.example.com', 'Old', 3, 0, \(older), 0)",
            "INSERT INTO urls VALUES (2, 'https://new.example.com', 'New', 9, 0, \(recent), 0)",
            "INSERT INTO urls VALUES (3, 'https://hidden.example.com', 'Hidden', 1, 0, \(recent), 1)",
            "INSERT INTO urls VALUES (4, 'chrome://settings', 'Settings', 1, 0, \(recent), 0)",
            "INSERT INTO urls VALUES (5, 'https://never.example.com', 'Never', 1, 0, 0, 0)"
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let items = BrowserHistoryReader.read(url, schema: .chromium, browser: .chrome, profile: nil) ?? []
        expect(items.map(\.title) == ["New", "Old"], "visible web pages read newest first")
        if case .history(let visits, let last) = items.first?.kind {
            expect(visits == 9, "the visit count reads")
            expect(abs(last.timeIntervalSince(now)) < 1, "Chromium's 1601 microseconds convert")
        } else {
            expect(false, "a history row is a history item")
        }
        let capped = BrowserHistoryReader.read(url, schema: .chromium, browser: .chrome, profile: nil, limit: 1)
        expect(capped?.count == 1, "the cap bounds the read")
    }

    static func safariHistory() {
        let recent = now.timeIntervalSinceReferenceDate, older = recent - 3_600.5
        let url = database([
            "CREATE TABLE history_items (id INTEGER PRIMARY KEY, url TEXT, visit_count INTEGER)",
            "CREATE TABLE history_visits (id INTEGER PRIMARY KEY, history_item INTEGER, visit_time REAL, title TEXT)",
            "INSERT INTO history_items VALUES (1, 'https://a.example.com', 2)",
            "INSERT INTO history_items VALUES (2, 'https://b.example.com', 1)",
            "INSERT INTO history_visits VALUES (1, 1, \(older), 'A')",
            "INSERT INTO history_visits VALUES (2, 2, \(recent - 7_200), 'B')",
            "INSERT INTO history_visits VALUES (3, 1, \(recent), 'A')"
        ])
        defer { try? FileManager.default.removeItem(at: url) }
        let items = BrowserHistoryReader.read(url, schema: .safari, browser: .safari, profile: nil) ?? []
        expect(items.map(\.title) == ["A", "B"], "one row per page, ordered by its latest visit")
        if case .history(let visits, let last) = items.first?.kind {
            expect(visits == 2, "Safari's visit count reads")
            expect(abs(last.timeIntervalSince(now)) < 1, "Safari's 2001 seconds convert")
        } else {
            expect(false, "a Safari history row is a history item")
        }
    }

    static func unreadableHistory() {
        let missing = FileManager.default.temporaryDirectory.appendingPathComponent("nope-\(UUID()).db")
        expect(
            BrowserHistoryReader.read(missing, schema: .chromium, browser: .chrome, profile: nil) == nil,
            "a missing file reads as nil")
        let wrong = database(["CREATE TABLE other (x INTEGER)"])
        defer { try? FileManager.default.removeItem(at: wrong) }
        expect(
            BrowserHistoryReader.read(wrong, schema: .safari, browser: .safari, profile: nil) == nil,
            "an unexpected schema reads as nil")
    }

    static func ranking() {
        let items = [
            page("Swift Forums", "https://forums.swift.org"),
            page("Unrelated", "https://example.com"),
            page("Swift", "https://swift.org")
        ]
        expect(BrowserQuery.rank(items, for: "", now: now) == items, "an empty query keeps the order")
        expect(
            BrowserQuery.rank(items, for: "swift", now: now).map(\.title) == ["Swift", "Swift Forums"],
            "an exact title beats a prefix, and non-matches drop")
        expect(
            BrowserQuery.rank(items, for: "forums.swift", now: now).first?.title == "Swift Forums",
            "the address is searched too")
        let many = (0..<300).map { page("Page \($0)", "https://p\($0).example.com") }
        expect(BrowserQuery.rank(many, for: "page", now: now).count == BrowserQuery.resultLimit, "results cap")
        let habits = [
            visit("Docs Rarely", "https://rare.example.com", visits: 1, daysAgo: 90),
            visit("Docs Often", "https://often.example.com", visits: 200, daysAgo: 0)
        ]
        expect(
            BrowserQuery.rank(habits, for: "docs", now: now).first?.title == "Docs Often",
            "among equal matches, the page used often and lately leads")
    }

    static func habit() {
        let fresh = visit("A", "https://a.com", visits: 1_000_000, daysAgo: 0)
        expect(BrowserQuery.habit(fresh, now: now) <= BrowserQuery.habitCeiling, "habit never passes the ceiling")
        expect(
            BrowserQuery.habit(visit("A", "https://a.com", visits: 5, daysAgo: 0), now: now)
                > BrowserQuery.habit(visit("A", "https://a.com", visits: 5, daysAgo: 30), now: now),
            "recency decays")
        expect(
            BrowserQuery.habit(visit("A", "https://a.com", visits: 50, daysAgo: 5), now: now)
                > BrowserQuery.habit(visit("A", "https://a.com", visits: 2, daysAgo: 5), now: now),
            "more visits score higher")
        expect(BrowserQuery.habit(page("A", "https://a.com"), now: now) == 0, "only history carries habit")
        let future = visit("A", "https://a.com", visits: 1, daysAgo: -3)
        expect(BrowserQuery.habit(future, now: now) <= BrowserQuery.habitCeiling, "a clock skew can't overflow")
    }

    static func merging() {
        let a = visit("A", "https://a.com", visits: 1, daysAgo: 3)
        let b = visit("B", "https://b.com", visits: 1, daysAgo: 1)
        let c = visit("C", "https://c.com", visits: 1, daysAgo: 2)
        expect(BrowserQuery.mergedHistory([[a, c], [b]]).map(\.title) == ["B", "C", "A"], "newest first")
        expect(BrowserQuery.deduplicated([a, b, a]).map(\.title) == ["A", "B"], "the first copy wins")
    }

    static func rows() {
        let notices = [
            BrowserNotice(browser: .chrome, reason: .automationDenied),
            BrowserNotice(browser: .safari, reason: .fullDiskAccessRequired)
        ]
        let item = page("A", "https://a.com")
        let rows = BrowserRow.rows(notices: notices, items: [item])
        expect(rows.count == 3 && rows.last?.item == item, "notices lead the pages")
        expect(rows.first?.id == "notice|fullDiskAccess|safari", "notices sort by browser")
        expect(Set(rows.map(\.id)).count == 3, "row ids are unique")
        expect(item.displayURL == "a.com", "the scheme and trailing slash drop from the shown address")
        expect(page("  ", "https://www.b.com/").displayTitle == "b.com", "an untitled page shows its address")
    }
}
