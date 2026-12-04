import AppKit
import SwiftUI

/// Palette screen to scan a folder for identical files and trash duplicate copies safely.
struct FolderRulesDedupeScreen: PaletteScreen {
    enum Row: Identifiable, Equatable {
        case pickWatchedFolder(WatchedFolder)
        case chooseAnyFolder
        case trashAllDuplicates(count: Int, bytes: Int64)
        case duplicateGroup(DedupeGroup)
        case backToFolders

        var id: String {
            switch self {
            case .pickWatchedFolder(let folder): "folder-\(folder.id.uuidString)"
            case .chooseAnyFolder: "choose-any"
            case .trashAllDuplicates: "trash-all"
            case .duplicateGroup(let group): "group-\(group.hash)"
            case .backToFolders: "back-folders"
            }
        }
    }

    let coordinator: FolderRulesCoordinator
    let query: String

    var rows: [Row] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard coordinator.dedupe.selectedFolderURL != nil else {
            var list: [Row] = coordinator.store.library.folders
                .filter { trimmed.isEmpty || $0.name.localizedCaseInsensitiveContains(trimmed) }
                .map(Row.pickWatchedFolder)
            list.append(.chooseAnyFolder)
            return list
        }

        if coordinator.dedupe.isScanning { return [] }
        var list: [Row] = []
        let groups = coordinator.dedupe.groups.filter { group in
            trimmed.isEmpty
                || group.keeper.fullName.localizedCaseInsensitiveContains(trimmed)
                || group.duplicates.contains { $0.fullName.localizedCaseInsensitiveContains(trimmed) }
        }
        if !groups.isEmpty {
            list.append(
                .trashAllDuplicates(
                    count: coordinator.dedupe.totalDuplicateCount,
                    bytes: coordinator.dedupe.totalReclaimableBytes))
            list += groups.map(Row.duplicateGroup)
        }
        list.append(.backToFolders)
        return list
    }

    var primaryActionTitle: String {
        if coordinator.dedupe.selectedFolderURL == nil {
            return String(localized: "Scan Folder")
        }
        return String(localized: "Move Duplicates to Trash")
    }

    private func row(at selection: Int) -> Row? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        row(at: selection) != nil
    }

    func hasActions(at selection: Int) -> Bool {
        if case .duplicateGroup = row(at: selection) { return true }
        return false
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard case .duplicateGroup(let group)? = row(at: selection),
            let folderURL = coordinator.dedupe.selectedFolderURL
        else { return nil }
        return PopoverMenuContent(
            header: group.keeper.fullName,
            items: [
                PopoverMenuItem(
                    title: String(localized: "Trash \(group.duplicates.count) Copies"),
                    systemImage: "trash",
                    shortcut: "↵",
                    isDestructive: true
                ) {
                    coordinator.trashDuplicates(
                        folderID: nil, folderPath: folderURL.path,
                        batches: [
                            VerifiedDuplicateBatch(
                                keeperPath: group.keeper.url.path,
                                expectedHash: group.hash,
                                duplicatePaths: group.duplicates.map(\.url.path))
                        ])
                },
                PopoverMenuItem(
                    title: String(localized: "Reveal Keeper in Finder"),
                    systemImage: "folder"
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([group.keeper.url])
                }
            ])
    }

    func activate(at selection: Int) {
        switch row(at: selection) {
        case .pickWatchedFolder(let folder)?:
            coordinator.scanDedupeFolder(folder.url)
        case .chooseAnyFolder?:
            coordinator.chooseFolderForDedupe()
        case .trashAllDuplicates?:
            coordinator.confirmAndTrashAllDuplicates()
        case .duplicateGroup(let group)?:
            if let folderURL = coordinator.dedupe.selectedFolderURL {
                coordinator.trashDuplicates(
                    folderID: nil, folderPath: folderURL.path,
                    batches: [
                        VerifiedDuplicateBatch(
                            keeperPath: group.keeper.url.path,
                            expectedHash: group.hash,
                            duplicatePaths: group.duplicates.map(\.url.path))
                    ])
            }
        case .backToFolders?:
            coordinator.resetDedupeSelection()
        case nil:
            break
        }
    }

    func secondary(at selection: Int) -> Bool { false }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        if coordinator.dedupe.isScanning {
            return AnyView(EmptyResults(text: String(localized: "Scanning folder for identical files…")))
        }
        let items = rows
        guard !items.isEmpty else {
            return AnyView(
                EmptyResults(
                    text: coordinator.dedupe.statusMessage
                        ?? String(localized: "Choose a folder to scan for duplicates")))
        }
        let selectedID = items.indices.contains(selection) ? items[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: items, selectedID: selectedID, scroll: scroll,
                onActivate: { item in
                    if let index = items.firstIndex(of: item) { activate(at: index) }
                }
            ) { item, selected in
                rowView(item, selected: selected)
            })
    }

    @ViewBuilder
    private func rowView(_ row: Row, selected: Bool) -> some View {
        switch row {
        case .pickWatchedFolder(let folder):
            PaletteListRow(
                title: folder.name, detail: folder.path,
                trailing: String(localized: "Scan"), selected: selected
            ) {
                IconTile(symbol: "folder.fill", tint: .blue)
            }
        case .chooseAnyFolder:
            PaletteListRow(
                title: String(localized: "Choose Folder…"),
                detail: String(localized: "Pick any folder on your Mac to scan"),
                selected: selected
            ) {
                IconTile(symbol: "folder.badge.plus", tint: .cyan)
            }
        case .trashAllDuplicates(let count, let bytes):
            let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            PaletteListRow(
                title: String(localized: "Move All \(count) Duplicates to Trash"),
                detail: String(localized: "Keeps original files and reclaims \(formatted)"),
                trailing: formatted, selected: selected
            ) {
                IconTile(symbol: "trash.fill", tint: .red)
            }
        case .duplicateGroup(let group):
            let copyNames = group.duplicates.map(\.fullName).joined(separator: ", ")
            let formatted = ByteCountFormatter.string(
                fromByteCount: group.reclaimableBytes, countStyle: .file)
            PaletteListRow(
                title: String(localized: "Keep \(group.keeper.fullName)"),
                detail: String(localized: "Trash: \(copyNames)"),
                trailing: formatted, selected: selected
            ) {
                IconTile(symbol: "doc.on.doc.fill", tint: .orange)
            }
        case .backToFolders:
            PaletteListRow(
                title: String(localized: "Choose Another Folder"),
                detail: coordinator.dedupe.statusMessage,
                selected: selected
            ) {
                IconTile(symbol: "arrow.uturn.backward", tint: .gray)
            }
        }
    }
}
