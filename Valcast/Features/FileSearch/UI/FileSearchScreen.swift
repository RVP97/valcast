import AppKit
import SwiftUI

struct FileSearchScreen: PaletteScreen {
    let session: FileSearchSession
    let core: AppCore
    let vm: PaletteState
    let openActions: () -> Void

    private var metrics: InterfaceMetrics { core.settings.interfaceSize.metrics }

    var rows: [FileSearchResult] { session.results }

    private var isShowingRecents: Bool {
        vm.query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
    }

    private var listTitle: String {
        if let scoped = vm.fileSearchFolderScope {
            let path = Self.abbreviate(scoped.path)
            return isShowingRecents ? path : String(localized: "Results in \(scoped.lastPathComponent)")
        }
        return isShowingRecents ? String(localized: "Recent") : String(localized: "Results")
    }

    private static func abbreviate(_ path: String) -> String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if path == home { return "~" }
        guard path.hasPrefix(home + "/") else { return path }
        return "~" + path.dropFirst(home.count)
    }

    private var indexer: FileIndexer { core.fileIndexer }

    private var needsAccess: Bool { indexer.status == .needsAccess }

    private var canRebuildFromEmpty: Bool {
        !indexer.hasIndex && (indexer.status == .failed || indexer.status == .off)
    }

    /// ↵ on the access or empty-index hint runs the one action that can fix it.
    var actsWithoutRows: Bool { needsAccess || canRebuildFromEmpty }

    var primaryActionTitle: String {
        if needsAccess { return String(localized: "Open Privacy Settings") }
        if canRebuildFromEmpty { return String(localized: "Rebuild Index") }
        let selectedCount = vm.fileSearchSelectedIDs.count
        if selectedCount > 1 { return String(localized: "Open \(selectedCount) Items") }
        guard let result = result(at: vm.selection) else { return String(localized: "Open File") }
        return result.isDirectory ? String(localized: "Open Folder") : String(localized: "Open File")
    }

    private func result(at selection: Int) -> FileSearchResult? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func hasActions(at selection: Int) -> Bool { result(at: selection) != nil }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let result = result(at: selection) else { return nil }
        let batch = core.fileSearchCoordinator.selectedResults(fallback: result)
        if batch.count > 1 {
            return FileSearchActionsMenu.batchContent(results: batch, core: core)
        }
        return FileSearchActionsMenu.content(
            result: result, core: core, target: vm.pasteTarget, inFileSearch: true)
    }

    func tab(at selection: Int, backwards: Bool) -> Bool {
        if backwards {
            return core.fileSearchCoordinator.popFolderScope()
        }
        guard let result = result(at: selection), result.isDirectory else { return false }
        core.fileSearchCoordinator.enterFolderScope(result.url)
        return true
    }

    func activate(at selection: Int) {
        if needsAccess {
            core.fileSearchCoordinator.openFullDiskAccessSettings()
            return
        }
        if canRebuildFromEmpty {
            core.fileSearchCoordinator.rebuildIndex()
            return
        }
        guard let result = result(at: selection) else { return }
        let batch = core.fileSearchCoordinator.selectedResults(fallback: result)
        if batch.count > 1 {
            core.fileSearchCoordinator.openMany(batch)
            return
        }
        core.fileSearchCoordinator.open(result)
    }

    func secondary(at selection: Int) -> Bool {
        guard let result = result(at: selection) else { return false }
        core.fileSearchCoordinator.showInFinder(result)
        return true
    }

    func perform(_ shortcut: PaletteShortcut, at selection: Int) -> Bool {
        if case .favoriteSlot(let index) = shortcut {
            guard rows.indices.contains(index) else { return false }
            core.fileSearchCoordinator.open(rows[index])
            return true
        }
        guard let result = result(at: selection) else { return false }
        let batch = core.fileSearchCoordinator.selectedResults(fallback: result)
        if batch.count > 1 {
            return FileSearchActionsMenu.performBatch(shortcut, results: batch, core: core)
        }
        return FileSearchActionsMenu.perform(shortcut, result: result, core: core)
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        AnyView(content(selection: selection, scroll: scroll))
    }

    @ViewBuilder
    private func content(selection: Int, scroll: ScrollIntent) -> some View {
        if rows.isEmpty {
            emptyState
        } else {
            let selected = result(at: selection)
            HStack(spacing: 0) {
                FileSearchList(
                    title: listTitle,
                    results: rows,
                    selectedID: selected?.id,
                    multiSelectedIDs: vm.fileSearchSelectedIDs,
                    scroll: scroll,
                    isSearchingContent: session.isSearchingContent,
                    onSelect: { result in
                        core.fileSearchCoordinator.clearMultiSelection()
                        vm.selection = rows.firstIndex(of: result) ?? 0
                    },
                    onToggleMultiSelect: { result in
                        core.fileSearchCoordinator.toggleMultiSelection(for: result)
                    },
                    onActivate: { core.fileSearchCoordinator.open($0) },
                    onActions: { result in
                        if let index = rows.firstIndex(of: result) { vm.selection = index }
                        openActions()
                    },
                    onDropped: { core.paletteCoordinator.dragLanded() }
                )
                .frame(width: metrics.size.clipboardListWidth)
                Rectangle()
                    .fill(Theme.Colors.separator)
                    .frame(width: Theme.Size.hairline)
                FileSearchPreview(
                    result: selected,
                    query: vm.query,
                    onQuickLook: { core.fileSearchCoordinator.quickLook($0) },
                    onEnterFolder: { core.fileSearchCoordinator.enterFolderScope($0) }
                )
            }
        }
    }

    /// Nothing is said while a query runs: the rows it replaces would only flash a message.
    @ViewBuilder
    private var emptyState: some View {
        if needsAccess {
            EmptyResults(
                text: String(localized: "Full Disk Access required"),
                detail: String(
                    localized: """
                        File Search indexes your whole disk. Press ↵ to open Privacy & Security, \
                        then turn on Valcast under Full Disk Access.
                        """),
                systemImage: "lock.shield")
        } else if !indexer.hasIndex, case .building(let items) = indexer.status {
            EmptyResults(
                text: String(localized: "Indexing your disk…"),
                detail: String(
                    localized: "\(items.formatted()) items so far. Results appear when it finishes."),
                systemImage: "externaldrive")
        } else if !indexer.hasIndex, indexer.status == .failed {
            EmptyResults(
                text: String(localized: "Couldn’t build the file index"),
                detail: String(localized: "Press ↵ to rebuild the index, or open Settings ▸ File Search."),
                systemImage: "exclamationmark.triangle")
        } else if !indexer.hasIndex, indexer.status == .off {
            EmptyResults(
                text: String(localized: "File index not built yet"),
                detail: String(localized: "Press ↵ to build the index now."),
                systemImage: "externaldrive")
        } else if session.state != .ready {
            Color.clear
        } else if let scoped = vm.fileSearchFolderScope, isShowingRecents {
            EmptyResults(
                text: String(localized: "Folder is empty"),
                detail: String(localized: "Press ⇧⇥ or ⌫ to leave \(scoped.lastPathComponent)."),
                systemImage: "folder")
        } else if isShowingRecents {
            EmptyResults(text: String(localized: "Type to search files and folders"))
        } else {
            EmptyResults(text: vm.fileSearchFilter.emptyMessage)
        }
    }
}

