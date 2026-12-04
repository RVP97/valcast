import AppKit
import Foundation

struct DiskTrashOutcome: Sendable {
    let trashedEntries: [DiskCollectorEntry]
    let failedEntries: [(entry: DiskCollectorEntry, message: String)]
}

/// Safe filesystem and Finder actions; deletion always moves items to the system Trash.
@MainActor
enum DiskUsageActions {
    static func chooseFolder() -> URL? {
        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.showsHiddenFiles = true
        panel.prompt = String(localized: "Scan")
        panel.message = String(localized: "Choose a folder or drive to analyze disk usage.")
        guard panel.runModal() == .OK else { return nil }
        return panel.url
    }

    static func revealInFinder(path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    static func openItem(path: String) {
        let url = URL(fileURLWithPath: path)
        NSWorkspace.shared.open(url)
    }

    static func copyPath(_ path: String) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setString(path, forType: .string)
    }

    /// Moves staged items via `FileManager.trashItem`; never performs an irreversible `rm -rf`.
    @concurrent
    static func trashItems(_ entries: [DiskCollectorEntry]) async -> DiskTrashOutcome {
        let fm = FileManager.default
        var trashed: [DiskCollectorEntry] = []
        var failed: [(entry: DiskCollectorEntry, message: String)] = []
        for entry in entries {
            let url = URL(fileURLWithPath: entry.path)
            do {
                try fm.trashItem(at: url, resultingItemURL: nil)
                trashed.append(entry)
            } catch {
                failed.append((entry, error.localizedDescription))
            }
        }
        return DiskTrashOutcome(trashedEntries: trashed, failedEntries: failed)
    }
}
