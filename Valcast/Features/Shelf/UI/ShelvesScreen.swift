import SwiftUI

/// Lists open, pinned and recently closed shelves inside the command palette.
struct ShelvesScreen: PaletteScreen {
    enum Row: Identifiable, Equatable {
        case open(ShelfRecord)
        case recent(ShelfRecord)
        case createNew
        case createFromClipboard
        case createFromFinder

        var id: String {
            switch self {
            case .open(let shelf): return "open:\(shelf.id.uuidString)"
            case .recent(let shelf): return "recent:\(shelf.id.uuidString)"
            case .createNew: return "action:new"
            case .createFromClipboard: return "action:clipboard"
            case .createFromFinder: return "action:finder"
            }
        }
    }

    let coordinator: ShelfCoordinator
    let query: String

    var rows: [Row] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        let openMatches = coordinator.store.openShelves
            .filter { matches($0, needle: needle) }
            .map(Row.open)
        let recentMatches = coordinator.store.recentClosed
            .filter { matches($0, needle: needle) }
            .map(Row.recent)
        if needle.isEmpty {
            return openMatches + recentMatches + [.createNew, .createFromClipboard, .createFromFinder]
        }
        return openMatches + recentMatches
    }

    var primaryActionTitle: String { String(localized: "Open Shelf") }

    private func row(at selection: Int) -> Row? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        row(at: selection) != nil
    }

    func hasActions(at selection: Int) -> Bool {
        switch row(at: selection) {
        case .open, .recent: return true
        default: return false
        }
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        switch row(at: selection) {
        case .open(let shelf):
            return PopoverMenuContent(
                header: shelf.displayTitle,
                items: [
                    PopoverMenuItem(
                        title: String(localized: "Focus Shelf"),
                        systemImage: "macwindow",
                        shortcut: "↵"
                    ) { coordinator.focusFromPalette(id: shelf.id) },
                    PopoverMenuItem(
                        title: shelf.isPinned ? String(localized: "Unpin Shelf") : String(localized: "Pin Shelf"),
                        systemImage: shelf.isPinned ? "pin.slash" : "pin"
                    ) { coordinator.togglePinned(shelfID: shelf.id) },
                    PopoverMenuItem(
                        title: String(localized: "Close Shelf"),
                        systemImage: "xmark.circle",
                        startsSection: true,
                        shortcut: "⌃X",
                        isDestructive: true
                    ) { coordinator.requestCloseShelf(id: shelf.id) },
                    PopoverMenuItem(
                        title: String(localized: "Close All Shelves"),
                        systemImage: "xmark.circle.fill",
                        isDestructive: true
                    ) { coordinator.closeAllShelves() }
                ]
            )
        case .recent(let shelf):
            return PopoverMenuContent(
                header: shelf.displayTitle,
                items: [
                    PopoverMenuItem(
                        title: String(localized: "Reopen Shelf"),
                        systemImage: "arrow.uturn.backward.circle",
                        shortcut: "↵"
                    ) { coordinator.reopenFromPalette(id: shelf.id) },
                    PopoverMenuItem(
                        title: String(localized: "Forget Closed Shelf"),
                        systemImage: "trash",
                        startsSection: true,
                        shortcut: "⌃X",
                        isDestructive: true
                    ) { coordinator.forgetRecentShelf(id: shelf.id) }
                ]
            )
        default:
            return nil
        }
    }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .open(let shelf)?:
            coordinator.focusFromPalette(id: shelf.id)
        case .recent(let shelf)?:
            coordinator.reopenFromPalette(id: shelf.id)
        case .createNew?:
            coordinator.newShelfFromPalette()
        case .createFromClipboard?:
            coordinator.newShelfFromClipboard()
        case .createFromFinder?:
            coordinator.newShelfFromFinderSelection()
        case nil:
            break
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .delete else { return false }
        switch row(at: selection) {
        case .open(let shelf)?:
            coordinator.requestCloseShelf(id: shelf.id)
            return true
        case .recent(let shelf)?:
            coordinator.forgetRecentShelf(id: shelf.id)
            return true
        default:
            return false
        }
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        guard !rows.isEmpty else {
            return AnyView(EmptyResults(text: String(localized: "No matching shelves")))
        }
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: rows,
                selectedID: selectedID,
                scroll: scroll,
                onActivate: { row in
                    if let index = rows.firstIndex(of: row) { activate(at: index) }
                }
            ) { row, selected in
                ShelfPaletteRowView(row: row, selected: selected)
            }
        )
    }

    private func matches(_ shelf: ShelfRecord, needle: String) -> Bool {
        guard !needle.isEmpty else { return true }
        if shelf.displayTitle.lowercased().contains(needle) { return true }
        return shelf.items.contains { $0.title.lowercased().contains(needle) }
    }
}

private struct ShelfPaletteRowView: View {
    let row: ShelvesScreen.Row
    let selected: Bool

    var body: some View {
        switch row {
        case .open(let shelf):
            PaletteListRow(
                title: shelf.displayTitle,
                detail: shelf.isPinned ? String(localized: "Pinned") : String(localized: "Open"),
                trailing: String(localized: "\(shelf.items.count) items"),
                selected: selected
            ) {
                IconTile(
                    symbol: shelf.isPinned ? "pin.fill" : "tray.2.fill",
                    tint: .blue
                )
            }
        case .recent(let shelf):
            PaletteListRow(
                title: shelf.displayTitle,
                detail: String(localized: "Recently Closed"),
                trailing: String(localized: "\(shelf.items.count) items"),
                selected: selected
            ) {
                IconTile(symbol: "clock.arrow.circlepath", tint: .gray)
            }
        case .createNew:
            PaletteListRow(
                title: CommandID.newShelf.name,
                detail: nil,
                trailing: String(localized: "Action"),
                selected: selected
            ) {
                IconTile(symbol: CommandID.newShelf.sfSymbol, tint: CommandID.newShelf.tint)
            }
        case .createFromClipboard:
            PaletteListRow(
                title: CommandID.newShelfFromClipboard.name,
                detail: nil,
                trailing: String(localized: "Action"),
                selected: selected
            ) {
                IconTile(
                    symbol: CommandID.newShelfFromClipboard.sfSymbol,
                    tint: CommandID.newShelfFromClipboard.tint
                )
            }
        case .createFromFinder:
            PaletteListRow(
                title: CommandID.newShelfFromFinder.name,
                detail: nil,
                trailing: String(localized: "Action"),
                selected: selected
            ) {
                IconTile(
                    symbol: CommandID.newShelfFromFinder.sfSymbol,
                    tint: CommandID.newShelfFromFinder.tint
                )
            }
        }
    }
}
