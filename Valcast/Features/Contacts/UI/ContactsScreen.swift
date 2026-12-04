import SwiftUI

/// Search Contacts: ↵ writes to the first email (or calls the first number), ⌘K lists every way.
struct ContactsScreen: PaletteScreen {
    let coordinator: ContactsCoordinator
    let query: String

    var rows: [ContactCard] { ContactRanking.ranked(coordinator.store.cards, query: query) }

    var primaryActionTitle: String { String(localized: "Contact") }

    private func card(at selection: Int) -> ContactCard? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        card(at: selection).map(coordinator.canContact) ?? false
    }

    func hasActions(at selection: Int) -> Bool { card(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        card(at: selection).map(coordinator.actions(for:))
    }

    func activate(at selection: Int) {
        guard let card = card(at: selection) else { return }
        coordinator.contact(card)
    }

    func secondary(at selection: Int) -> Bool {
        guard let card = card(at: selection) else { return false }
        coordinator.openInContacts(card)
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = rows
        return AnyView(
            ContactList(coordinator: coordinator, rows: rows, selection: selection, scroll: scroll) { card in
                if let index = rows.firstIndex(of: card) { activate(at: index) }
            })
    }
}

private struct ContactList: View {
    let coordinator: ContactsCoordinator
    let rows: [ContactCard]
    let selection: Int
    let scroll: ScrollIntent
    let onActivate: (ContactCard) -> Void

    var body: some View {
        Group {
            if rows.isEmpty {
                if coordinator.store.isLoaded {
                    EmptyResults(text: String(localized: "No Matching Contacts"))
                } else {
                    Color.clear
                }
            } else {
                PaletteRowList(
                    items: rows, selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    scroll: scroll, onActivate: onActivate
                ) { card, selected in
                    PaletteListRow(
                        title: card.name, detail: card.subtitle.isEmpty ? nil : card.subtitle,
                        selected: selected
                    ) {
                        IconTile(symbol: CommandID.searchContacts.sfSymbol, tint: CommandID.searchContacts.tint)
                    }
                }
            }
        }
        .onAppear { coordinator.store.loadIfNeeded() }
    }
}
