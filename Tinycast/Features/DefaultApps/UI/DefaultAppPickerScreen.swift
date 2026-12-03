import AppKit
import SwiftUI

/// Inline palette switcher listing candidate apps for a chosen role, extension, UTType, or scheme.
struct DefaultAppPickerScreen: PaletteScreen {
    let coordinator: DefaultAppsCoordinator
    let query: String
    let select: (Int) -> Void

    var rows: [DefaultAppsSearch.PaletteRow] {
        DefaultAppsSearch.candidateRows(
            candidates: coordinator.activePickerCandidates,
            currentApp: coordinator.activePickerCurrentApp,
            query: query,
            includeChooseOther: true)
    }

    var primaryActionTitle: String {
        String(localized: "Set Default")
    }

    private func item(at selection: Int) -> DefaultAppsSearch.PaletteRow? {
        let current = rows
        return current.indices.contains(selection) ? current[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        item(at: selection) != nil
    }

    func hasActions(at selection: Int) -> Bool {
        item(at: selection) != nil
    }

    func activate(at selection: Int) {
        guard let row = item(at: selection) else { return }
        switch row {
        case .candidateApp(let app, _, _):
            coordinator.applyCandidate(app)
        case .chooseOtherApp:
            coordinator.chooseOtherAppForActivePicker()
        case .openInSettings:
            coordinator.openSettings()
        case .role, .association, .customLookup:
            break
        }
    }

    func secondary(at selection: Int) -> Bool {
        coordinator.openSettings()
        return true
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let row = item(at: selection) else { return nil }
        var menuItems: [PopoverMenuItem] = []

        switch row {
        case .candidateApp(let app, _, _):
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Set as Default"),
                    systemImage: "checkmark.circle.fill",
                    shortcut: "↵"
                ) { coordinator.applyCandidate(app) })
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Reveal in Finder"),
                    systemImage: "folder"
                ) { NSWorkspace.shared.activateFileViewerSelecting([app.url]) })
        case .chooseOtherApp:
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Choose Other App…"),
                    systemImage: "app.badge.plus",
                    shortcut: "↵"
                ) { coordinator.chooseOtherAppForActivePicker() })
        default:
            break
        }

        if let latest = coordinator.session.undoStack.latestUndoable {
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Undo \(latest.title)"),
                    systemImage: "arrow.uturn.backward",
                    startsSection: true
                ) { coordinator.undoLastChange() })
        }
        menuItems.append(
            PopoverMenuItem(
                title: String(localized: "Browse All Default Apps"),
                systemImage: "square.grid.2x2",
                startsSection: coordinator.session.undoStack.latestUndoable == nil
            ) { coordinator.showDefaultApps() })
        menuItems.append(
            PopoverMenuItem(
                title: String(localized: "Open Default Apps Settings"),
                systemImage: "gearshape",
                shortcut: "⌘↵"
            ) { coordinator.openSettings() })

        return PopoverMenuContent(header: coordinator.activePickerTitle, items: menuItems)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let items = rows
        guard !items.isEmpty else {
            return AnyView(
                EmptyResults(
                    text: String(localized: "No matching applications registered for \(coordinator.activePickerTitle)")))
        }
        let selectedID = items.indices.contains(selection) ? items[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: items, selectedID: selectedID, scroll: scroll,
                onActivate: { item in
                    if let index = items.firstIndex(of: item) {
                        select(index)
                        activate(at: index)
                    }
                }
            ) { item, selected in
                switch item {
                case .candidateApp(let app, let isCurrent, let label):
                    PaletteListRow(
                        title: label,
                        detail: app.bundleID ?? app.bundlePath,
                        trailing: isCurrent ? String(localized: "Current") : nil,
                        selected: selected
                    ) {
                        EntryIconView(
                            source: .file(stamp: FileIconStamp.value(for: app.url)),
                            fileURL: app.url)
                    }
                case .chooseOtherApp:
                    PaletteListRow(
                        title: String(localized: "Choose Other App…"),
                        detail: String(localized: "Select any application from /Applications"),
                        trailing: nil,
                        selected: selected
                    ) {
                        IconTile(symbol: "plus.app.fill", tint: .blue)
                    }
                default:
                    EmptyView()
                }
            })
    }
}
