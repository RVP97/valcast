import AppKit

/// Reads the frontmost app's menu bar via `AXMenuAccess` and displays its grouped keyboard shortcuts.
@MainActor
final class CheatSheetCoordinator {
    private let panel = CheatSheetPanelController()
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    private var loadTask: Task<Void, Never>?

    init(paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func toggle() {
        if panel.isVisible {
            panel.dismiss()
            return
        }
        guard Permissions.isAccessibilityTrusted() else {
            paletteCoordinator.hidePalette(restoreFocus: true)
            core.showMessage(
                String(localized: "Grant Accessibility permission to inspect app shortcuts"),
                tone: .neutral)
            Permissions.ensureAccessibility()
            return
        }
        guard let target = paletteCoordinator.targetApp,
            target.processIdentifier != ProcessInfo.processInfo.processIdentifier
        else {
            core.showMessage(String(localized: "No active application to inspect"), tone: .neutral)
            return
        }
        let pid = target.processIdentifier
        let appName = target.localizedName ?? String(localized: "Application")
        let icon = target.icon
        paletteCoordinator.hidePalette(restoreFocus: false)

        loadTask?.cancel()
        loadTask = Task { [weak self] in
            let nodes = await Self.scanMenuBar(pid: pid)
            guard !Task.isCancelled, let self else { return }
            let groups = ShortcutCheatSheet.build(from: nodes)
            guard !groups.isEmpty else {
                self.core.showMessage(
                    String(localized: "No keyboard shortcuts found for \(appName)"),
                    tone: .neutral)
                return
            }
            self.panel.show(
                appName: appName,
                appIcon: icon,
                groups: groups,
                metrics: self.core.settings.interfaceSize.metrics
            ) { [weak self] entry in
                self?.invoke(entry, in: target)
            }
        }
    }

    private func invoke(_ entry: CheatSheetEntry, in app: NSRunningApplication) {
        app.activate()
        let pid = app.processIdentifier
        Task {
            try? await Task.sleep(for: .milliseconds(80))
            await Self.pressMenuItem(pid: pid, path: entry.path, title: entry.rawTitle)
        }
    }

    @concurrent private static func scanMenuBar(pid: pid_t) async -> [MenuTreeNode] {
        let app = AXMenuAccess.application(for: pid)
        let deadline = ContinuousClock.now + AXMenuAccess.walkBudget
        return AXMenuAccess.readTopLevel(in: app, deadline: deadline)
    }

    @concurrent private static func pressMenuItem(
        pid: pid_t, path: [String], title: String
    ) async {
        let app = AXMenuAccess.application(for: pid)
        guard let leaf = AXMenuAccess.resolveLeaf(in: app, path: path, title: title),
            AXMenuAccess.isActionable(leaf)
        else { return }
        _ = AXMenuAccess.press(leaf)
    }
}
