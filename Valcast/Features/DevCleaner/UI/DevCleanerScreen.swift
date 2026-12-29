import SwiftUI

struct DevCleanerScreen: PaletteScreen {
    let coordinator: DevCleanerCoordinator
    let query: String

    var rows: [DevCacheEntry] {
        DevCacheCatalog.filtered(coordinator.session.entries, query: query)
    }

    var primaryActionTitle: String { String(localized: "Move to Trash") }

    private func entry(at selection: Int) -> DevCacheEntry? {
        let rows = rows
        return rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasPrimaryAction(at selection: Int) -> Bool { entry(at: selection) != nil }
    func hasActions(at selection: Int) -> Bool { entry(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let item = entry(at: selection) else { return nil }
        return PopoverMenuContent(
            header: item.target.name,
            items: [
                PopoverMenuItem(
                    title: String(localized: "Move to Trash"), systemImage: "trash", shortcut: "↵",
                    isDestructive: true
                ) {
                    coordinator.clean(item)
                },
                PopoverMenuItem(
                    title: String(localized: "Show in Finder"), systemImage: "folder", shortcut: "⌘↵"
                ) {
                    coordinator.reveal(item)
                },
                PopoverMenuItem(
                    title: String(localized: "Rescan Caches"), systemImage: "arrow.clockwise",
                    startsSection: true, shortcut: "⌘R"
                ) {
                    Task { await coordinator.session.scan() }
                },
                PopoverMenuItem(
                    title: String(localized: "Clean All Caches"), systemImage: "trash.fill",
                    startsSection: true, isDestructive: true
                ) {
                    coordinator.cleanAll(rows)
                }
            ])
    }

    func activate(at selection: Int) {
        guard let item = entry(at: selection) else { return }
        coordinator.clean(item)
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = entry(at: selection) else { return false }
        coordinator.reveal(item)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if shortcut == .restart {
            Task { await coordinator.session.scan() }
            return true
        }
        return false
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(
            DevCleanerListView(
                coordinator: coordinator, rows: rows, selection: selection, scroll: scroll,
                activate: { activate(at: $0) }))
    }
}

private struct DevCleanerListView: View {
    @Environment(\.metrics) private var metrics
    let coordinator: DevCleanerCoordinator
    let rows: [DevCacheEntry]
    let selection: Int
    let scroll: ScrollIntent
    let activate: (Int) -> Void

    var body: some View {
        VStack(spacing: 0) {
            if !rows.isEmpty {
                let total = DevCacheCatalog.totalBytes(of: rows)
                let formatted = Int64(clamping: total).formatted(.byteCount(style: .file))
                HStack {
                    Text("\(rows.count) developer caches")
                        .font(metrics.typography.sectionHeader)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Text("\(formatted) reclaimable")
                        .font(metrics.typography.rowTrailing.monospacedDigit())
                        .foregroundStyle(.secondary)
                }
                .padding(.horizontal, metrics.spacing.lg)
                .padding(.vertical, metrics.spacing.sm)
                Divider().overlay(Theme.Colors.separator)
            }
            Group {
                if rows.isEmpty {
                    if coordinator.session.isScanning {
                        VStack(spacing: metrics.spacing.sm) {
                            ProgressView().controlSize(.small)
                            Text("Scanning developer caches…")
                                .font(metrics.typography.rowTrailing)
                                .foregroundStyle(.secondary)
                        }
                        .frame(maxWidth: .infinity, maxHeight: .infinity)
                    } else {
                        EmptyResults(text: String(localized: "No developer caches found"))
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
                            title: item.target.name,
                            detail: "\(item.target.category) · \(item.formattedSize())",
                            selected: selected
                        ) {
                            IconTile(symbol: item.target.symbol, tint: .orange)
                        }
                    }
                }
            }
        }
        .task { await coordinator.session.scan() }
    }
}
