import Foundation

/// What a Browser screen searches: one per command and palette screen.
enum BrowserSearchKind: Sendable {
    case tabs
    case bookmarks
    case history
}

/// A Browser screen's row: a page, or a notice explaining why a browser's pages are missing.
enum BrowserRow: Identifiable, Hashable, Sendable {
    case notice(BrowserNotice)
    case item(BrowserItem)

    var id: String {
        switch self {
        case .notice(let notice): notice.id
        case .item(let item): item.id
        }
    }

    var item: BrowserItem? {
        if case .item(let item) = self { return item }
        return nil
    }

    /// Notices lead, so a missing permission is the first thing seen, whatever the query.
    static func rows(notices: [BrowserNotice], items: [BrowserItem]) -> [BrowserRow] {
        BrowserNotice.sorted(notices).map(BrowserRow.notice) + items.map(BrowserRow.item)
    }
}
