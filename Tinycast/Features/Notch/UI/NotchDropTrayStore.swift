import AppKit
import Foundation

/// Minimal self-contained drop tray; replaced when ShelfCoordinator is wired into NotchCoordinator.
@MainActor
@Observable
final class NotchDropTrayStore: NotchDropTarget {
    private(set) var items: [NotchDropItem] = []
    @ObservationIgnored var onAcceptURLs: (([URL]) -> Void)?

    func accept(urls: [URL]) {
        let existing = Set(items.map { $0.url.standardizedFileURL })
        var seen = existing
        var accepted: [URL] = []
        for url in urls where url.isFileURL {
            let standardized = url.standardizedFileURL
            guard !seen.contains(standardized) else { continue }
            seen.insert(standardized)
            accepted.append(standardized)
            let values = try? standardized.resourceValues(
                forKeys: [.fileSizeKey, .isDirectoryKey, .localizedNameKey])
            let item = NotchDropItem(
                url: standardized,
                displayName: values?.localizedName ?? standardized.lastPathComponent,
                fileSize: values?.fileSize.map(Int64.init),
                isDirectory: values?.isDirectory ?? false,
                addedAt: .now)
            items.insert(item, at: 0)
        }
        if !accepted.isEmpty { onAcceptURLs?(accepted) }
    }

    func remove(id: UUID) {
        items.removeAll { $0.id == id }
    }

    func clear() {
        items.removeAll()
    }

    func open(_ item: NotchDropItem) {
        NSWorkspace.shared.open(item.url)
    }

    func revealInFinder(_ item: NotchDropItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }
}
