import Foundation

@main
@MainActor
struct WindowSwitchTests {
    static var failures = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if !condition() {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func entry(
        _ handle: Int, app: String = "Safari", title: String = "Window",
        minimized: Bool = false, rank: Int = 0
    ) -> WindowSwitchEntry {
        WindowSwitchEntry(
            handle: handle, appName: app, bundleID: "com.example.\(app.lowercased())",
            iconURL: nil, iconStamp: 0, title: title, isMinimized: minimized, appRank: rank)
    }

    static func main() {
        identity()
        displayTitle()
        searchMapping()
        ordering()
        orderingIsTotal()
        switchable()
        ranking()
        rankingLimit()
        gridColumns()
        gridMoves()
        overlayKeys()

        print(failures == 0 ? "Window switch tests passed" : "\(failures) window switch tests failed")
        exit(failures == 0 ? 0 : 1)
    }

    static func identity() {
        expect(entry(7).id == "7", "the id is the handle, which is unique inside one sweep")
    }

    static func displayTitle() {
        expect(entry(0, title: "Notes.md").displayTitle == "Notes.md", "a titled window shows it")
        expect(
            entry(0, app: "Preview", title: "").displayTitle == "Preview",
            "an untitled window reads as its app rather than as a blank row")
        expect(
            entry(0, app: "Preview", title: "   ").displayTitle == "Preview",
            "a whitespace-only title is no title")
    }

    static func searchMapping() {
        let aliases = entry(0, app: "Safari", title: "Inbox").searchFields().aliases
        expect(
            aliases.contains { $0.text == "Inbox" && $0.role == .name },
            "the window title is the name a query matches")
        expect(
            aliases.contains { $0.text == "Safari" && $0.role == .owner },
            "the app rides as owner: every window of one app shares it")
    }

    static func ordering() {
        let sorted = WindowSwitchOrder.sorted([
            entry(0, app: "Mail", rank: 2),
            entry(1, app: "Safari", minimized: true, rank: 0),
            entry(2, app: "Safari", rank: 0),
            entry(3, app: "Safari", rank: 0),
            entry(4, app: "Zed", rank: .max)
        ])
        expect(
            sorted.map(\.handle) == [2, 3, 0, 4, 1],
            "front app first, then by rank, unranked next, minimized last: \(sorted.map(\.handle))")
    }

    static func orderingIsTotal() {
        let entries = (0..<12).map {
            entry($0, app: ["Mail", "Safari", "Zed"][$0 % 3], minimized: $0 % 4 == 0, rank: $0 % 3)
        }
        let once = WindowSwitchOrder.sorted(entries)
        let twice = WindowSwitchOrder.sorted(entries.reversed())
        expect(
            once.map(\.handle) == twice.map(\.handle),
            "the order is total, so a shuffled sweep sorts identically")
        expect(
            once.map(\.handle).sorted() == entries.map(\.handle).sorted(),
            "sorting drops nothing")
        let split = once.firstIndex(where: \.isMinimized) ?? once.count
        expect(
            once[split...].allSatisfy(\.isMinimized),
            "minimized windows form one run at the end, never interleaved")
    }

    static func switchable() {
        expect(
            WindowSwitchPolicy.isSwitchable(
                isStandardWindow: true, isMinimized: false, canMinimize: true),
            "a standard window is offered")
        expect(
            WindowSwitchPolicy.isSwitchable(
                isStandardWindow: true, isMinimized: true, canMinimize: true),
            "a minimized window that still reports its subrole is offered")
        expect(
            WindowSwitchPolicy.isSwitchable(
                isStandardWindow: false, isMinimized: true, canMinimize: true),
            "a minimized window reading AXDialog is offered, which is Finder and Transmission")
        expect(
            !WindowSwitchPolicy.isSwitchable(
                isStandardWindow: false, isMinimized: false, canMinimize: true),
            "a sheet is no window to switch to")
        expect(
            !WindowSwitchPolicy.isSwitchable(
                isStandardWindow: false, isMinimized: true, canMinimize: false),
            "a dialog cannot minimize, so it is never read as a minimized window")
    }

    static func ranking() {
        let entries = [
            entry(0, app: "Mail", title: "Drafts"),
            entry(1, app: "Safari", title: "Inbox"),
            entry(2, app: "Safari", title: "Inbox archive")
        ]
        expect(
            WindowSwitchQuery.rank(entries, for: "").map(\.handle) == [0, 1, 2],
            "an empty query keeps the order it was handed")
        expect(
            WindowSwitchQuery.rank(entries, for: "Inbox").first?.handle == 1,
            "the exact title beats the one that only starts with it")
        expect(
            WindowSwitchQuery.rank(entries, for: "Safari").map(\.handle) == [1, 2],
            "the app name matches every one of its windows, in the order given")
        expect(
            WindowSwitchQuery.rank(entries, for: "zzz").isEmpty,
            "a query nothing matches ranks nothing")
    }

    static func rankingLimit() {
        let entries = (0..<(WindowSwitchQuery.resultLimit + 50)).map {
            entry($0, app: "Safari", title: "Tab \($0)")
        }
        expect(
            WindowSwitchQuery.rank(entries, for: "").count == WindowSwitchQuery.resultLimit,
            "an empty query is capped too, so a huge sweep never builds a huge list")
        expect(
            WindowSwitchQuery.rank(entries, for: "Tab").count == WindowSwitchQuery.resultLimit,
            "the cap holds under a query every row matches")
    }

    static func gridColumns() {
        let fits = WindowSwitchGrid(
            count: 12, availableWidth: 1000, tileWidth: 200, spacing: 10, maxColumns: 6)
        expect(fits.columns == 4, "as many columns as whole tiles fit, spacing included")
        expect(fits.rows == 3, "twelve tiles in fours make three rows")
        let few = WindowSwitchGrid(
            count: 2, availableWidth: 4000, tileWidth: 200, spacing: 10, maxColumns: 6)
        expect(few.columns == 2, "two windows never stretch into empty columns")
        let narrow = WindowSwitchGrid(
            count: 5, availableWidth: 50, tileWidth: 200, spacing: 10, maxColumns: 6)
        expect(narrow.columns == 1, "a display too narrow for one tile still gets a column")
        expect(WindowSwitchGrid(count: 0, columns: 3).rows == 0, "no windows, no rows")
    }

    static func gridMoves() {
        // 0 1 2
        // 3 4 5
        // 6 7
        let grid = WindowSwitchGrid(count: 8, columns: 3)
        expect(grid.index(from: 7, moving: .next) == 0, "next wraps from the last to the first")
        expect(grid.index(from: 0, moving: .previous) == 7, "previous wraps to the last")
        expect(grid.index(from: 2, moving: .right) == 3, "right runs on into the next row")
        expect(grid.index(from: 1, moving: .down) == 4, "down keeps the column")
        expect(grid.index(from: 5, moving: .down) == 7, "a short last row lands on its last tile")
        expect(grid.index(from: 7, moving: .down) == 1, "down from the bottom wraps to the top")
        expect(grid.index(from: 1, moving: .up) == 7, "up from the top wraps to the bottom")
        expect(grid.index(from: 2, moving: .up) == 7, "up into a short row clamps to its end")
        expect(grid.index(from: 40, moving: .next) == 0, "a stale index clamps before it moves")
        expect(
            WindowSwitchGrid(count: 3, columns: 3).index(from: 1, moving: .down) == 1,
            "one row has nowhere to go vertically")
        expect(
            WindowSwitchGrid(count: 0, columns: 3).index(from: 0, moving: .next) == 0,
            "an empty grid stays put")
        let wide = WindowSwitchGrid.aspectFit(CGSize(width: 1600, height: 500), in: CGSize(width: 400, height: 250))
        expect(wide == CGSize(width: 400, height: 125), "a wide window fills the box's width")
        let tall = WindowSwitchGrid.aspectFit(CGSize(width: 500, height: 1000), in: CGSize(width: 400, height: 250))
        expect(tall == CGSize(width: 125, height: 250), "a tall window fills the box's height")
        expect(
            WindowSwitchGrid.aspectFit(.zero, in: CGSize(width: 400, height: 250)) == .zero,
            "a window with no size captures nothing")
    }

    static func overlayKeys() {
        let us = WindowSwitchKeyMap(characters: [0: "a", 12: "q", 13: "w", 6: "z"])
        func command(_ keyCode: Int64, shift: Bool = false, keys: WindowSwitchKeyMap? = nil)
            -> WindowSwitchOverlayKey?
        {
            WindowSwitchOverlayKey.command(keyCode: keyCode, shift: shift, keys: keys ?? us)
        }
        let azerty = WindowSwitchKeyMap(characters: [0: "q", 12: "a", 13: "z", 6: "w"])
        expect(command(0, keys: azerty) == .quitApplication, "AZERTY's Q quits where it prints")
        expect(command(6, keys: azerty) == .closeWindow, "AZERTY's W closes where it prints")
        expect(command(12, keys: azerty) == nil, "AZERTY's A, on US Q's key, passes through")
        let cyrillic = WindowSwitchKeyMap(characters: [12: "й", 13: "ц"])
        expect(
            command(12, keys: cyrillic) == .quitApplication && command(13, keys: cyrillic) == .closeWindow,
            "a layout typing neither letter falls back to the US positions")
        let onQ = WindowSwitchKeyMap(
            characters: [12: "q", 13: "w"], forward: .init(keyCode: 12, shift: false))
        expect(command(12, keys: onQ) == .move(.next), "a chord on Q steps rather than quits")
        expect(command(12, shift: true, keys: onQ) == .move(.previous), "⇧ on that chord steps back")
        expect(command(13, keys: onQ) == .closeWindow, "W still closes beside a chord on Q")
        let onEscape = WindowSwitchKeyMap(
            characters: [:], forward: .init(keyCode: 53, shift: true),
            backward: .init(keyCode: 53, shift: false))
        expect(
            command(53, shift: true, keys: onEscape) == .move(.next),
            "a chord holding ⇧ itself steps forward")
        expect(
            command(53, keys: onEscape) == .move(.previous),
            "the backwards chord on the same key steps back")
        var pointer = WindowSwitchPointerGate(cursor: CGPoint(x: 10, y: 10))
        expect(!pointer.allowsHover(at: CGPoint(x: 10, y: 10)), "a resting pointer never hovers")
        expect(pointer.allowsHover(at: CGPoint(x: 11, y: 10)), "a moved pointer hovers")
        expect(
            !pointer.allowsHover(at: CGPoint(x: 11, y: 10)),
            "a grid scrolled under a still pointer does not hover")
        expect(
            command(48) == .move(.next),
            "Tab steps forward")
        expect(
            command(48, shift: true) == .move(.previous),
            "Shift-Tab steps back")
        expect(command(126) == .move(.up), "↑ moves up")
        expect(command(53) == .cancel, "Esc cancels")
        expect(command(36) == .activate, "↵ switches")
        expect(
            command(13) == .closeWindow,
            "W closes the selected window")
        expect(
            command(12) == .quitApplication,
            "Q quits the selected app")
        expect(
            command(50) == nil,
            "any other key passes through, so a chord on another key still reaches its hotkey")
        expect(
            WindowSwitchOverlayKey.initialSelection(count: 5, backwards: false) == 1,
            "forward opens on the window behind the front one")
        expect(
            WindowSwitchOverlayKey.initialSelection(count: 5, backwards: true) == 4,
            "backwards opens on the last window")
        expect(
            WindowSwitchOverlayKey.initialSelection(count: 1, backwards: false) == 0,
            "a lone window is the selection")
    }
}