/// Inline folder scope chip displayed in the search bar when tabbed into a folder.
struct FileSearchScopePill: View {
    @Environment(\.metrics) private var metrics
    let folder: URL
    let onClear: () -> Void
    @State private var hovered = false

    private var label: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        return folder.path == home ? "~" : folder.lastPathComponent
    }

    private var tooltipPath: String {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        if folder.path == home { return "~" }
        if folder.path.hasPrefix(home + "/") {
            return "~" + folder.path.dropFirst(home.count)
        }
        return folder.path
    }

    var body: some View {
        HStack(spacing: 5) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: folder.path))
                .resizable()
                .interpolation(.high)
                .frame(width: 14, height: 14)
            Text(label)
                .font(metrics.typography.bar)
                .lineLimit(1)
                .truncationMode(.middle)
                .frame(maxWidth: 160)
            Button(action: onClear) {
                Image(systemName: "xmark")
                    .font(.system(size: 9, weight: .bold))
                    .foregroundStyle(.secondary)
                    .padding(2)
            }
            .buttonStyle(.plain)
        }
        .padding(.horizontal, 8)
        .padding(.vertical, 4)
        .glassEffect(.regular.interactive(), in: Capsule())
        .onHover { hovered = $0 }
        .help("\(tooltipPath)  ·  ⇧⇥ or ⌫ to go up")
    }
}

