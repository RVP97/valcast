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
