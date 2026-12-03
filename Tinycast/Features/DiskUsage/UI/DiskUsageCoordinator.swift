import AppKit
import SwiftUI

/// Owns the Disk Usage Map window lifecycle, off-main scanning, Quick Look and safe Trash confirmations.
@MainActor
@Observable
final class DiskUsageCoordinator {
    static let commands: Set<CommandID> = [
        .diskUsageMap, .scanHomeDiskUsage, .scanDownloadsDiskUsage
    ]

    private let settings: AppSettings
    private let appIndex: AppIndex
    private unowned let core: AppCore
    private let window: AppWindowController
    let session = DiskUsageSession()
    @ObservationIgnored private let quickLook = DiskUsageQuickLookController()
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var scanGeneration: Int = 0

    init(settings: AppSettings, appIndex: AppIndex, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.core = core
        let session = self.session
        let quickLook = self.quickLook
        var coordinatorBox: (() -> Void)?
        window = AppWindowController(
            title: String(localized: "Disk Usage Map"),
            contentSize: CGSize(width: 1080, height: 700),
            minimumSize: CGSize(width: 820, height: 540),
            resizable: true,
            autosaveName: "DiskUsageWindow",
            activation: core.activationPolicy,
            closesOnEscape: false,
            onClose: {
                coordinatorBox?()
                quickLook.dismiss()
                session.releaseAllMemory()
            })
        coordinatorBox = { [weak self] in
            self?.cancelScanInternal()
        }
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(Self.commands, settings.diskUsageEnabled)
        guard settings.diskUsageEnabled else {
            teardown()
            return
        }
    }

    func prepareForTermination() {
        teardown()
    }

    func closeWindowIfKey() -> Bool {
        guard let key = NSApp.keyWindow, key.frameAutosaveName == "DiskUsageWindow" else { return false }
        window.close()
        return true
    }

    func showHome() {
        guard settings.diskUsageEnabled else { return }
        syncDefaultsToSessionIfIdle()
        session.refreshEnvironment()
        presentWindow()
    }

    func scanHomeFolder() {
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        openAndScan(path: home)
    }

    func scanDownloadsFolder() {
        let downloads =
            (FileManager.default.homeDirectoryForCurrentUser.path as NSString)
            .appendingPathComponent("Downloads")
        openAndScan(path: downloads)
    }

    func openAndScan(path: String) {
        guard settings.diskUsageEnabled else { return }
        syncDefaultsToSessionIfIdle()
        session.refreshEnvironment()
        presentWindow()
        startScan(path: path)
    }

    func chooseAndScanFolder() {
        guard let url = DiskUsageActions.chooseFolder() else { return }
        startScan(path: url.path)
    }

    func startScan(path: String, volumeSummary: DiskVolumeInfo? = nil) {
        guard settings.diskUsageEnabled else { return }
        cancelScanInternal()
        quickLook.dismiss()

        let cleanPath = DiskCollector.normalize((path as NSString).expandingTildeInPath)
        let summary = volumeSummary ?? DiskVolumeProvider.volumeInfo(matchingPath: cleanPath)
        let targetName =
            cleanPath == "/"
            ? (summary?.name ?? "/")
            : URL(fileURLWithPath: cleanPath).lastPathComponent

        session.tree = nil
        session.collector.clear()
        session.progress = nil
        session.phase = .scanning(targetName: targetName, targetPath: cleanPath)
        session.hasFullDiskAccess = Permissions.hasFullDiskAccess()

        scanGeneration &+= 1
        let generation = scanGeneration
        let options = DiskBulkScanner.Options(volumeSummary: summary)
        let reportProgress: @Sendable (DiskScanProgress) -> Void = { [weak self] progress in
            Task { @MainActor [weak self] in
                guard let self, self.scanGeneration == generation else { return }
                self.session.progress = progress
            }
        }

        scanTask = Task { [weak self] in
            do {
                let result = try await DiskBulkScanner.scan(
                    rootPath: cleanPath, options: options, onProgress: reportProgress)
                await MainActor.run { [weak self] in
                    guard let self, self.scanGeneration == generation else { return }
                    self.scanTask = nil
                    self.session.applyScanTree(result)
                }
            } catch is CancellationError {
                return
            } catch DiskBulkScanner.ScanError.cancelled {
                return
            } catch {
                await MainActor.run { [weak self] in
                    guard let self, self.scanGeneration == generation else { return }
                    self.scanTask = nil
                    self.session.progress = nil
                    self.session.phase = .failed(message: error.localizedDescription)
                }
            }
        }
    }