@MainActor
enum FileSearchActionsMenu {
    static func content(
        result: FileSearchResult, core: AppCore, target: PasteTarget?,
        favorites: FavoriteActions? = nil, inFileSearch: Bool = false
    ) -> PopoverMenuContent {
        let coordinator = core.fileSearchCoordinator
        let favorites =
            favorites
            ?? FavoriteActions(
                isFavorite: core.favorites.isFavorite(result), toggle: { core.favorites.toggle(result) })

        var primary: [PopoverMenuItem] = [
            PopoverMenuItem(
                title: result.isDirectory
                    ? String(localized: "Open Folder") : String(localized: "Open File"),
                systemImage: result.isDirectory ? "folder" : "doc", shortcut: "↵"
            ) { coordinator.open(result) },
            PopoverMenuItem(
                title: String(localized: "Quick Look"), systemImage: "eye", shortcut: "⌘Y"
            ) { coordinator.quickLook(result) },
            PopoverMenuItem(
                title: String(localized: "Show in Finder"), systemImage: "folder", shortcut: "⌘↵"
            ) { coordinator.showInFinder(result) }
        ]

        if result.isDirectory, inFileSearch {
            primary.append(
                PopoverMenuItem(
                    title: String(localized: "Search Inside Folder"),
                    systemImage: "folder.badge.magnifyingglass", shortcut: "⇥"
                ) { coordinator.enterFolderScope(result.url) }
            )
        }

        primary.append(
            PopoverMenuItem(
                title: String(localized: "Open in Terminal"), systemImage: "terminal"
            ) { coordinator.openInTerminal(result) }
        )

        primary.append(
            PopoverMenuItem(
                title: String(localized: "Get Info in Finder"), systemImage: "info.circle",
                shortcut: "⌘I"
            ) { coordinator.showInfoInFinder(result) }
        )

        primary.append(
            PopoverMenuItem(title: String(localized: "Share…"), systemImage: "square.and.arrow.up") {
                coordinator.share(result)
            }
        )

        primary.append(
            PopoverMenuItem(title: String(localized: "Compress (.zip)"), systemImage: "archivebox") {
                coordinator.compress([result])
            }
        )

        var openWithItems: [PopoverMenuItem] = []
        if !result.isDirectory {
            let apps = coordinator.alternateApplications(for: result)
            for (index, appURL) in apps.enumerated() {
                let appName = FileManager.default.displayName(atPath: appURL.path)
                    .replacingOccurrences(of: ".app", with: "")
                openWithItems.append(
                    PopoverMenuItem(
                        title: String(localized: "Open with \(appName)"),
                        icon: .file(path: appURL.path),
                        sectionTitle: index == 0 ? String(localized: "Open With") : nil,
                        startsSection: index == 0
                    ) { coordinator.open(result, withApp: appURL) }
                )
            }
        }

        var valcastItems: [PopoverMenuItem] = []
        if core.settings.shelfEnabled {
            valcastItems.append(
                PopoverMenuItem(
                    title: String(localized: "Add to Shelf"),
                    systemImage: "tray.and.arrow.down",
                    sectionTitle: String(localized: "Valcast"),
                    startsSection: true
                ) {
                    core.paletteCoordinator.hidePalette()
                    core.shelfCoordinator.addToFrontmostShelf(urls: [result.url])
                }
            )
        }
        if core.settings.filePreviewEnabled, !result.isDirectory {
            valcastItems.append(
                PopoverMenuItem(
                    title: String(localized: "Preview in Valcast"),
                    systemImage: "doc.text.magnifyingglass",
                    sectionTitle: valcastItems.isEmpty ? String(localized: "Valcast") : nil,
                    startsSection: valcastItems.isEmpty
                ) {
                    core.paletteCoordinator.hidePalette()
                    core.filePreviewCoordinator.preview(urls: [result.url], initialIndex: 0)
                }
            )
        }
        if core.settings.diskUsageEnabled, result.isDirectory {
            valcastItems.append(
                PopoverMenuItem(
                    title: String(localized: "Inspect Disk Usage"),
                    systemImage: "chart.pie",
                    sectionTitle: valcastItems.isEmpty ? String(localized: "Valcast") : nil,
                    startsSection: valcastItems.isEmpty
                ) {
                    core.paletteCoordinator.hidePalette()
                    core.diskUsageCoordinator.openAndScan(path: result.url.path)
                }
            )
        }
        if core.settings.aiEnabled, !result.isDirectory {
            valcastItems.append(
                PopoverMenuItem(
                    title: String(localized: "Ask Quick AI"),
                    systemImage: "sparkles",
                    sectionTitle: valcastItems.isEmpty ? String(localized: "Valcast") : nil,
                    startsSection: valcastItems.isEmpty
                ) {
                    _ = core.quickAICoordinator.attachPastedFileFromLauncher(files: [result.url])
                }
            )
        }

        let items =
            primary
            + valcastItems
            + openWithItems
            + favorites.items
            + [
                PopoverMenuItem(
                    title: String(localized: "Copy File"), systemImage: "doc.on.clipboard",
                    startsSection: true,
                    shortcut: "⇧⌘C"
                ) { coordinator.copyFile(result) },
                PopoverMenuItem(
                    title: target.map { String(localized: "Paste File to \($0.name)") }
                        ?? String(localized: "Paste File"),
                    icon: .paste(target, fallback: "doc.on.clipboard"), shortcut: "⇧⌘V"
                ) { coordinator.pasteFile(result) },
                PopoverMenuItem(
                    title: String(localized: "Copy Name"), systemImage: "doc.on.clipboard", shortcut: "⌥⌘C"
                ) { coordinator.copyName(result) },
                PopoverMenuItem(
                    title: String(localized: "Copy Path"), systemImage: "doc.on.clipboard", shortcut: "⌃⌘C"
                ) { coordinator.copyPath(result) },
                PopoverMenuItem(
                    title: String(localized: "Copy Relative Path"), systemImage: "doc.on.clipboard"
                ) { coordinator.copyRelativePath(result) },
                PopoverMenuItem(
                    title: String(localized: "Move to Trash"), systemImage: "trash", startsSection: true,
                    shortcut: "⌃X", isDestructive: true
                ) { coordinator.trash(result) }
            ]
        return PopoverMenuContent(header: result.name, items: items)
    }

