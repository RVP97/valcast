import AppKit
import Foundation

/// Folder Rules action surface and lifecycle owner; starts zero background work while disabled.
@MainActor
@Observable
final class FolderRulesCoordinator {
    struct DedupeSessionState: Equatable {
        var selectedFolderURL: URL?
        var isScanning = false
        var groups: [DedupeGroup] = []
        var statusMessage: String?

        var totalDuplicateCount: Int {
            groups.reduce(0) { $0 + $1.duplicates.count }
        }

        var totalReclaimableBytes: Int64 {
            groups.reduce(0) { $0 + $1.reclaimableBytes }
        }
    }

    let store: FolderRulesStore
    private(set) var isRunning = false
    private(set) var dedupe = DedupeSessionState()

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private let paletteCoordinator: PaletteCoordinator
    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private let monitor = FolderRulesMonitor()
    @ObservationIgnored private var activeTasks: [UUID: Task<Void, Never>] = [:]
    @ObservationIgnored private var stabilityByFolder: [UUID: [String: FileStabilityMark]] = [:]
    @ObservationIgnored private var matchedKeysByFolder: [UUID: Set<String>] = [:]
    @ObservationIgnored private var suppressedUndoPaths: [String: Date] = [:]
    @ObservationIgnored private var dedupeTask: Task<Void, Never>?
    @ObservationIgnored private var runAllTask: Task<Void, Never>?

    init(
        store: FolderRulesStore,
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.store = store
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        monitor.onFolderDirty = { [weak self] id in
            self?.runFolderNow(id: id, manual: false)
        }
        monitor.onPeriodicTick = { [weak self] in
            self?.handlePeriodicTick()
        }
    }

    /// Reconciles watchers, timers, caches, and launcher commands with the enabled/paused switches.
    func applyEnabled() {
        appIndex.setCommandsVisible(Set(SettingsTab.folderRules.ownedCommands), settings.folderRulesEnabled)
        guard settings.folderRulesEnabled else {
            stopEverything(releaseActivity: true)
            return
        }
        store.loadActivityIfNeeded()
        reconfigureMonitor()
    }

    func reconfigureMonitor() {
        guard settings.folderRulesEnabled, !settings.folderRulesPaused else {
            monitor.stop()
            return
        }
        monitor.configure(
            folders: store.library.folders,
            trashEnabled: store.library.trashManagement.isEnabled)
    }

    func togglePaused() {
        dismissPalette()
        guard settings.folderRulesEnabled else {
            core.showMessage(String(localized: "Folder Rules is turned off"), tone: .neutral)
            return
        }
        settings.folderRulesPaused.toggle()
        reconfigureMonitor()
        if settings.folderRulesPaused {
            core.showMessage(String(localized: "Folder Rules Paused"), tone: .neutral)
        } else {
            core.showMessage(String(localized: "Folder Rules Resumed"))
        }
    }

