import AppKit

/// Native, zero-leak 1Password integration backed by the official `op` CLI + Touch ID.
@MainActor
@Observable
final class OnePasswordCoordinator {
    static let commands: Set<CommandID> = [.searchOnePassword, .generateOnePassword]

    let store = OnePasswordStore()
    /// Transiently inspected item detail; purged when navigating away or closing the palette.
    private(set) var inspectedDetail: OnePasswordItemDetail?
    private(set) var isLoadingDetail = false
    private(set) var revealedFieldIDs: Set<String> = []

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private let paletteCoordinator: PaletteCoordinator
    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private var clearClipboardTask: Task<Void, Never>?
    @ObservationIgnored private var detailTask: Task<Void, Never>?

    init(
        settings: AppSettings, appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator, core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    var cliPath: String? { settings.onePasswordCLIPath }
    var defaultAction: OnePasswordDefaultAction { settings.onePasswordDefaultAction }

    func applyEnabled() {
        appIndex.setCommandsVisible(Self.commands, settings.onePasswordEnabled)
        guard !settings.onePasswordEnabled else { return }
        lockAndClear()
        if core.palette.mode == .onePassword {
            core.palette.prepare(mode: .launcher)
        }
    }

    func show() {
        guard settings.onePasswordEnabled else {
            paletteCoordinator.hidePalette(restoreFocus: false)
            core.showMessage(String(localized: "Turn 1Password on in Settings first"), tone: .neutral)
            return
        }
        clearInspectedDetail()
        paletteCoordinator.togglePalette(mode: .onePassword)
    }

    func refresh(force: Bool = true) {
        clearInspectedDetail()
        store.loadIfNeeded(customPath: cliPath, force: force)
    }

    /// Wipes all cached item metadata, open details, and pending clipboard timers from memory.
    func lockAndClear() {
        clearInspectedDetail()
        clearClipboardTask?.cancel()
        clearClipboardTask = nil
        store.clearAll()
    }

    func clearInspectedDetail() {
        detailTask?.cancel()
        detailTask = nil
        inspectedDetail = nil
        revealedFieldIDs.removeAll()
        isLoadingDetail = false
    }

    func toggleFieldReveal(_ fieldID: String) {
        if revealedFieldIDs.contains(fieldID) {
            revealedFieldIDs.remove(fieldID)
        } else {
            revealedFieldIDs.insert(fieldID)
        }
    }

    // MARK: - Primary & Secondary Actions

    func performDefaultAction(on item: OnePasswordItemSummary) {
        switch settings.onePasswordDefaultAction {
        case .copyPassword: copyPassword(for: item)
        case .pastePassword: pastePassword(for: item)
        case .copyUsername: copyUsername(for: item)
        case .openURL:
            if item.resolvedURL != nil {
                openURL(for: item)
            } else {
                copyPassword(for: item)
            }
        case .openInApp: openIn1Password(item)
        }
    }

    func copyPassword(for item: OnePasswordItemSummary) {
        fetchAndDeliverSecret(for: item, paste: false, kind: .password)
    }

    func pastePassword(for item: OnePasswordItemSummary) {
        fetchAndDeliverSecret(for: item, paste: true, kind: .password)
    }

    func copyOTP(for item: OnePasswordItemSummary) {
        fetchAndDeliverSecret(for: item, paste: false, kind: .otp)
    }

    func pasteOTP(for item: OnePasswordItemSummary) {
        fetchAndDeliverSecret(for: item, paste: true, kind: .otp)
    }

    func copyUsername(for item: OnePasswordItemSummary) {
        if let info = item.additionalInfo?.trimmingCharacters(in: .whitespacesAndNewlines),
            !info.isEmpty, item.category == .login
        {
            deliverText(info, concealed: false, paste: false, label: String(localized: "Copied username"))
            return
        }
        fetchAndDeliverSecret(for: item, paste: false, kind: .username)
    }

    func copyField(_ field: OnePasswordField, paste: Bool = false) {
        let value = field.copyValue
        guard !value.isEmpty else { return }
        let label = field.isConcealed
            ? String(localized: "Copied \(field.label)")
            : String(localized: "Copied \(field.label)")
        deliverText(value, concealed: field.isConcealed, paste: paste, label: label)
    }

    func inspect(_ item: OnePasswordItemSummary) {
        guard let executable = OnePasswordClient.locateExecutable(customPath: cliPath) else {
            core.showMessage(OnePasswordClient.Failure.cliNotFound.localizedDescription, tone: .danger)
            return
        }
        detailTask?.cancel()
        revealedFieldIDs.removeAll()
        isLoadingDetail = true
        let account = store.accounts.count == 1 ? store.accounts[0].accountUUID : nil
        detailTask = Task { [weak self] in
            do {
                let detail = try await OnePasswordClient.fetchDetail(
                    executable: executable, itemID: item.id, vaultID: item.vault.id, account: account)
                guard !Task.isCancelled, let self else { return }
                self.inspectedDetail = detail
                self.isLoadingDetail = false
            } catch {
                guard !Task.isCancelled, let self else { return }
                self.isLoadingDetail = false
                self.core.showMessage(error.localizedDescription, tone: .danger)
            }
        }
    }

    func openURL(for item: OnePasswordItemSummary) {
        guard let url = item.resolvedURL else {
            core.showMessage(String(localized: "No URL saved on this item"), tone: .neutral)
            return
        }
        paletteCoordinator.hidePalette(restoreFocus: false)
        NSWorkspace.shared.open(url)
    }

    func openIn1Password(_ item: OnePasswordItemSummary) {
        guard let url = OnePasswordLinks.viewItem(
            accountUUID: store.primaryAccountUUID, vaultID: item.vault.id, itemID: item.id)
        else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        NSWorkspace.shared.open(url)
    }

    func open1PasswordApp() {
        if let appURL = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.1password.1password") {
            NSWorkspace.shared.openApplication(at: appURL, configuration: .init(), completionHandler: nil)
        }
    }

