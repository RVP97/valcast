import AppKit

/// Search Contacts: asks for access on first use, then copies, mails, calls or messages a card.
@MainActor
final class ContactsCoordinator {
    let store = ContactsStore()
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(settings: AppSettings, appIndex: AppIndex, paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    /// Off by default, so no contact is read until someone turns the feature on.
    func applyEnabled() {
        appIndex.setCommandsVisible([.searchContacts], settings.contactsEnabled)
        guard !settings.contactsEnabled else { return }
        store.clear()
        if core.palette.mode == .contacts { core.palette.prepare(mode: .launcher) }
    }

    static let launcherLimit = 3

    var showsInLauncher: Bool { settings.contactsEnabled && settings.contactsShowInLauncher }

    /// Loads on a summon, so the first keystroke already has the cards; never asks for access.
    func launcherShown() {
        guard showsInLauncher else { return }
        store.loadIfNeeded()
    }

    /// Needs two characters, so a single letter doesn't fill the launcher with people.
    func launcherContacts(for query: String) -> [ContactCard] {
        guard showsInLauncher else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard trimmed.count >= 2 else { return [] }
        return Array(ContactRanking.ranked(store.cards, query: trimmed).prefix(Self.launcherLimit))
    }

    func canContact(_ card: ContactCard) -> Bool { !card.emails.isEmpty || !card.phones.isEmpty }

    /// Writes to the first email, or calls the first number when there is none.
    func contact(_ card: ContactCard) {
        if let email = card.emails.first {
            open(ContactLinks.mail(email.value))
        } else if let phone = card.phones.first {
            open(ContactLinks.call(phone.value))
        }
    }

    func openInContacts(_ card: ContactCard) {
        open(ContactLinks.contactsApp(card.id))
    }

    func actions(for card: ContactCard) -> PopoverMenuContent {
        var items: [PopoverMenuItem] = []
        for (index, email) in card.emails.enumerated() {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Compose Email"), systemImage: "envelope",
                    sectionTitle: email.value, startsSection: index > 0 || !items.isEmpty,
                    shortcut: index == 0 ? "↵" : nil
                ) { self.open(ContactLinks.mail(email.value)) })
            items.append(
                PopoverMenuItem(title: String(localized: "Copy Email"), systemImage: "doc.on.doc") {
                    self.copy(email.value)
                })
        }
        for (index, phone) in card.phones.enumerated() {
            let primary = card.emails.isEmpty && index == 0
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Call"), systemImage: "phone", sectionTitle: phone.value,
                    startsSection: !items.isEmpty, shortcut: primary ? "↵" : nil
                ) { self.open(ContactLinks.call(phone.value)) })
            items.append(
                PopoverMenuItem(title: String(localized: "Call with FaceTime"), systemImage: "video") {
                    self.open(ContactLinks.faceTime(phone.value))
                })
            items.append(
                PopoverMenuItem(title: String(localized: "Send Message"), systemImage: "message") {
                    self.open(ContactLinks.message(phone.value))
                })
            items.append(
                PopoverMenuItem(title: String(localized: "Copy Phone Number"), systemImage: "doc.on.doc") {
                    self.copy(phone.value)
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Open in Contacts"), systemImage: "person.crop.circle",
                startsSection: !items.isEmpty, shortcut: "⌘↵"
            ) { self.openInContacts(card) })
        return PopoverMenuContent(header: card.name, items: items)
    }

    func show() {
        guard settings.contactsEnabled else {
            paletteCoordinator.hidePalette(restoreFocus: false)
            core.showMessage(String(localized: "Turn Contacts on in Settings first"), tone: .neutral)
            return
        }
        store.refreshAccess()
        switch store.access {
        case .granted:
            paletteCoordinator.togglePalette(mode: .contacts)
        case .notDetermined:
            paletteCoordinator.hidePalette(restoreFocus: false)
            Task {
                NSApp.activate()
                guard await store.requestAccess() else { return }
                paletteCoordinator.togglePalette(mode: .contacts)
            }
        case .denied:
            paletteCoordinator.hidePalette(restoreFocus: false)
            Task {
                guard
                    await core.reportFailure(
                        title: String(localized: "Contacts access is off"),
                        message: String(localized: "Allow it in Privacy & Security ▸ Contacts."),
                        symbol: CommandID.searchContacts.sfSymbol,
                        recovery: String(localized: "Open System Settings…"))
                else { return }
                Self.openPrivacySettings()
            }
        }
    }

    func copy(_ value: String) {
        guard Paster.copyPlainText(value) else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        core.showMessage(String(localized: "Copied to Clipboard"))
    }

    func open(_ url: URL?) {
        guard let url else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        NSWorkspace.shared.open(url)
    }

    static func openPrivacySettings() {
        guard
            let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Contacts")
        else { return }
        NSWorkspace.shared.open(url)
    }
}
