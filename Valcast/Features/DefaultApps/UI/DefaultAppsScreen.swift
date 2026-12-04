import SwiftUI

/// Palette screen to search any role, file extension, UTType, or URL scheme and change its handler.
struct DefaultAppsScreen: PaletteScreen {
    let coordinator: DefaultAppsCoordinator
    let query: String
    let select: (Int) -> Void

    var rows: [DefaultAppsSearch.PaletteRow] {
        DefaultAppsSearch.paletteRows(
            roles: coordinator.session.roleSummaries,
            associations: coordinator.session.orderedAssociations,
            query: query)
    }

    var primaryActionTitle: String {
        String(localized: "Choose App")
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
        case .role(let summary):
            coordinator.openPicker(forRole: summary.role.id)
        case .association(let assoc):
            coordinator.openPicker(forTarget: assoc.target)
        case .customLookup(let target):
            coordinator.lookupAndOpenPicker(forCustomTarget: target)
        case .candidateApp, .chooseOtherApp:
            break
        case .openInSettings:
            coordinator.openSettings()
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
        case .role(let summary):
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Choose Default App…"),
                    systemImage: "arrow.triangle.2.circlepath",
                    shortcut: "↵"
                ) { coordinator.openPicker(forRole: summary.role.id) })

            let topCandidates = summary.candidates.prefix(5)
            for (index, app) in topCandidates.enumerated() {
                menuItems.append(
                    PopoverMenuItem(
                        title: String(localized: "Set to \(app.name)"),
                        systemImage: app == summary.primaryApp && !summary.isMixed
                            ? "checkmark.circle.fill" : "app.badge.checkmark",
                        startsSection: index == 0
                    ) { coordinator.applyCandidateDirectly(forRole: summary, app: app) })
            }

            appendSharedMenuItems(to: &menuItems)
            return PopoverMenuContent(header: summary.role.title, items: menuItems)

        case .association(let assoc):
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Choose Default App…"),
                    systemImage: "arrow.triangle.2.circlepath",
                    shortcut: "↵"
                ) { coordinator.openPicker(forTarget: assoc.target) })

            let topCandidates = assoc.candidates.prefix(5)
            for (index, app) in topCandidates.enumerated() {
                menuItems.append(
                    PopoverMenuItem(
                        title: String(localized: "Set to \(app.name)"),
                        systemImage: assoc.isHandled(by: app)
                            ? "checkmark.circle.fill" : "app.badge.checkmark",
                        startsSection: index == 0
                    ) { coordinator.applyCandidateDirectly(forTarget: assoc.target, app: app) })
            }

            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Copy Identifier"),
                    systemImage: "doc.on.doc",
                    startsSection: true
                ) { coordinator.copyIdentifier(for: assoc.target) })

            appendSharedMenuItems(to: &menuItems)
            return PopoverMenuContent(header: assoc.target.displayName, items: menuItems)

        case .customLookup(let target):
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Inspect & Choose App"),
                    systemImage: "magnifyingglass",
                    shortcut: "↵"
                ) { coordinator.lookupAndOpenPicker(forCustomTarget: target) })
            appendSharedMenuItems(to: &menuItems)
            return PopoverMenuContent(header: target.displayName, items: menuItems)

        case .candidateApp, .chooseOtherApp, .openInSettings:
            return nil
        }
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        if coordinator.session.isLoading, !coordinator.session.hasLoaded {
            return AnyView(EmptyResults(text: String(localized: "Loading default apps…")))
        }
        let items = rows
        guard !items.isEmpty else {
            return AnyView(
                EmptyResults(
                    text: String(localized: "Type an extension (.json), UTI, or scheme (mailto:)")))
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
                rowView(for: item, selected: selected)
            })
    }

    @ViewBuilder
    private func rowView(for row: DefaultAppsSearch.PaletteRow, selected: Bool) -> some View {
        switch row {
        case .role(let summary):
            PaletteListRow(
                title: summary.role.title,
                detail: roleDetail(summary),
                trailing: roleTrailing(summary),
                selected: selected
            ) {
                if let app = summary.primaryApp, !summary.isMixed {
                    EntryIconView(
                        source: .file(stamp: FileIconStamp.value(for: app.url)),
                        fileURL: app.url)
                } else {
                    IconTile(symbol: summary.role.sfSymbol, tint: .blue)
                }
            }

        case .association(let assoc):
            PaletteListRow(
                title: assoc.target.displayName,
                detail: "\(assoc.target.subtitle) · \(assoc.technicalIdentifier)",
                trailing: assoc.currentApp?.name ?? String(localized: "None"),
                selected: selected
            ) {
                if let app = assoc.currentApp {
                    EntryIconView(
                        source: .file(stamp: FileIconStamp.value(for: app.url)),
                        fileURL: app.url)
                } else {
                    IconTile(symbol: assoc.target.category.sfSymbol, tint: .graphite)
                }
            }

        case .customLookup(let target):
            PaletteListRow(
                title: String(localized: "Inspect \(target.displayName)"),
                detail: target.subtitle,
                trailing: String(localized: "Custom"),
                selected: selected
            ) {
                IconTile(symbol: "magnifyingglass", tint: .cyan)
            }

        case .candidateApp, .chooseOtherApp, .openInSettings:
            EmptyView()
        }
    }

    private func roleDetail(_ summary: DefaultAppRoleSummary) -> String {
        if summary.isMixed {
            let count = summary.breakdown.count
            return String(localized: "Mixed across \(count) apps · \(summary.role.subtitle)")
        }
        return summary.role.subtitle
    }

    private func roleTrailing(_ summary: DefaultAppRoleSummary) -> String {
        if summary.isMixed {
            if let primary = summary.primaryApp {
                return String(localized: "Mixed (\(primary.name))")
            }
            return String(localized: "Mixed")
        }
        return summary.primaryApp?.name ?? String(localized: "None")
    }

    private func appendSharedMenuItems(to menuItems: inout [PopoverMenuItem]) {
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
                title: String(localized: "Open Default Apps Settings"),
                systemImage: "gearshape",
                startsSection: coordinator.session.undoStack.latestUndoable == nil,
                shortcut: "⌘↵"
            ) { coordinator.openSettings() })
    }
}