    func generateStrongPassword() {
        let generated = OnePasswordPasswordGenerator.generate(length: 20, includeSymbols: true)
        deliverText(
            generated, concealed: true, paste: false,
            label: String(localized: "Generated strong password"))
    }

    func actions(for item: OnePasswordItemSummary) -> PopoverMenuContent {
        var menuItems: [PopoverMenuItem] = [
            PopoverMenuItem(
                title: String(localized: "Copy Password"), systemImage: "key.fill", shortcut: "↵"
            ) { self.copyPassword(for: item) },
            PopoverMenuItem(
                title: String(localized: "Paste Password"), systemImage: "doc.on.clipboard", shortcut: "⇧↵"
            ) { self.pastePassword(for: item) },
            PopoverMenuItem(
                title: String(localized: "Copy One-Time Code"), systemImage: "clock.badge.checkmark", shortcut: "⌘T"
            ) { self.copyOTP(for: item) },
            PopoverMenuItem(
                title: String(localized: "Copy Username"), systemImage: "person", shortcut: "⌘U"
            ) { self.copyUsername(for: item) },
            PopoverMenuItem(
                title: String(localized: "Inspect All Fields"), systemImage: "list.bullet.rectangle",
                startsSection: true, shortcut: "⌘I"
            ) { self.inspect(item) }
        ]
        if item.resolvedURL != nil {
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Open URL"), systemImage: "safari", shortcut: "⌘O"
                ) { self.openURL(for: item) })
        }
        menuItems.append(
            PopoverMenuItem(
                title: String(localized: "Open in 1Password"), systemImage: "arrow.up.forward.app",
                shortcut: "⌘↵"
            ) { self.openIn1Password(item) })
        menuItems.append(
            PopoverMenuItem(
                title: String(localized: "Generate Strong Password"), systemImage: "wand.and.stars",
                startsSection: true
            ) { self.generateStrongPassword() })
        menuItems.append(
            PopoverMenuItem(
                title: String(localized: "Refresh Vaults"), systemImage: "arrow.clockwise", shortcut: "⌘R"
            ) { self.refresh(force: true) })
        menuItems.append(
            PopoverMenuItem(
                title: String(localized: "Lock & Clear Memory"), systemImage: "lock.fill"
            ) {
                self.lockAndClear()
                self.core.showMessage(String(localized: "Cleared 1Password cache from memory"), tone: .neutral)
            })
        return PopoverMenuContent(header: item.title, items: menuItems)
    }

    // MARK: - Private Secret Delivery (Concealed + Auto-Clear)

    private enum SecretKind {
        case password
        case username
        case otp
    }

    private func fetchAndDeliverSecret(
        for item: OnePasswordItemSummary, paste: Bool, kind: SecretKind
    ) {
        guard let executable = OnePasswordClient.locateExecutable(customPath: cliPath) else {
            core.showMessage(OnePasswordClient.Failure.cliNotFound.localizedDescription, tone: .danger)
            return
        }
        let targetApp = paletteCoordinator.targetApp
        let account = store.accounts.count == 1 ? store.accounts[0].accountUUID : nil
        paletteCoordinator.hidePalette(restoreFocus: false)

        Task { [weak self] in
            guard let self else { return }
            do {
                switch kind {
                case .otp:
                    let code = try await OnePasswordClient.fetchOTP(
                        executable: executable, itemID: item.id, vaultID: item.vault.id, account: account)
                    self.deliverText(
                        code, concealed: true, paste: paste, targetApp: targetApp,
                        label: paste ? String(localized: "Pasted one-time code") : String(localized: "Copied one-time code"))
                case .password:
                    let detail = try await OnePasswordClient.fetchDetail(
                        executable: executable, itemID: item.id, vaultID: item.vault.id, account: account)
                    guard let field = detail.primaryCopyableField else {
                        self.core.showMessage(String(localized: "No password or secret found"), tone: .neutral)
                        return
                    }
                    self.deliverText(
                        field.copyValue, concealed: field.isConcealed, paste: paste, targetApp: targetApp,
                        label: paste
                            ? String(localized: "Pasted \(field.label)")
                            : String(localized: "Copied \(field.label)"))
                case .username:
                    let detail = try await OnePasswordClient.fetchDetail(
                        executable: executable, itemID: item.id, vaultID: item.vault.id, account: account)
                    guard let field = detail.usernameField else {
                        self.core.showMessage(String(localized: "No username saved on this item"), tone: .neutral)
                        return
                    }
                    self.deliverText(
                        field.copyValue, concealed: false, paste: paste, targetApp: targetApp,
                        label: String(localized: "Copied username"))
                }
            } catch {
                self.core.showMessage(error.localizedDescription, tone: .danger)
            }
        }
    }

    private func deliverText(
        _ text: String,
        concealed: Bool,
        paste: Bool,
        targetApp: NSRunningApplication? = nil,
        label: String
    ) {
        let app = targetApp ?? paletteCoordinator.targetApp
        if paletteCoordinator.isShowing(.onePassword) {
            paletteCoordinator.hidePalette(restoreFocus: false)
        }
        if concealed {
            let changeCount = paste
                ? Paster.pasteConcealed(text, previousApp: app)
                : Paster.copyConcealed(text)
            scheduleClipboardClear(changeCount: changeCount)
            if !paste, let seconds = settings.onePasswordClipboardClearDelay.seconds {
                core.showMessage(String(localized: "\(label) · clears in \(seconds)s"), tone: .success)
            } else {
                core.showMessage(label, tone: .success)
            }
        } else {
            if paste {
                Paster.pasteString(text, previousApp: app)
            } else {
                Paster.copyPlainText(text)
            }
            core.showMessage(label, tone: .success)
        }
    }

    private func scheduleClipboardClear(changeCount: Int) {
        clearClipboardTask?.cancel()
        guard let seconds = settings.onePasswordClipboardClearDelay.seconds else {
            clearClipboardTask = nil
            return
        }
        clearClipboardTask = Task {
            try? await Task.sleep(for: .seconds(seconds))
            guard !Task.isCancelled else { return }
            Paster.clearClipboardIfUnchanged(changeCount: changeCount)
        }
    }
}
