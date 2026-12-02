import Foundation

/// One tab, bookmark or history entry, as every Browser screen lists it.
struct BrowserItem: Identifiable, Hashable, Sendable {
    /// Where a tab sits when it was listed; indexes are 1-based, as AppleScript counts them.
    struct TabLocation: Hashable, Sendable {
        /// Text, since Arc's window ids are strings where the others' are integers.
        let windowID: String
        var tabIndex: Int
        let isActive: Bool
    }

    enum Kind: Hashable, Sendable {
        case tab(TabLocation)
        case bookmark(folder: String)
        case history(visitCount: Int, lastVisit: Date)
    }

    let browser: BrowserApp
    /// The profile's display name; nil when the browser has only one, or for an open tab.
    let profile: String?
    let title: String
    let url: String
    var kind: Kind

    var id: String {
        switch kind {
        case .tab(let location):
            "tab|\(browser.rawValue)|\(location.windowID)|\(location.tabIndex)|\(url)"
        case .bookmark(let folder):
            "bookmark|\(browser.rawValue)|\(profile ?? "")|\(folder)|\(url)"
        case .history:
            "history|\(browser.rawValue)|\(profile ?? "")|\(url)"
        }
    }

    /// A page with no title yet reads as its address rather than as a blank row.
    var displayTitle: String {
        let trimmed = title.trimmingCharacters(in: .whitespacesAndNewlines)
        return trimmed.isEmpty ? displayURL : trimmed
    }

    /// The address without its scheme or a leading `www.`, which carry nothing to search for.
    var displayURL: String {
        var text = url
        for prefix in ["https://", "http://"] where text.hasPrefix(prefix) {
            text.removeFirst(prefix.count)
        }
        if text.hasPrefix("www.") { text.removeFirst(4) }
        if text.hasSuffix("/") { text.removeLast() }
        return text
    }

    var tabLocation: TabLocation? {
        if case .tab(let location) = kind { return location }
        return nil
    }

    /// The browser rides as owner: every row of one browser shares it.
    func searchFields() -> SearchFields {
        var fields: SearchFields = [.name(displayTitle), .name(displayURL), .owner(browser.name)]
        if let profile { fields.append(.owner(profile)) }
        if case .bookmark(let folder) = kind, !folder.isEmpty { fields.append(.owner(folder)) }
        return fields
    }
}
