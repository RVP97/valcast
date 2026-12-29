import Foundation

struct CheatSheetEntry: Equatable, Identifiable, Sendable {
    let id: String
    /// Trimmed title shown in the cheatsheet grid.
    let title: String
    /// Exact menu item title as reported by AX, required by `AXMenuAccess.resolveLeaf`.
    let rawTitle: String
    /// Exact ancestor menu path as reported by AX.
    let path: [String]
    let shortcut: MenuSearchShortcut

    var displayShortcut: String { shortcut.displayString ?? "" }
    var keycaps: [String] { shortcut.keycaps }
}

struct CheatSheetGroup: Equatable, Identifiable, Sendable {
    let id: String
    let menuTitle: String
    let entries: [CheatSheetEntry]
}

/// Pure grouping and filtering for the active application's keyboard shortcut cheatsheet.
enum ShortcutCheatSheet {
    static func build(from topLevel: [MenuTreeNode]) -> [CheatSheetGroup] {
        var groups: [CheatSheetGroup] = []
        for menu in topLevel {
            let trimmedTitle = menu.title.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmedTitle.isEmpty, trimmedTitle != "Apple", trimmedTitle != "" else {
                continue
            }
            var entries: [CheatSheetEntry] = []
            var seen = Set<String>()
            collect(nodes: menu.children, path: [menu.title], into: &entries, seen: &seen)
            guard !entries.isEmpty else { continue }
            groups.append(CheatSheetGroup(id: trimmedTitle, menuTitle: trimmedTitle, entries: entries))
        }
        return groups
    }

    static func filter(_ groups: [CheatSheetGroup], query: String) -> [CheatSheetGroup] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return groups }
        return groups.compactMap { group in
            let matches = group.entries.filter { entry in
                entry.title.localizedStandardContains(trimmed)
                    || entry.displayShortcut.localizedStandardContains(trimmed)
                    || group.menuTitle.localizedStandardContains(trimmed)
            }
            guard !matches.isEmpty else { return nil }
            return CheatSheetGroup(id: group.id, menuTitle: group.menuTitle, entries: matches)
        }
    }

    private static func collect(
        nodes: [MenuTreeNode], path: [String], into entries: inout [CheatSheetEntry],
        seen: inout Set<String>
    ) {
        for node in nodes {
            guard !node.isHidden, !node.isSeparator else { continue }
            let trimmedTitle = node.title.trimmingCharacters(in: .whitespacesAndNewlines)
            if !node.children.isEmpty {
                let nextPath = trimmedTitle.isEmpty ? path : path + [node.title]
                collect(nodes: node.children, path: nextPath, into: &entries, seen: &seen)
                continue
            }
            guard !trimmedTitle.isEmpty, node.isEnabled, let shortcut = node.shortcut,
                let display = shortcut.displayString, !display.isEmpty
            else { continue }
            let dedupeKey = "\(path.joined(separator: ">"))|\(node.title)|\(display)"
            guard seen.insert(dedupeKey).inserted else { continue }
            entries.append(
                CheatSheetEntry(
                    id: dedupeKey, title: trimmedTitle, rawTitle: node.title, path: path,
                    shortcut: shortcut))
        }
    }
}
