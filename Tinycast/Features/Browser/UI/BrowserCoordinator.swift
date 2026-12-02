import AppKit

/// Searches open tabs, bookmarks and history of the browsers chosen in Settings › Browser.
@MainActor
final class BrowserCoordinator {
    static let commands: Set<CommandID> = [
        .searchBrowserTabs, .searchBrowserBookmarks, .searchBrowserHistory
    ]

    private let settings: AppSettings
    private let appIndex: AppIndex
    private let session: BrowserSession
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    private var loadTask: Task<Void, Never>?
    private var isClosingTab = false

    init(
        settings: AppSettings, appIndex: AppIndex, session: BrowserSession, palette: PaletteState,
        paletteCoordinator: PaletteCoordinator, core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.session = session
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(Self.commands, settings.browserEnabled)
        guard !settings.browserEnabled else { return }
        stop()
        if palette.mode.browserSearchKind != nil { palette.prepare(mode: .launcher) }
    }

    func show(_ kind: BrowserSearchKind, query: String? = nil) {
        guard settings.browserEnabled else { return }
        paletteCoordinator.togglePalette(mode: kind.paletteMode, seeding: query)
    }

    /// Every open reads anew, a restored screen included: tabs and history move on their own.
    func load(_ mode: PaletteMode) {
        guard settings.browserEnabled, let kind = mode.browserSearchKind else { return }
        let browsers = BrowserApp.decode(settings.browserApps)
        let generation = session.begin(
            kind, query: palette.query, icons: BrowserAppIcon.resolve(browsers))
        let home = FileManager.default.homeDirectoryForCurrentUser
        loadTask?.cancel()
        loadTask = Task { [weak self, session] in
            let items: [BrowserItem]
            let notices: [BrowserNotice]
            switch kind {
            case .tabs:
                let listing = await BrowserTabAccess.list(BrowserTabAccess.running(browsers))
                (items, notices) = (listing.items, listing.notices)
            case .bookmarks:
                let listing = await BrowserLibraryScanner.bookmarks(browsers, home: home)
                (items, notices) = (listing.items, listing.notices)
            case .history:
                let listing = await BrowserLibraryScanner.history(browsers, home: home)
                (items, notices) = (listing.items, listing.notices)
            }
            guard !Task.isCancelled, self != nil else { return }
            session.present(items: items, notices: notices, generation: generation)
        }
    }

    /// Tracked by `AppCore`: the query filters, and hiding or leaving the screen drops its rows.
    func paletteChanged() {
        guard palette.isVisible, let kind = palette.mode.browserSearchKind else { return stop() }
        // Popping back to this screen doesn't announce an opening, so the rows it dropped reload here.
        guard session.kind == kind else { return load(palette.mode) }
        session.filter(palette.query)
    }

    func activate(_ row: BrowserRow) {
        switch row {
        case .notice(let notice): openSettings(for: notice)
        case .item(let item): open(item)
        }
    }

    func open(_ item: BrowserItem) {
        // Restoring focus would raise the app the palette covered over the browser.
        paletteCoordinator.hidePalette(restoreFocus: false)
        guard let location = item.tabLocation else { return openPage(item) }
        let script = BrowserTabScript.activation(item.browser, location: location)
        Task {
            let outcome = await BrowserTabAccess.perform(script)
            if outcome != .done { await self.reportUnreachable(item, outcome: outcome) }
        }
    }

    func closeTab(_ item: BrowserItem) {
        // Tab indexes shift once one closes, so a second close in flight would hit the wrong tab.
        guard !isClosingTab, let location = item.tabLocation else { return }
        let script = BrowserTabScript.closing(item.browser, location: location)
        let generation = session.generation
        isClosingTab = true
        Task {
            let outcome = await BrowserTabAccess.perform(script)
            self.isClosingTab = false
            guard outcome == .done else { return await self.reportUnreachable(item, outcome: outcome) }
            guard self.session.generation == generation else { return }
            self.session.remove(tab: item)
        }
    }

    /// ⌘W on Search Open Tabs closes the selected tab; anywhere else it still closes the palette.
    func closeSelectedTab() -> Bool {
        guard palette.mode == .browserTabs, !palette.menuOpen,
            session.rows.indices.contains(palette.selection),
            let item = session.rows[palette.selection].item
        else { return false }
        closeTab(item)
        return true
    }

    func copyURL(_ item: BrowserItem) {
        guard Paster.copyPlainText(item.url) else { return }
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(String(localized: "Copied URL"))
    }

    func copyTitle(_ item: BrowserItem) {
        guard Paster.copyPlainText(item.displayTitle) else { return }
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(String(localized: "Copied Title"))
    }

    /// A bookmark or history entry opens in the browser it came from, launching it if need be.
    private func openPage(_ item: BrowserItem) {
        guard let url = URL(string: item.url) else { return }
        guard let app = NSWorkspace.shared.urlForApplication(withBundleIdentifier: item.browser.bundleID)
        else {
            NSWorkspace.shared.open(url)
            return
        }
        NSWorkspace.shared.open([url], withApplicationAt: app, configuration: NSWorkspace.OpenConfiguration())
    }

    private func openSettings(for notice: BrowserNotice) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        switch notice.reason {
        case .automationDenied: Permissions.openAutomationSettings()
        case .fullDiskAccessRequired: Permissions.openFullDiskAccessSettings()
        }
    }

    private func stop() {
        loadTask?.cancel()
        loadTask = nil
        session.reset()
    }

    private func reportUnreachable(_ item: BrowserItem, outcome: BrowserTabAccess.Outcome) async {
        guard outcome == .denied else {
            return await core.showNotice(
                title: String(localized: "Couldn’t Reach “\(item.displayTitle)”"),
                message: String(localized: "The tab may have closed or moved. Search again and retry."),
                symbol: "safari", tone: .danger)
        }
        let openSettings = await core.reportFailure(
            title: String(localized: "Valcast Can’t Control \(item.browser.name)"),
            message: String(
                localized: "Allow it in Privacy & Security › Automation to switch to and close tabs."),
            symbol: "safari", recovery: String(localized: "Open Settings"))
        if openSettings { Permissions.openAutomationSettings() }
    }
}
