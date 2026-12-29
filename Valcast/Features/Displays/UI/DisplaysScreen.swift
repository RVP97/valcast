import AppKit
import SwiftUI

@MainActor
@Observable
final class DisplaysSession {
    private(set) var modes: [DisplayModeOption] = []

    func refresh() {
        modes = DisplayModeService.listModes()
    }
}

@MainActor
final class DisplaysCoordinator {
    let session = DisplaysSession()
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func show() {
        session.refresh()
        paletteCoordinator.togglePalette(mode: .displays)
    }

    /// Applies for the session first so an unreadable mode automatically reverts if unconfirmed.
    func apply(_ mode: DisplayModeOption) {
        let previous = DisplayModeService.currentMode(for: mode.displayID)
        guard DisplayModeService.apply(mode, permanent: false) else {
            core.showMessage(String(localized: "Couldn't switch display resolution"), tone: .danger)
            return
        }
        session.refresh()
        Task { [weak self] in
            let revertTask = Task { [weak self] in
                try? await Task.sleep(for: .seconds(15))
                guard !Task.isCancelled else { return }
                if let previous {
                    _ = DisplayModeService.apply(previous, to: mode.displayID, permanent: false)
                    self?.session.refresh()
                }
            }
            guard let self else {
                revertTask.cancel()
                return
            }
            let keep = await self.core.confirm(
                title: String(localized: "Keep \(mode.resolutionText)?"),
                message: String(
                    localized:
                        "Reverts automatically after 15 seconds if you don't confirm."
                ),
                symbol: "display",
                confirmTitle: String(localized: "Keep Resolution"),
                tone: .neutral,
                confirmRole: .standard,
                dismissTitle: String(localized: "Revert"))
            revertTask.cancel()
            if keep {
                _ = DisplayModeService.apply(mode, permanent: true)
                self.core.showMessage(String(localized: "\(mode.displayName): \(mode.title)"))
            } else if let previous {
                _ = DisplayModeService.apply(previous, to: mode.displayID, permanent: false)
                self.core.showMessage(String(localized: "Reverted display resolution"), tone: .neutral)
            }
            self.session.refresh()
        }
    }

    func toggleMirroring() {
        guard let mirrored = DisplayModeService.toggleMirroring(permanent: false) else {
            core.showMessage(String(localized: "Connect two displays to toggle mirroring"), tone: .neutral)
            return
        }
        session.refresh()
        core.showMessage(
            mirrored
                ? String(localized: "Display Mirroring Enabled")
                : String(localized: "Extended Display Mode Enabled"))
    }
}

struct DisplaysScreen: PaletteScreen {
    let coordinator: DisplaysCoordinator
    let query: String

    var rows: [DisplayModeOption] {
        DisplayModeCatalog.filtered(coordinator.session.modes, query: query)
    }

    var primaryActionTitle: String { String(localized: "Switch Resolution") }

    private func mode(at selection: Int) -> DisplayModeOption? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasPrimaryAction(at selection: Int) -> Bool { mode(at: selection) != nil }
    func hasActions(at selection: Int) -> Bool { true }

    func actions(at selection: Int) -> PopoverMenuContent? {
        var items: [PopoverMenuItem] = []
        if let option = mode(at: selection) {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Switch Resolution"), systemImage: "display", shortcut: "↵"
                ) {
                    coordinator.apply(option)
                })
        }
        if DisplayModeService.canToggleMirroring() {
            items.append(
                PopoverMenuItem(
                    title: DisplayModeService.isMirrored()
                        ? String(localized: "Stop Mirroring Displays")
                        : String(localized: "Mirror Displays"),
                    systemImage: "rectangle.on.rectangle",
                    startsSection: !items.isEmpty
                ) {
                    coordinator.toggleMirroring()
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Refresh Displays"), systemImage: "arrow.clockwise",
                startsSection: !items.isEmpty, shortcut: "⌘R"
            ) {
                coordinator.session.refresh()
            })
        return PopoverMenuContent(
            header: mode(at: selection)?.displayName ?? String(localized: "Displays"), items: items)
    }

    func activate(at selection: Int) {
        guard let option = mode(at: selection) else { return }
        coordinator.apply(option)
    }

    func secondary(at selection: Int) -> Bool {
        guard DisplayModeService.canToggleMirroring() else { return false }
        coordinator.toggleMirroring()
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .restart else { return false }
        coordinator.session.refresh()
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            DisplaysListView(
                coordinator: coordinator, rows: rows, selection: selection, scroll: scroll,
                activate: { activate(at: $0) }))
    }
}

private struct DisplaysListView: View {
    let coordinator: DisplaysCoordinator
    let rows: [DisplayModeOption]
    let selection: Int
    let scroll: ScrollIntent
    let activate: (Int) -> Void

    var body: some View {
        Group {
            if rows.isEmpty {
                EmptyResults(text: String(localized: "No display resolutions found"))
            } else {
                PaletteRowList(
                    items: rows,
                    selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    scroll: scroll,
                    onActivate: { option in
                        if let index = rows.firstIndex(of: option) { activate(index) }
                    }
                ) { option, selected in
                    PaletteListRow(
                        title: option.title,
                        detail: option.detail,
                        selected: selected
                    ) {
                        IconTile(
                            symbol: option.isCurrent ? "checkmark.circle.fill" : "display",
                            tint: option.isCurrent ? .green : .blue)
                    }
                }
            }
        }
        .onAppear { coordinator.session.refresh() }
    }
}
