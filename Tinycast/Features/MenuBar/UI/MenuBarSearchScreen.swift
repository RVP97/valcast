import AppKit
import SwiftUI

/// Search Menu Bar Icons: lists every discovered status bar item and forwards a click to it.
struct MenuBarSearchScreen: PaletteScreen {
    let coordinator: MenuBarCoordinator
    let query: String

    var rows: [MenuBarItem] {
        MenuBarItemParser.rank(coordinator.searchSession.items, query: query)
    }

    var primaryActionTitle: String { String(localized: "Click Menu Bar Icon") }

    private func item(at selection: Int) -> MenuBarItem? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasActions(at selection: Int) -> Bool { item(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        item(at: selection).map(coordinator.actions(for:))
    }

    func activate(at selection: Int) {
        guard let item = item(at: selection) else { return }
        coordinator.activate(item, rightClick: false)
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = item(at: selection) else { return false }
        coordinator.activate(item, rightClick: true)
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        return AnyView(
            MenuBarSearchList(
                coordinator: coordinator, rows: rows, selection: selection, scroll: scroll
            ) { item in
                coordinator.activate(item, rightClick: false)
            })
    }
}

private struct MenuBarSearchList: View {
    let coordinator: MenuBarCoordinator
    let rows: [MenuBarItem]
    let selection: Int
    let scroll: ScrollIntent
    let onActivate: (MenuBarItem) -> Void

    var body: some View {
        Group {
            if rows.isEmpty {
                if coordinator.searchSession.isLoaded {
                    EmptyResults(text: String(localized: "No Menu Bar Icons Found"))
                } else {
                    Color.clear
                }
            } else {
                PaletteRowList(
                    items: rows,
                    selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    scroll: scroll,
                    onActivate: onActivate
                ) { item, selected in
                    PaletteListRow(
                        title: item.displayName,
                        detail: item.ownerName != item.displayName && !MenuBarItem.isSystemHost(item.ownerName)
                            ? item.ownerName : nil,
                        trailing: item.section.title,
                        selected: selected
                    ) {
                        MenuBarSearchIcon(item: item)
                    }
                }
            }
        }
    }
}

private struct MenuBarSearchIcon: View {
    let item: MenuBarItem

    var body: some View {
        if let appIcon = MenuBarItemScanner.icon(for: item) {
            Image(nsImage: appIcon)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
        } else {
            IconTile(
                symbol: MenuBarItemScanner.fallbackSymbol(for: item),
                tint: SettingsTab.menuBar.tint)
        }
    }
}
