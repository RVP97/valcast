import Foundation

/// One Browser screen's rows while it is open; hiding the palette drops them.
@MainActor
@Observable
final class BrowserSession {
    private(set) var kind: BrowserSearchKind?
    private(set) var isLoading = false
    /// The rows the list reads: ranked once per query change, so one keystroke ranks once.
    private(set) var rows: [BrowserRow] = []
    private(set) var items: [BrowserItem] = []
    @ObservationIgnored private(set) var icons: [BrowserApp: BrowserAppIcon] = [:]

    @ObservationIgnored private var notices: [BrowserNotice] = []
    @ObservationIgnored private var query = ""
    /// Bumped by every begin and reset, so a load that finishes late can tell it was superseded.
    @ObservationIgnored private(set) var generation = 0

    /// Rows already listed stay up while the same screen reloads, so a reopen never flashes empty.
    func begin(
        _ kind: BrowserSearchKind, query: String, icons: [BrowserApp: BrowserAppIcon]
    ) -> Int {
        self.icons = icons
        if self.kind != kind {
            items = []
            notices = []
        }
        self.kind = kind
        self.query = query
        isLoading = true
        generation += 1
        applyQuery()
        return generation
    }

    func present(items: [BrowserItem], notices: [BrowserNotice], generation: Int) {
        guard generation == self.generation else { return }
        self.items = items
        self.notices = notices
        isLoading = false
        applyQuery()
    }

    func filter(_ query: String) {
        guard kind != nil, query != self.query else { return }
        self.query = query
        applyQuery()
    }

    func remove(tab: BrowserItem) {
        items = BrowserTabScript.removing(tab, from: items)
        applyQuery()
    }

    func reset() {
        guard kind != nil else { return }
        generation += 1
        kind = nil
        isLoading = false
        items = []
        notices = []
        rows = []
        icons = [:]
        query = ""
    }

    private func applyQuery() {
        let ranked = BrowserQuery.rank(items, for: query, now: .now)
        rows = BrowserRow.rows(notices: notices, items: ranked)
    }
}