    func rescanFocusedFolder() {
        guard let tree = session.tree else { return }
        let path = tree.path(of: session.focusedNodeIndex)
        startScan(path: path)
    }

    func cancelScan() {
        cancelScanInternal()
        session.returnHome()
    }

    @discardableResult
    func stage(nodeIndex: Int) -> Bool {
        guard let tree = session.tree else { return false }
        let staged = session.collector.stage(nodeIndex: nodeIndex, in: tree)
        if !staged, let node = tree.node(at: nodeIndex), session.collector.isCovered(path: tree.path(of: nodeIndex)) {
            core.showMessage(
                String(localized: "\(node.name) is already in the Collector"), tone: .neutral)
        }
        return staged
    }

    func unstage(path: String) {
        session.collector.remove(path: path)
    }

    func quickLook(nodeIndex: Int) {
        guard let tree = session.tree, let node = tree.node(at: nodeIndex) else { return }
        quickLook.toggle(path: tree.path(of: nodeIndex), title: node.name)
    }

    func revealInFinder(nodeIndex: Int) {
        guard let tree = session.tree else { return }
        DiskUsageActions.revealInFinder(path: tree.path(of: nodeIndex))
    }

    func openItem(nodeIndex: Int) {
        guard let tree = session.tree else { return }
        DiskUsageActions.openItem(path: tree.path(of: nodeIndex))
    }

    func copyPath(nodeIndex: Int) {
        guard let tree = session.tree else { return }
        DiskUsageActions.copyPath(tree.path(of: nodeIndex))
        core.showMessage(String(localized: "Path copied"))
    }

    func requestTrashCollector() {
        guard !session.isTrashing, !session.collector.isEmpty else { return }
        let entries = session.collector.entries
        let count = entries.count
        let totalText = DiskSizeFormat.bytes(session.collector.totalBytes(metric: session.sizeMetric))
        let previewNames = entries.prefix(5).map(\.name).joined(separator: "\n")
        let message: String
        if count > 5 {
            message = String(
                localized: """
                    \(previewNames)
                    …and \(count - 5) more.

                    Items will be moved to the Trash (\(totalText) reclaimable) and can be put back from Finder.
                    """)
        } else {
            message = String(
                localized: """
                    \(previewNames)

                    Items will be moved to the Trash (\(totalText) reclaimable) and can be put back from Finder.
                    """)
        }

        Task { [weak self] in
            guard let self else { return }
            let confirmed = await self.core.confirm(
                title: String(localized: "Move \(count) items to Trash?"),
                message: message,
                symbol: "trash.fill",
                confirmTitle: String(localized: "Move to Trash"),
                tone: .danger,
                confirmRole: .destructive)
            guard confirmed, !self.session.isTrashing else { return }
            await self.performTrash(entries)
        }
    }

    private func performTrash(_ entries: [DiskCollectorEntry]) async {
        session.isTrashing = true
        quickLook.dismiss()
        let outcome = await DiskUsageActions.trashItems(entries)
        session.isTrashing = false

        if !outcome.trashedEntries.isEmpty {
            session.applyTrashedEntries(outcome.trashedEntries)
            let freed = outcome.trashedEntries.reduce(UInt64(0)) {
                $0 &+ $1.size(for: session.sizeMetric)
            }
            core.showMessage(
                String(
                    localized:
                        "Moved \(outcome.trashedEntries.count) items to Trash (\(DiskSizeFormat.bytes(freed)))"))
        }

        if let firstFailure = outcome.failedEntries.first {
            let failureCount = outcome.failedEntries.count
            _ = await core.reportFailure(
                title: String(localized: "Could Not Move \(failureCount) Items to Trash"),
                message: "\(firstFailure.entry.name): \(firstFailure.message)",
                symbol: "trash.slash.fill",
                recovery: nil)
        }
    }

    private func presentWindow() {
        window.show {
            DiskUsageWindowView()
                .environment(self)
                .environment(self.settings)
        }
    }

    private func syncDefaultsToSessionIfIdle() {
        guard session.tree == nil else { return }
        session.visualizationMode = settings.diskUsageDefaultVisualization
        session.sizeMetric = settings.diskUsageSizeMetric
        session.treatPackagesAsFiles = settings.diskUsageTreatPackagesAsFiles
    }

    private func cancelScanInternal() {
        scanGeneration &+= 1
        scanTask?.cancel()
        scanTask = nil
    }

    private func teardown() {
        cancelScanInternal()
        quickLook.dismiss()
        window.close()
        session.releaseAllMemory()
    }
}
