import Foundation

extension PaletteMode {
    /// The Browser screen this mode is, if it is one.
    var browserSearchKind: BrowserSearchKind? {
        switch self {
        case .browserTabs: .tabs
        case .browserBookmarks: .bookmarks
        case .browserHistory: .history
        default: nil
        }
    }
}

extension BrowserSearchKind {
    var paletteMode: PaletteMode {
        switch self {
        case .tabs: .browserTabs
        case .bookmarks: .browserBookmarks
        case .history: .browserHistory
        }
    }
}
