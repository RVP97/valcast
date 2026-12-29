import SwiftUI

struct LocalServersScreen: PaletteScreen {
    let coordinator: ProcessesCoordinator
    let query: String

    var rows: [LocalServerEntry] {
        LocalServerRanking.filtered(coordinator.localServers.entries, query: query)
    }

    var primaryActionTitle: String { String(localized: "Open in Browser") }

    private func entry(at selection: Int) -> LocalServerEntry? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasPrimaryAction(at selection: Int) -> Bool { entry(at: selection) != nil }
    func hasActions(at selection: Int) -> Bool { entry(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let item = entry(at: selection) else { return nil }
        var items: [PopoverMenuItem] = [
            PopoverMenuItem(
                title: String(localized: "Open in Browser"), systemImage: "safari", shortcut: "↵"
            ) {
                coordinator.openLocalServer(item)
            },
            PopoverMenuItem(
                title: String(localized: "Copy URL"), systemImage: "link", shortcut: "⌘↵"
            ) {
                coordinator.copyLocalServerURL(item)
            },
            PopoverMenuItem(
                title: String(localized: "Refresh"), systemImage: "arrow.clockwise",
                startsSection: true, shortcut: "⌘R"
            ) {
                Task { await coordinator.localServers.refresh() }
            }
        ]
        if !item.process.isProtected {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Free Port"), systemImage: "bolt.horizontal",
                    startsSection: true, shortcut: "⌃⇧Q", isDestructive: true
                ) {
                    coordinator.freePort(item.process, port: item.port)
                })
        }
        items.append(
            PopoverMenuItem(
                title: String(localized: "Copy PID"), systemImage: "number", shortcut: "⌃⌘C"
            ) {
                coordinator.copyPID(item.process)
            })
        return PopoverMenuContent(header: "\(item.portLabel) · \(item.process.name)", items: items)
    }

    func activate(at selection: Int) {
        guard let item = entry(at: selection) else { return }
        coordinator.openLocalServer(item)
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = entry(at: selection) else { return false }
        coordinator.copyLocalServerURL(item)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if shortcut == .restart {
            Task { await coordinator.localServers.refresh() }
            return true
        }
        guard let item = entry(at: selection) else { return false }
        switch shortcut {
        case .quit, .forceQuit:
            coordinator.freePort(item.process, port: item.port)
            return true
        case .copyPath:
            coordinator.copyPID(item.process)
            return true
        default: return false
        }
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            LocalServersListView(
                coordinator: coordinator, rows: rows, selection: selection, scroll: scroll,
                activate: { activate(at: $0) }))
    }
}

private struct LocalServersListView: View {
    @Environment(\.metrics) private var metrics
    let coordinator: ProcessesCoordinator
    let rows: [LocalServerEntry]
    let selection: Int
    let scroll: ScrollIntent
    let activate: (Int) -> Void

    var body: some View {
        Group {
            if rows.isEmpty {
                if coordinator.localServers.isLoading {
                    VStack(spacing: metrics.spacing.sm) {
                        ProgressView().controlSize(.small)
                        Text("Scanning local ports…")
                            .font(metrics.typography.rowTrailing)
                            .foregroundStyle(.secondary)
                    }
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
                } else {
                    EmptyResults(text: String(localized: "No local servers listening"))
                }
            } else {
                PaletteRowList(
                    items: rows,
                    selectedID: rows.indices.contains(selection) ? rows[selection].id : nil,
                    scroll: scroll,
                    onActivate: { item in
                        if let index = rows.firstIndex(of: item) { activate(index) }
                    }
                ) { item, selected in
                    PaletteListRow(
                        title: "\(item.portLabel)  \(item.process.name)",
                        detail: detailText(for: item),
                        selected: selected
                    ) {
                        IconTile(symbol: CommandID.localServers.sfSymbol, tint: CommandID.localServers.tint)
                    }
                }
            }
        }
        .task { await coordinator.localServers.refresh() }
    }

    private func detailText(for item: LocalServerEntry) -> String {
        var parts = ["PID \(item.process.pid)"]
        if let mem = item.process.memory {
            parts.append(ProcessFormatting.memory(mem, locale: .current))
        }
        parts.append(item.urlString)
        return parts.joined(separator: " · ")
    }
}
