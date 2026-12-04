import AppKit

/// Bridges macOS Finder right-click Services (`NSServices`) into Valcast's native coordinators.
@MainActor
final class AppServicesProvider: NSObject {
    @objc
    func addToValcastShelf(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let core = AppCore.shared
        guard core.settings.shelfEnabled else {
            core.showMessage(String(localized: "Enable Shelf in Settings first"), tone: .neutral)
            return
        }
        core.shelfCoordinator.store.loadIfNeeded()
        let items = ShelfDropIngestor.items(
            from: pasteboard,
            stagingDirectory: core.shelfCoordinator.store.stagingDirectory
        )
        guard !items.isEmpty else { return }
        core.shelfCoordinator.addToFrontmostShelf(items)
    }

    @objc
    func previewInValcast(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let core = AppCore.shared
        guard core.settings.filePreviewEnabled else {
            core.showMessage(String(localized: "Enable File Preview in Settings first"), tone: .neutral)
            return
        }
        let urls = Self.fileURLs(from: pasteboard)
        guard !urls.isEmpty else { return }
        core.filePreviewCoordinator.preview(urls: urls, initialIndex: 0)
    }

    @objc
    func removeBackgroundInValcast(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let core = AppCore.shared
        guard core.settings.shelfEnabled else {
            core.showMessage(String(localized: "Enable Shelf in Settings first"), tone: .neutral)
            return
        }
        let urls = Self.fileURLs(from: pasteboard)
        let items = urls.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
        guard !items.isEmpty else { return }
        let shelfID = core.shelfCoordinator.newShelf(with: items)
        core.shelfCoordinator.removeBackground(items, in: shelfID)
    }

    @objc
    func inspectDiskUsageInValcast(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let core = AppCore.shared
        guard core.settings.diskUsageEnabled else {
            core.showMessage(String(localized: "Enable Disk Usage in Settings first"), tone: .neutral)
            return
        }
        guard let folder = Self.fileURLs(from: pasteboard).first else { return }
        core.diskUsageCoordinator.openAndScan(path: folder.path)
    }

    @objc
    func askValcastAI(
        _ pasteboard: NSPasteboard,
        userData: String?,
        error: AutoreleasingUnsafeMutablePointer<NSString>
    ) {
        let core = AppCore.shared
        guard core.settings.aiEnabled else {
            core.showMessage(String(localized: "Enable AI in Settings first"), tone: .neutral)
            return
        }
        guard let text = pasteboard.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
            !text.isEmpty
        else { return }
        core.quickAICoordinator.show(draft: text)
    }

    private static func fileURLs(from pasteboard: NSPasteboard) -> [URL] {
        let objects = pasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true]
        )
        return (objects as? [URL])?.filter(\.isFileURL) ?? []
    }
}
