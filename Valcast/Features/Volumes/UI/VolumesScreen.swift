import SwiftUI

struct VolumesScreen: PaletteScreen {
    let coordinator: VolumesCoordinator
    let query: String

    var rows: [MountedVolume] {
        MountedVolumeFilter.ejectable(coordinator.session.volumes, query: query)
    }

    var primaryActionTitle: String { String(localized: "Eject Volume") }

    private func volume(at selection: Int) -> MountedVolume? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasPrimaryAction(at selection: Int) -> Bool { volume(at: selection) != nil }
    func hasActions(at selection: Int) -> Bool { true }

    func actions(at selection: Int) -> PopoverMenuContent? {
        var items: [PopoverMenuItem] = []
        if let vol = volume(at: selection) {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Eject Volume"), systemImage: "eject.fill", shortcut: "↵"
                ) {
                    coordinator.eject(vol)
                })
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Open in Finder"), systemImage: "folder", shortcut: "⌘↵"
                ) {
                    coordinator.reveal(vol)
                })
        }
        if !rows.isEmpty {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Eject All Volumes"), systemImage: "eject.circle.fill",
                    startsSection: !items.isEmpty
                ) {
                    coordinator.ejectAll()
                })
        }
        items.append(
            PopoverMenuItem(
                title: coordinator.autoEjectOnSleep
                    ? String(localized: "Disable Auto-Eject on Sleep")
                    : String(localized: "Enable Auto-Eject on Sleep"),
                systemImage: "moon.zzz.fill",
                startsSection: !items.isEmpty
            ) {
                coordinator.toggleAutoEjectOnSleep()
            })
        items.append(
            PopoverMenuItem(
                title: String(localized: "Refresh"), systemImage: "arrow.clockwise", shortcut: "⌘R"
            ) {
                Task { await coordinator.session.refresh() }
            })
        return PopoverMenuContent(
            header: volume(at: selection)?.name ?? String(localized: "Volumes"), items: items)
    }

    func activate(at selection: Int) {
        guard let vol = volume(at: selection) else { return }
        coordinator.eject(vol)
    }

    func secondary(at selection: Int) -> Bool {
        guard let vol = volume(at: selection) else { return false }
        coordinator.reveal(vol)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        guard shortcut == .restart else { return false }
        Task { await coordinator.session.refresh() }
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            VolumesListView(
                coordinator: coordinator, rows: rows, selection: selection, scroll: scroll,
                activate: { activate(at: $0) }))
    }
}

private struct VolumesListView: View {
    let coordinator: VolumesCoordinator
    let rows: [MountedVolume]
    let selection: Int
    let scroll: ScrollIntent
    let activate: (Int) -> Void

    var body: some View {
        Group {
            if rows.isEmpty {
                EmptyResults(text: String(localized: "No external volumes or disk images mounted"))
            } else {
                PaletteRowList(
                    items: rows,
                    selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    scroll: scroll,
                    onActivate: { vol in
                        if let index = rows.firstIndex(of: vol) { activate(index) }
                    }
                ) { vol, selected in
                    PaletteListRow(
                        title: vol.name,
                        detail: vol.formattedSpace(),
                        selected: selected
                    ) {
                        IconTile(
                            symbol: vol.isRemovable ? "externaldrive.fill" : "opticaldiscdrive.fill",
                            tint: .gray)
                    }
                }
            }
        }
        .task { await coordinator.session.refresh() }
    }
}