    static func batchContent(results: [FileSearchResult], core: AppCore) -> PopoverMenuContent {
        let coordinator = core.fileSearchCoordinator
        let count = results.count
        var items: [PopoverMenuItem] = [
            PopoverMenuItem(
                title: String(localized: "Open \(count) Items"), systemImage: "arrow.up.forward.app",
                shortcut: "↵"
            ) { coordinator.openMany(results) },
            PopoverMenuItem(
                title: String(localized: "Compress \(count) Items (.zip)"), systemImage: "archivebox"
            ) { coordinator.compress(results) },
            PopoverMenuItem(
                title: String(localized: "Share \(count) Items…"), systemImage: "square.and.arrow.up"
            ) { coordinator.shareMany(results) }
        ]
        if core.settings.shelfEnabled {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Add \(count) Items to Shelf"),
                    systemImage: "tray.and.arrow.down",
                    startsSection: true
                ) {
                    core.paletteCoordinator.hidePalette()
                    core.shelfCoordinator.addToFrontmostShelf(urls: results.map(\.url))
                }
            )
        }
        let previewableURLs = results.filter { !$0.isDirectory }.map(\.url)
        if core.settings.filePreviewEnabled, !previewableURLs.isEmpty {
            items.append(
                PopoverMenuItem(
                    title: String(localized: "Preview in Valcast"),
                    systemImage: "doc.text.magnifyingglass",
                    startsSection: !core.settings.shelfEnabled
                ) {
                    core.paletteCoordinator.hidePalette()
                    core.filePreviewCoordinator.preview(urls: previewableURLs, initialIndex: 0)
                }
            )
        }
        items.append(contentsOf: [
            PopoverMenuItem(
                title: String(localized: "Copy \(count) Files"), systemImage: "doc.on.clipboard",
                startsSection: true, shortcut: "⇧⌘C"
            ) { coordinator.copyFiles(results) },
            PopoverMenuItem(
                title: String(localized: "Copy \(count) Paths"), systemImage: "doc.on.clipboard",
                shortcut: "⌃⌘C"
            ) { coordinator.copyPaths(results) },
            PopoverMenuItem(
                title: String(localized: "Clear Selection"), systemImage: "xmark.circle",
                startsSection: true, shortcut: "Esc"
            ) { coordinator.clearMultiSelection() },
            PopoverMenuItem(
                title: String(localized: "Move \(count) Items to Trash"), systemImage: "trash",
                startsSection: true, shortcut: "⌃X", isDestructive: true
            ) { coordinator.trashMany(results) }
        ])
        return PopoverMenuContent(header: String(localized: "\(count) Items Selected"), items: items)
    }

    static func performBatch(
        _ shortcut: PaletteShortcut, results: [FileSearchResult], core: AppCore
    ) -> Bool {
        let coordinator = core.fileSearchCoordinator
        switch shortcut {
        case .copyFile: coordinator.copyFiles(results)
        case .copyPath: coordinator.copyPaths(results)
        case .delete: coordinator.trashMany(results)
        default: return false
        }
        return true
    }

    /// No ⌃⇧X: there is no "all" to trash, only the one row.
    static func perform(_ shortcut: PaletteShortcut, result: FileSearchResult, core: AppCore) -> Bool {
        let coordinator = core.fileSearchCoordinator
        switch shortcut {
        case .quickLook: coordinator.quickLook(result)
        case .showDetails: coordinator.showInfoInFinder(result)
        case .toggleFavorite: core.favorites.toggle(result)
        case .copyFile: coordinator.copyFile(result)
        case .copyName: coordinator.copyName(result)
        case .copyPath: coordinator.copyPath(result)
        case .pasteFile: coordinator.pasteFile(result)
        // Trashing is undoable, so it asks nothing first, as the clipboard's delete does.
        case .delete: coordinator.trash(result)
        default: return false
        }
        return true
    }
}