    func runAllNow(manual: Bool = true) {
        if manual { dismissPalette() }
        guard settings.folderRulesEnabled else {
            if manual {
                core.showMessage(String(localized: "Turn on Folder Rules in Settings first"), tone: .neutral)
            }
            return
        }
        let folders = store.library.folders.filter { $0.isEnabled && !$0.isPaused }
        let trashConfig = store.library.trashManagement
        let allowPermanentDelete = store.library.allowPermanentDelete

        guard !folders.isEmpty || trashConfig.isEnabled else {
            if manual {
                core.showMessage(String(localized: "No active watched folders"), tone: .neutral)
            }
            return
        }

        // Cancel prior runs and serialize per folder so Run All and single-folder runs never collide.
        runAllTask?.cancel()
        for folder in folders {
            activeTasks[folder.id]?.cancel()
            activeTasks[folder.id] = nil
        }
        isRunning = true
        store.loadActivityIfNeeded()
        let initialProtectedTrash = undoableTrashPaths()
        let initialStability = stabilityByFolder
        runAllTask = Task(priority: .utility) { [weak self] in
            var totalTouched = 0
            var totalErrors = 0
            var allEntries: [FolderRuleActivityEntry] = []
            var allNotifications: [String] = []
            var nextStability = initialStability

            for folder in folders {
                if Task.isCancelled { break }
                let prior = nextStability[folder.id] ?? [:]
                let (report, updated) = await FolderRulesRunner.runFolder(
                    folder,
                    allowPermanentDelete: allowPermanentDelete,
                    stability: prior,
                    enforceStability: !manual)
                nextStability[folder.id] = updated
                totalTouched += report.filesTouched
                totalErrors += report.errors
                allEntries.append(contentsOf: report.entries)
                allNotifications.append(contentsOf: report.notifications)
            }

            var protectedTrash = initialProtectedTrash
            for entry in allEntries where entry.undoKind == .restoreFromTrash {
                if let dest = entry.destinationPath {
                    protectedTrash.insert(URL(filePath: dest).standardizedFileURL.path)
                }
            }

            let trashResult: TrashCleanupResult
            if !Task.isCancelled {
                trashResult = await FolderRulesRunner.runTrashCleanup(
                    config: trashConfig,
                    allowPermanentDelete: allowPermanentDelete,
                    protectedTrashPaths: protectedTrash)
            } else {
                trashResult = TrashCleanupResult(removedCount: 0, needsFullDiskAccess: false)
            }

            guard let self else { return }
            // Always record completed mutations even if this run was cancelled or disabled mid-flight.
            if !allEntries.isEmpty {
                self.store.recordActivity(allEntries)
            }
            guard !Task.isCancelled, self.settings.folderRulesEnabled else { return }
            self.stabilityByFolder = nextStability
            self.isRunning = !self.activeTasks.isEmpty
            self.runAllTask = nil

            let totalItems = totalTouched + trashResult.removedCount
            if trashResult.needsFullDiskAccess, manual {
                self.core.showMessage(
                    String(localized: "Grant Full Disk Access to manage macOS Trash"), tone: .danger)
            } else if let firstNotice = allNotifications.first {
                self.core.showMessage(firstNotice)
            } else if manual {
                if totalErrors > 0 {
                    self.core.showMessage(
                        String(localized: "Processed \(totalItems) items (\(totalErrors) errors)"),
                        tone: .danger)
                } else if totalItems > 0 {
                    self.core.showMessage(String(localized: "Processed \(totalItems) items"))
                } else {
                    self.core.showMessage(String(localized: "Everything is already organized"), tone: .neutral)
                }
            }
        }
    }

    func runFolderNow(id: UUID, manual: Bool = true) {
        guard settings.folderRulesEnabled else { return }
        guard let folder = store.folder(id: id) else { return }
        if !manual, settings.folderRulesPaused || !folder.isEnabled || folder.isPaused { return }

        runAllTask?.cancel()
        runAllTask = nil
        activeTasks[id]?.cancel()
        let allowPermanentDelete = store.library.allowPermanentDelete
        let priorStability = stabilityByFolder[id] ?? [:]
        let priorMatched = manual ? Set<String>() : (matchedKeysByFolder[id] ?? [])
        let suppressed = activeSuppressedPaths()
        isRunning = true

        activeTasks[id] = Task(priority: .utility) { [weak self] in
            let result = await FolderRulesRunner.runFolder(
                folder,
                allowPermanentDelete: allowPermanentDelete,
                stability: priorStability,
                enforceStability: !manual,
                suppressedPaths: suppressed,
                alreadyMatchedKeys: priorMatched,
                respectDelays: !manual)

            guard let self else { return }
            if !result.report.entries.isEmpty {
                self.store.recordActivity(result.report.entries)
            }
            guard !Task.isCancelled, self.settings.folderRulesEnabled else { return }
            self.activeTasks[id] = nil
            self.isRunning = !self.activeTasks.isEmpty || self.runAllTask != nil
            self.stabilityByFolder[id] = result.updatedStability
            self.matchedKeysByFolder[id] = result.report.matchedKeys
            if !manual, result.report.hadUnstableFiles {
                self.monitor.scheduleStabilityRetry(for: id)
            }

            if let firstNotice = result.report.notifications.first {
                self.core.showMessage(firstNotice)
            } else if manual {
                if result.report.errors > 0 {
                    self.core.showMessage(
                        String(
                            localized:
                                "Processed \(result.report.filesTouched) items in \(folder.name) (\(result.report.errors) errors)"
                        ),
                        tone: .danger)
                } else if result.report.filesTouched > 0 {
                    self.core.showMessage(
                        String(localized: "Processed \(result.report.filesTouched) items in \(folder.name)"))
                } else {
                    self.core.showMessage(
                        String(localized: "No items matched in \(folder.name)"), tone: .neutral)
                }
            }
        }
    }


