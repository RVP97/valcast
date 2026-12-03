import AppKit
import Foundation

/// Single action surface and lifecycle owner for Default Apps; zero scans run while disabled or idle.
@MainActor
@Observable
final class DefaultAppsCoordinator {
    enum PickerSubject: Equatable {
        case role(DefaultAppRoleID)
        case target(DefaultAppTarget)
    }

    let session = DefaultAppsSession()
    private(set) var pickerSubject: PickerSubject?
    /// True when the picker was opened directly (e.g. Switch Default Browser) rather than pushed.
    private(set) var dismissOnPick = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private let paletteCoordinator: PaletteCoordinator
    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private var actionTask: Task<Void, Never>?

    init(
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    // MARK: - Lifecycle

    func applyEnabled() {
        appIndex.setCommandsVisible(
            Set(SettingsTab.defaultApps.ownedCommands),
            settings.defaultAppsEnabled)
        guard settings.defaultAppsEnabled else {
            tearDown()
            return
        }
    }

    func prepareForTermination() {
        tearDown()
    }

    /// Drops cached LaunchServices snapshots once the palette closes or navigates away.
    func releasePaletteCache() {
        guard core.palette.mode != .defaultApps, core.palette.mode != .defaultAppPicker else { return }
        pickerSubject = nil
        dismissOnPick = false
        session.clearCache(clearUndo: false)
    }

    private func tearDown() {
        actionTask?.cancel()
        actionTask = nil
        pickerSubject = nil
        dismissOnPick = false
        session.clearCache(clearUndo: true)
        if core.palette.mode == .defaultApps || core.palette.mode == .defaultAppPicker {
            core.palette.prepare(mode: .launcher)
        }
    }

    // MARK: - Navigation

    func showDefaultApps() {
        guard settings.defaultAppsEnabled else {
            core.showMessage(
                String(localized: "Turn on Default Apps in Settings first"), tone: .neutral)
            return
        }
        pickerSubject = nil
        dismissOnPick = false
        session.loadIfNeeded()
        paletteCoordinator.showPalette(mode: .defaultApps)
    }

    func showBrowserSwitcher() {
        guard settings.defaultAppsEnabled else {
            core.showMessage(
                String(localized: "Turn on Default Apps in Settings first"), tone: .neutral)
            return
        }
        pickerSubject = .role(.webBrowser)
        dismissOnPick = true
        preloadBrowserRole()
        paletteCoordinator.showPalette(mode: .defaultAppPicker)
    }

    func openSettings() {
        dismissPalette()
        core.settingsCoordinator.showSettings(tab: .defaultApps)
    }

    func openPicker(forRole roleID: DefaultAppRoleID) {
        guard settings.defaultAppsEnabled else { return }
        pickerSubject = .role(roleID)
        dismissOnPick = false
        core.palette.push(mode: .defaultAppPicker)
    }

    func openPicker(forTarget target: DefaultAppTarget) {
        guard settings.defaultAppsEnabled else { return }
        pickerSubject = .target(target)
        dismissOnPick = false
        core.palette.push(mode: .defaultAppPicker)
    }

    func lookupAndOpenPicker(forCustomTarget target: DefaultAppTarget) {
        guard settings.defaultAppsEnabled else { return }
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            _ = await self.session.lookupCustomTarget(target)
            guard !Task.isCancelled, self.settings.defaultAppsEnabled else { return }
            self.openPicker(forTarget: target)
        }
    }

    // MARK: - Picker Data

    var activePickerTitle: String {
        switch pickerSubject {
        case .role(let roleID):
            DefaultAppsCatalog.roles.first { $0.id == roleID }?.title ?? String(localized: "Default Apps")
        case .target(let target):
            target.displayName
        case nil:
            String(localized: "Default Apps")
        }
    }

    var activePickerCurrentApp: DefaultAppDescriptor? {
        switch pickerSubject {
        case .role(let roleID):
            session.roleSummaries.first { $0.role.id == roleID }?.primaryApp
        case .target(let target):
            session.associationsByID[target.id]?.currentApp
        case nil:
            nil
        }
    }

    var activePickerCandidates: [DefaultAppDescriptor] {
        switch pickerSubject {
        case .role(let roleID):
            session.roleSummaries.first { $0.role.id == roleID }?.candidates ?? []
        case .target(let target):
            session.associationsByID[target.id]?.candidates ?? []
        case nil:
            []
        }
    }

    // MARK: - Mutations

    func applyCandidate(_ app: DefaultAppDescriptor) {
        guard settings.defaultAppsEnabled, let subject = pickerSubject else { return }
        switch subject {
        case .role(let roleID):
            guard let summary = session.roleSummaries.first(where: { $0.role.id == roleID }) else {
                return
            }
            applyRole(summary, newApp: app, shouldDismiss: dismissOnPick)
        case .target(let target):
            applySingleTarget(target, newApp: app, shouldDismiss: dismissOnPick)
        }
    }

    func applyCandidateDirectly(forRole summary: DefaultAppRoleSummary, app: DefaultAppDescriptor) {
        guard settings.defaultAppsEnabled else { return }
        applyRole(summary, newApp: app, shouldDismiss: false)
    }

