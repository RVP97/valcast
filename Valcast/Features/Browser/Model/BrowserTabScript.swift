import Foundation

/// The AppleScript each tab action sends. Only ids and indexes are ever spliced in, never page text.
enum BrowserTabScript {
    /// One window as the listing script returns it: parallel lists, one entry per tab.
    struct WindowRecord: Equatable, Sendable {
        let windowID: String
        let titles: [String]
        let urls: [String]
        /// 1-based; nil when the dialect cannot say which tab is in front.
        let activeIndex: Int?
    }

    /// Guarded by `is running`, so a browser that quit since the check is never relaunched.
    static func listing(_ browser: BrowserApp) -> String {
        let title = browser.scriptDialect == .webKit ? "name" : "title"
        let active =
            switch browser.scriptDialect {
            case .webKit: "index of current tab of w"
            case .chromium: "active tab index of w"
            case .arc: "0"
            }
        return """
            set records to {}
            if application id "\(browser.bundleID)" is running then
                tell application id "\(browser.bundleID)"
                    repeat with w in (every window)
                        try
                            set end of records to {id of w, \(title) of every tab of w, URL of every tab of w, \(active)}
                        end try
                    end repeat
                end tell
            end if
            return records
            """
    }

    static func activation(_ browser: BrowserApp, location: BrowserItem.TabLocation) -> String {
        let window = windowReference(location.windowID)
        let body =
            switch browser.scriptDialect {
            case .webKit:
                """
                set w to \(window)
                set current tab of w to tab \(location.tabIndex) of w
                set index of w to 1
                """
            case .chromium:
                """
                set w to \(window)
                set active tab index of w to \(location.tabIndex)
                set index of w to 1
                """
            case .arc:
                """
                tell \(window) to tell tab \(location.tabIndex) to select
                """
            }
        return guarded(browser, body: body + "\nactivate")
    }

    static func closing(_ browser: BrowserApp, location: BrowserItem.TabLocation) -> String {
        guarded(
            browser,
            body: "close tab \(location.tabIndex) of \(windowReference(location.windowID))")
    }

    /// Integer ids stay bare; anything else is quoted, so an id can never end the literal early.
    static func windowReference(_ windowID: String) -> String {
        if Int(windowID) != nil { return "window id \(windowID)" }
        let escaped = windowID.replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        return "window id \"\(escaped)\""
    }

    /// Rows in window order, then tab order, which is the order the browser shows them in.
    static func items(_ browser: BrowserApp, windows: [WindowRecord]) -> [BrowserItem] {
        windows.flatMap { window in
            zip(window.titles, window.urls).enumerated().map { offset, page in
                BrowserItem(
                    browser: browser, profile: nil, title: page.0, url: page.1,
                    kind: .tab(
                        .init(
                            windowID: window.windowID, tabIndex: offset + 1,
                            isActive: window.activeIndex == offset + 1)))
            }
        }
    }

    /// A closed tab shifts every later tab of its window down by one.
    static func removing(_ closed: BrowserItem, from items: [BrowserItem]) -> [BrowserItem] {
        guard let gone = closed.tabLocation else { return items }
        return items.compactMap { item in
            guard item.browser == closed.browser, var location = item.tabLocation,
                location.windowID == gone.windowID
            else { return item }
            if location.tabIndex == gone.tabIndex { return nil }
            guard location.tabIndex > gone.tabIndex else { return item }
            location.tabIndex -= 1
            var shifted = item
            shifted.kind = .tab(location)
            return shifted
        }
    }

    private static func guarded(_ browser: BrowserApp, body: String) -> String {
        let indented = body.split(separator: "\n").map { "        " + $0 }.joined(separator: "\n")
        return """
            if application id "\(browser.bundleID)" is running then
                tell application id "\(browser.bundleID)"
            \(indented)
                end tell
            end if
            """
    }
}
