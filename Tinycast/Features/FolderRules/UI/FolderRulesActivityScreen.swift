import AppKit
import SwiftUI

/// Searchable Folder Rules activity log in the palette with one-click Undo.
struct FolderRulesActivityScreen: PaletteScreen {
    let coordinator: FolderRulesCoordinator
    let query: String

    var rows: [FolderRuleActivityEntry] {
        coordinator.store.activity.filtered(query: query)
    }

    var primaryActionTitle: String { String(localized: "Undo Action") }

    private func entry(at selection: Int) -> FolderRuleActivityEntry? {
        rows.indices.contains(selection) ? rows[selection] : nil
    }

    func isPrimaryActionEnabled(at selection: Int) -> Bool {
        entry(at: selection)?.canUndo == true
    }

    func hasActions(at selection: Int) -> Bool {
        entry(at: selection) != nil
    }

    func actions(at selection: Int) -> PopoverMenuContent? {
        guard let item = entry(at: selection) else { return nil }
        var menuItems: [PopoverMenuItem] = []
        if item.canUndo {
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Undo Action"),
                    systemImage: "arrow.uturn.backward",
                    shortcut: "↵"
                ) { coordinator.undoActivity(id: item.id) })
        }
        let targetPath = item.destinationPath ?? item.sourcePath
        if FileManager.default.fileExists(atPath: targetPath) {
            menuItems.append(
                PopoverMenuItem(
                    title: String(localized: "Reveal in Finder"),
                    systemImage: "folder",
                    shortcut: "⌘R"
                ) {
                    NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: targetPath)])
                })
        }
        menuItems.append(
            PopoverMenuItem(
                title: String(localized: "Clear Activity Log"),
                systemImage: "trash",
                startsSection: true,
                isDestructive: true
            ) { coordinator.clearActivity() })
        return PopoverMenuContent(header: item.fileName, items: menuItems)
    }

    func activate(at selection: Int) {
        guard let item = entry(at: selection), item.canUndo else { return }
        coordinator.undoActivity(id: item.id)
    }

    func secondary(at selection: Int) -> Bool {
        guard let item = entry(at: selection) else { return false }
        let targetPath = item.destinationPath ?? item.sourcePath
        guard FileManager.default.fileExists(atPath: targetPath) else { return false }
        NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: targetPath)])
        return true
    }

    func body(selection: Int, scroll: ScrollIntent) -> AnyView {
        let rows = self.rows
        guard !rows.isEmpty else {
            return AnyView(
                EmptyResults(
                    text: query.isEmpty
                        ? String(localized: "No Folder Rules activity yet")
                        : String(localized: "No matching activity")))
        }
        let selectedID = rows.indices.contains(selection) ? rows[selection].id : nil
        return AnyView(
            PaletteRowList(
                items: rows, selectedID: selectedID, scroll: scroll,
                onActivate: { item in
                    if let index = rows.firstIndex(of: item) { activate(at: index) }
                }
            ) { item, selected in
                PaletteListRow(
                    title: item.fileName,
                    detail: detailText(item),
                    trailing: trailingText(item),
                    selected: selected
                ) {
                    IconTile(symbol: symbol(for: item), tint: tint(for: item))
                }
            })
    }

    private func detailText(_ item: FolderRuleActivityEntry) -> String {
        if let error = item.errorMessage { return error }
        return "\(item.actionSummary) · \(item.ruleName)"
    }

    private func trailingText(_ item: FolderRuleActivityEntry) -> String {
        if item.isUndone { return String(localized: "Undone") }
        return item.timestamp.formatted(.relative(presentation: .named))
    }

    private func symbol(for item: FolderRuleActivityEntry) -> String {
        if item.errorMessage != nil { return "exclamationmark.triangle.fill" }
        if item.isUndone { return "arrow.uturn.backward.circle.fill" }
        switch item.undoKind {
        case .restoreFromTrash: return "trash.fill"
        case .moveBack: return "folder.fill"
        case .restoreTags: return "tag.fill"
        case .none: return "checkmark.circle.fill"
        }
    }

    private func tint(for item: FolderRuleActivityEntry) -> IconTint {
        if item.errorMessage != nil { return .red }
        if item.isUndone { return .gray }
        switch item.undoKind {
        case .restoreFromTrash: return .orange
        case .moveBack: return .blue
        case .restoreTags: return .purple
        case .none: return .green
        }
    }
}