    func applyCandidateDirectly(forTarget target: DefaultAppTarget, app: DefaultAppDescriptor) {
        guard settings.defaultAppsEnabled else { return }
        applySingleTarget(target, newApp: app, shouldDismiss: false)
    }

    func chooseOtherAppForActivePicker() {
        guard settings.defaultAppsEnabled, pickerSubject != nil else { return }
        // Hide palette briefly so NSOpenPanel stays cleanly interactive without focus fights.
        let chosen = DefaultAppsService.chooseApplication(
            title: String(localized: "Choose Default App for \(activePickerTitle)"))
        guard let chosen else { return }
        applyCandidate(chosen)
    }

    func copyIdentifier(for target: DefaultAppTarget) {
        let text =
            session.associationsByID[target.id]?.technicalIdentifier
            ?? target.badgeLabel
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        core.showMessage(String(localized: "Copied \(text)"), tone: .success)
    }

    func undoLastChange() {
        guard settings.defaultAppsEnabled, session.undoStack.canUndo else { return }
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            guard let batch = await self.session.undoLastChange(), !Task.isCancelled else { return }
            let succeeded = batch.succeededItems.count
            if batch.failedItems.isEmpty {
                self.core.showMessage(
                    String(localized: "Restored \(succeeded) default handlers"), tone: .success)
            } else {
                self.core.showMessage(
                    String(localized: "Restored \(succeeded) handlers; \(batch.failedItems.count) refused"),
                    tone: .danger)
            }
        }
    }

    // MARK: - Private helpers

    private func dismissPalette() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
    }

    private func preloadBrowserRole() {
        guard !session.hasLoaded else { return }
        let targets = DefaultAppsCatalog.webBrowserRole.targets
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            for target in targets {
                if Task.isCancelled { return }
                _ = await self.session.lookupCustomTarget(target)
            }
        }
    }

    private func applySingleTarget(
        _ target: DefaultAppTarget,
        newApp: DefaultAppDescriptor,
        shouldDismiss: Bool
    ) {
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            let batch = await self.session.apply(
                title: "\(target.displayName) → \(newApp.name)",
                targets: [target],
                newApp: newApp)
            guard !Task.isCancelled else { return }
            self.reportBatchHUD(
                batch,
                successMessage: String(localized: "\(target.displayName) set to \(newApp.name)"),
                unchangedMessage: String(localized: "\(newApp.name) is already the default"),
                shouldDismiss: shouldDismiss)
        }
    }

    private func applyRole(
        _ summary: DefaultAppRoleSummary,
        newApp: DefaultAppDescriptor,
        shouldDismiss: Bool
    ) {
        let changing = summary.changingTargets(to: newApp)
        guard !changing.isEmpty else {
            core.showMessage(
                String(localized: "\(newApp.name) is already the default for \(summary.role.title)"),
                tone: .neutral)
            if shouldDismiss { dismissPalette() }
            return
        }

        let needsConfirmation = summary.role.id != .webBrowser && changing.count > 1
        actionTask?.cancel()
        actionTask = Task { [weak self] in
            guard let self else { return }
            if needsConfirmation {
                let preview = changing.prefix(6).map(\.badgeLabel).joined(separator: ", ")
                    + (changing.count > 6 ? "…" : "")
                let confirmed = await self.core.confirm(
                    title: String(localized: "Change \(changing.count) types to \(newApp.name)?"),
                    message: String(localized: "Updates \(preview). You can undo this change."),
                    symbol: summary.role.sfSymbol,
                    confirmTitle: String(localized: "Change All"),
                    tone: .neutral,
                    confirmRole: .standard)
                guard confirmed, !Task.isCancelled else { return }
            }
            let batch = await self.session.apply(
                title: "\(summary.role.title) → \(newApp.name)",
                targets: summary.role.targets,
                newApp: newApp)
            guard !Task.isCancelled else { return }
            self.reportBatchHUD(
                batch,
                successMessage: String(localized: "\(summary.role.title) set to \(newApp.name)"),
                unchangedMessage: String(localized: "\(newApp.name) is already the default"),
                shouldDismiss: shouldDismiss)
        }
    }

    private func reportBatchHUD(
        _ batch: DefaultAppChangeBatch,
        successMessage: String,
        unchangedMessage: String,
        shouldDismiss: Bool
    ) {
        if batch.items.isEmpty {
            core.showMessage(unchangedMessage, tone: .neutral)
        } else if batch.failedItems.isEmpty {
            core.showMessage(successMessage, tone: .success)
            if shouldDismiss {
                dismissPalette()
            } else if core.palette.canGoBack {
                _ = core.palette.pop(preservingSelection: true)
            }
        } else if !batch.succeededItems.isEmpty {
            core.showMessage(
                String(
                    localized: "Updated \(batch.succeededItems.count); \(batch.failedItems.count) refused by macOS"),
                tone: .danger)
        } else {
            let reason = batch.failedItems.first?.errorDescription ?? String(localized: "Refused by macOS")
            core.showMessage(reason, tone: .danger)
        }
    }
}