    func runRuleNow(folderID: UUID, ruleID: UUID) {
        guard settings.folderRulesEnabled else { return }
        guard let folder = store.folder(id: folderID),
            let rule = folder.rules.first(where: { $0.id == ruleID })
        else { return }
        let allowPermanentDelete = store.library.allowPermanentDelete
        isRunning = true

        Task(priority: .utility) { [weak self] in
            let result = await FolderRulesRunner.runFolder(
                folder,
                allowPermanentDelete: allowPermanentDelete,
                stability: [:],
                enforceStability: false,
                onlyRuleID: ruleID,
                respectDelays: false)
            guard let self else { return }
            if !result.report.entries.isEmpty {
                self.store.recordActivity(result.report.entries)
            }
            self.isRunning = !self.activeTasks.isEmpty || self.runAllTask != nil
            if let firstNotice = result.report.notifications.first {
                self.core.showMessage(firstNotice)
            } else if result.report.filesTouched > 0 {
                self.core.showMessage(
                    String(localized: "“\(rule.name)” processed \(result.report.filesTouched) items"))
            } else {
                self.core.showMessage(
                    String(localized: "No items matched “\(rule.name)”"), tone: .neutral)
            }
        }
    }

    private func activeSuppressedPaths() -> Set<String> {
        let now = Date.now
        suppressedUndoPaths = suppressedUndoPaths.filter { $0.value > now }
        return Set(suppressedUndoPaths.keys)
    }

    func undoActivity(id: UUID) {
        store.loadActivityIfNeeded()
        guard let entry = store.activity.entries.first(where: { $0.id == id }), entry.canUndo else {
            return
        }
        do {
            // Suppress re-matching the restored path for 10 minutes so FSEvents won't move it right back.
            suppressedUndoPaths[entry.sourcePath] = Date.now.addingTimeInterval(600)
            try FolderRulesRunner.undo(entry)
            store.markActivityUndone(id: id)
            core.showMessage(String(localized: "Undid action on \(entry.fileName)"))
        } catch {
            core.showMessage(error.localizedDescription, tone: .danger)
        }
    }

    func clearActivity() {
        store.clearActivity()
    }

    func trashDuplicates(folderID: UUID?, folderPath: String, batches: [VerifiedDuplicateBatch]) {
        guard !batches.isEmpty else { return }
        let folderName = URL(filePath: folderPath).lastPathComponent
        Task(priority: .utility) { [weak self] in
            let entries = await FolderRulesRunner.trashVerifiedDuplicates(
                batches: batches,
                folderID: folderID,
                folderName: folderName,
                ruleName: String(localized: "De-duplicate"))
            guard let self else { return }
            if !entries.isEmpty {
                self.store.recordActivity(entries)
            }
            let trashedCount = entries.filter { $0.errorMessage == nil }.count
            self.core.showMessage(String(localized: "Moved \(trashedCount) duplicates to Trash"))
            if let activeFolder = self.dedupe.selectedFolderURL,
                activeFolder.standardizedFileURL.path == URL(filePath: folderPath).standardizedFileURL.path
            {
                self.scanDedupeFolder(activeFolder)
            }
        }
    }

