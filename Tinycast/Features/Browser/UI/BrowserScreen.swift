import SwiftUI

struct BrowserScreen: PaletteScreen {
    let kind: BrowserSearchKind
    let session: BrowserSession
    let core: AppCore

    var rows: [BrowserRow] { session.kind == kind ? session.rows : [] }

    private var coordinator: BrowserCoordinator { core.browserCoordinator }

    private func row(at selection: Int) -> BrowserRow? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    private func item(at selection: Int) -> BrowserItem? { row(at: selection)?.item }

    var primaryActionTitle: String {
        primaryActionTitle(for: row(at: core.palette.selection))
    }

    func hasActions(at selection: Int) -> Bool { item(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let item = item(at: selection) else { return nil }
        var items = [
            PopoverMenuItem(
                title: primaryActionTitle(for: .item(item)),
                systemImage: item.tabLocation == nil ? "safari" : "macwindow", shortcut: "↵"
            ) { coordinator.open(item) },
            PopoverMenuItem(
                title: String(localized: "Copy URL"), systemImage: "link", shortcut: "⌘↵"
            ) { coordinator.copyURL(item) },
            PopoverMenuItem(
                title: String(localized: "Copy Title"), systemImage: "doc.on.doc", shortcut: "⇧⌘T"
            ) { coordinator.copyTitle(item) }
        ]
        if item.tabLocation != nil {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Close Tab"), systemImage: "xmark.square",
                    startsSection: true, shortcut: "⌘W", isDestructive: true
                ) { coordinator.closeTab(item) })
        }
        return PopoverMenuContent(header: item.displayTitle, items: items)
    }

    func activate(at selection: Int) {
        guard let row = row(at: selection) else { return }
        coordinator.activate(row)
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        coordinator.copyURL(item)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .copyText, let item = item(at: selection) else { return false }
        coordinator.copyTitle(item)
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(content(selection: selection, scroll: scroll))
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        if !rows.isEmpty {
            BrowserList(
                rows: rows, icons: session.icons, selectedID: row(at: selection)?.id,
                scroll: scroll, onActivate: { coordinator.activate($0) })
        } else if session.isLoading {
            BrowserLoadingView(text: loadingText)
        } else {
            EmptyResults(text: emptyText, detail: session.items.isEmpty ? emptyDetail : nil)
        }
    }

    private func primaryActionTitle(for row: BrowserRow?) -> String {
        switch row {
        case .notice(let notice)?:
            if notice.reason == .automationDenied {
                String(localized: "Open Automation Settings")
            } else {
                String(localized: "Open Full Disk Access Settings")
            }
        case .item(let item)?:
            if item.tabLocation == nil {
                String(localized: "Open in \(item.browser.name)")
            } else {
                String(localized: "Switch to Tab")
            }
        case nil:
            String(localized: "Open")
        }
    }

    private var loadingText: String {
        switch kind {
        case .tabs: String(localized: "Reading open tabs…")
        case .bookmarks: String(localized: "Reading bookmarks…")
        case .history: String(localized: "Reading history…")
        }
    }

    private var emptyText: String {
        guard session.items.isEmpty else { return String(localized: "No results") }
        return switch kind {
        case .tabs: String(localized: "No open tabs")
        case .bookmarks: String(localized: "No bookmarks")
        case .history: String(localized: "No history")
        }
    }

    private var emptyDetail: String? {
        switch kind {
        case .tabs: String(localized: "Only browsers that are already running are searched.")
        case .bookmarks, .history: String(localized: "Choose which browsers to search in Settings › Browser.")
        }
    }
}

/// Appears only once a read has run past a glance, so a quick one never flashes.
private struct BrowserLoadingView: View {
    let text: String
    @State private var visible = false

    var body: some View {
        EmptyResults(text: text, systemImage: "safari")
            .opacity(visible ? 1 : 0)
            .task {
                try? await Task.sleep(for: .milliseconds(60))
                visible = true
            }
    }
}
