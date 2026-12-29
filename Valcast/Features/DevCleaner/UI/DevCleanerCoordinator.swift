import AppKit

@MainActor
@Observable
final class DevCleanerSession {
    private(set) var entries: [DevCacheEntry] = []
    private(set) var isScanning = false
    @ObservationIgnored private var generation = 0

    func scan() async {
        generation += 1
        let expected = generation
        isScanning = true
        let scanned = await DevCacheScanner.scan()
        guard !Task.isCancelled, generation == expected else { return }
        entries = scanned
        isScanning = false
    }
}

@MainActor
final class DevCleanerCoordinator {
    let session = DevCleanerSession()
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    init(paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func show() {
        paletteCoordinator.togglePalette(mode: .devCacheCleaner)
    }

    func reveal(_ entry: DevCacheEntry) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: entry.path)])
    }

    func clean(_ entry: DevCacheEntry) {
        Task {
            let size = entry.formattedSize()
            guard
                await core.confirm(
                    title: String(localized: "Clean \(entry.target.name)?"),
                    message: String(
                        localized:
                            "Items (\(size)) will be moved to the Trash and can be put back from Finder."
                    ),
                    symbol: "trash",
                    confirmTitle: String(localized: "Move to Trash"))
            else { return }
            let result = await DevCacheScanner.moveToTrash(path: entry.path)
            if result.isFullSuccess {
                core.showMessage(String(localized: "Moved \(entry.target.name) to Trash (\(size))"))
            } else if result.isPartialSuccess {
                core.showMessage(
                    String(
                        localized:
                            "Moved \(result.movedCount) items; \(result.failedCount) couldn't be removed"
                    ),
                    tone: .neutral)
            } else {
                core.showMessage(String(localized: "Nothing could be moved to Trash"), tone: .danger)
            }
            await session.scan()
        }
    }

    func cleanAll(_ targets: [DevCacheEntry]) {
        Task {
            guard !targets.isEmpty else { return }
            let totalBytes = DevCacheCatalog.totalBytes(of: targets)
            let totalText = Int64(clamping: totalBytes).formatted(.byteCount(style: .file))
            guard
                await core.confirm(
                    title: String(localized: "Clean All Developer Caches?"),
                    message: String(
                        localized:
                            "All \(targets.count) caches (\(totalText)) will be moved to the Trash."
                    ),
                    symbol: "trash",
                    confirmTitle: String(localized: "Move All to Trash"))
            else { return }
            var totalMoved = 0
            var totalFailed = 0
            for entry in targets {
                let res = await DevCacheScanner.moveToTrash(path: entry.path)
                totalMoved += res.movedCount
                totalFailed += res.failedCount
            }
            if totalMoved > 0, totalFailed == 0 {
                core.showMessage(String(localized: "Moved Developer Caches to Trash (\(totalText))"))
            } else if totalMoved > 0 {
                core.showMessage(
                    String(
                        localized:
                            "Moved \(totalMoved) items; \(totalFailed) couldn't be removed"),
                    tone: .neutral)
            } else {
                core.showMessage(String(localized: "Nothing could be moved to Trash"), tone: .danger)
            }
            await session.scan()
        }
    }
}