    private func undoableTrashPaths() -> Set<String> {
        var paths = Set<String>()
        for entry in store.activity.entries where entry.canUndo && entry.undoKind == .restoreFromTrash {
            if let dest = entry.destinationPath {
                paths.insert(URL(filePath: dest).standardizedFileURL.path)
            }
        }
        return paths
    }

    // MARK: - Palette Screens

    func showActivity() {
        store.loadActivityIfNeeded()
        paletteCoordinator.togglePalette(mode: .folderRulesActivity)
    }

    func showDeduplicate() {
        dedupe = DedupeSessionState()
        paletteCoordinator.togglePalette(mode: .folderRulesDedupe)
    }

    func chooseFolderForDedupe() {
        let start = store.library.folders.first?.url
            ?? FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
        guard let url = FolderPicker.choose(
            message: String(localized: "Choose a folder to scan for duplicate files."),
            startingAt: start)
        else { return }
        scanDedupeFolder(url)
    }

    func scanDedupeFolder(_ url: URL) {
        dedupeTask?.cancel()
        dedupe = DedupeSessionState(selectedFolderURL: url, isScanning: true, groups: [], statusMessage: nil)
        dedupeTask = Task { [weak self] in
            let groups = await Task.detached(priority: .utility) {
                FolderRulesRunner.scanDuplicates(in: url, strategy: .oldestThenShortestName)
            }.value
            guard let self, !Task.isCancelled else { return }
            self.dedupe.isScanning = false
            self.dedupe.groups = groups
            if groups.isEmpty {
                self.dedupe.statusMessage = String(localized: "No duplicate files found.")
            }
        }
    }

    func resetDedupeSelection() {
        dedupeTask?.cancel()
        dedupe = DedupeSessionState()
    }

    func confirmAndTrashAllDuplicates() {
        guard let folderURL = dedupe.selectedFolderURL, !dedupe.groups.isEmpty else { return }
        let batches = dedupe.groups.map {
            VerifiedDuplicateBatch(
                keeperPath: $0.keeper.url.path,
                expectedHash: $0.hash,
                duplicatePaths: $0.duplicates.map(\.url.path))
        }
        let count = batches.reduce(0) { $0 + $1.duplicatePaths.count }
        let bytesText = ByteCountFormatter.string(
            fromByteCount: dedupe.totalReclaimableBytes, countStyle: .file)
        let folderID = store.library.folders.first {
            $0.url.standardizedFileURL.path == folderURL.standardizedFileURL.path
        }?.id

        Task { [weak self] in
            guard let self else { return }
            let confirmed = await self.core.confirm(
                title: String(localized: "Move \(count) Duplicates to Trash?"),
                message: String(
                    localized: """
                        Identical copies in \(folderURL.lastPathComponent) will be moved to Trash, \
                        reclaiming \(bytesText). You can undo from Folder Rules Activity.
                        """),
                symbol: "trash",
                confirmTitle: String(localized: "Move to Trash"),
                tone: .danger,
                confirmRole: .destructive)
            guard confirmed else { return }
            self.trashDuplicates(folderID: folderID, folderPath: folderURL.path, batches: batches)
        }
    }

    func prepareForTermination() {
        stopEverything(releaseActivity: false)
    }

    private func handlePeriodicTick() {
        guard settings.folderRulesEnabled, !settings.folderRulesPaused else { return }
        runAllNow(manual: false)
    }

    private func stopEverything(releaseActivity: Bool) {
        monitor.stop()
        runAllTask?.cancel()
        runAllTask = nil
        dedupeTask?.cancel()
        dedupeTask = nil
        for task in activeTasks.values { task.cancel() }
        activeTasks.removeAll()
        stabilityByFolder.removeAll()
        dedupe = DedupeSessionState()
        isRunning = false
        if releaseActivity { store.releaseActivityCache() }
    }

    private func dismissPalette() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette()
    }
}
