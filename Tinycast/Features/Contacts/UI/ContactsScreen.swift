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
        card(at: selection).map { !$0.emails.isEmpty || !$0.phones.isEmpty } ?? false
    }

    func hasActions(at selection: Int) -> Bool { card(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let card = card(at: selection) else { return nil }
        var items: [PopoverMenuItem] = []
        for (index, email) in card.emails.enumerated() {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Compose Email"), systemImage: "envelope",
                    sectionTitle: email.value, startsSection: index > 0 || !items.isEmpty,
                    shortcut: index == 0 ? "↵" : nil
                ) { coordinator.open(ContactLinks.mail(email.value)) })
            items.append(
                PopoverMenuItem(title: String(localized: "Copy Email"), systemImage: "doc.on.doc") {
                    coordinator.copy(email.value)
                })
        }
        for (index, phone) in card.phones.enumerated() {
            let primary = card.emails.isEmpty && index == 0
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Call"), systemImage: "phone", sectionTitle: phone.value,
                    startsSection: !items.isEmpty, shortcut: primary ? "↵" : nil
                ) { coordinator.open(ContactLinks.call(phone.value)) })
            items.append(
                PopoverMenuItem(title: String(localized: "Call with FaceTime"), systemImage: "video") {
                    coordinator.open(ContactLinks.faceTime(phone.value))
                })
            items.append(
                PopoverMenuItem(title: String(localized: "Send Message"), systemImage: "message") {
                    coordinator.open(ContactLinks.message(phone.value))
                })
            items.append(
                PopoverMenuItem(title: String(localized: "Copy Phone Number"), systemImage: "doc.on.doc") {
                    coordinator.copy(phone.value)
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Open in Contacts"), systemImage: "person.crop.circle",
                startsSection: !items.isEmpty, shortcut: "⌘↵"
            ) { coordinator.open(ContactLinks.contactsApp(card.id)) })
        return PopoverMenuContent(header: card.name, items: items)
    }

    func activate(at selection: Int) {
        guard let card = card(at: selection) else { return }
        if let email = card.emails.first {
            coordinator.open(ContactLinks.mail(email.value))
        } else if let phone = card.phones.first {
            coordinator.open(ContactLinks.call(phone.value))
        }
    }

    func secondary(at selection: Int) -> Bool {
        guard let card = card(at: selection) else { return false }
        coordinator.open(ContactLinks.contactsApp(card.id))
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
