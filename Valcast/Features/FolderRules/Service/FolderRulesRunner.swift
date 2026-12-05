import AppKit
import Darwin
import Foundation
import OSLog

/// Dry-run preview item shown in Settings before rules run or save.
struct RulePreviewItem: Identifiable, Equatable, Sendable {
    var id = UUID()
    var filePath: String
    var fileName: String
    var ruleName: String
    var actionSummary: String
    var proposedDestination: String?
    var captures: [String] = []
    var isWarning = false
    /// Non-nil when the file matches conditions now but is still waiting on the rule's dwell delay.
    var pendingDelaySeconds: TimeInterval?
}

struct FolderRunReport: Sendable {
    var entries: [FolderRuleActivityEntry]
    var notifications: [String]
    var filesTouched: Int
    var errors: Int
    var hadUnstableFiles = false
    var matchedKeys: Set<String> = []
}

struct FileStabilityMark: Sendable {
    var sizeBytes: Int64
    var modified: Date
}

struct TrashCleanupResult: Sendable {
    var removedCount: Int
    var needsFullDiskAccess: Bool
}

/// Executes folder hygiene, custom rules, dry-run previews, Trash cleanup, and Undo off-main.
nonisolated enum FolderRulesRunner {
    private static let logger = Logger(subsystem: "com.rovapin.valcast", category: "FolderRules")

    // MARK: - Dry-run previews (strictly read-only)

    @concurrent
    static func previewRule(
        _ rule: FolderRule,
        in folder: WatchedFolder,
        now: Date = .now
    ) async -> [RulePreviewItem] {
        let rootURL = folder.url
        guard FileManager.default.fileExists(atPath: rootURL.path) else { return [] }
        let entries = FileContentInspector.scanEntries(in: rootURL, maxDepth: folder.includeSubfoldersDepth)
        let dupes = FolderRuleEngine.needsDuplicateCheck(rule.conditionGroup)
            ? duplicateURLSet(from: entries) : Set<URL>()
        let subfolders = FileContentInspector.scanDirectSubfolderNames(in: rootURL)
        var results: [RulePreviewItem] = []

        for file in entries {
            if Task.isCancelled { return [] }
            if FolderSafetyPolicy.isSystemMetadataFile(file.fullName)
                || DownloadStabilityPolicy.isPartialDownload(fullName: file.fullName)
            {
                continue
            }
            let context = makeContext(now: now, duplicates: dupes)
            let match = FolderRuleEngine.evaluate(group: rule.conditionGroup, file: file, context: context)
            guard match.matched else { continue }

            let pending = FolderRuleEngine.remainingDelay(for: file, rule: rule, now: now)
            let summary = await previewActionsSummary(
                rule.actions, for: file, rootURL: rootURL, captures: match.captures,
                existingSubfolders: subfolders)
            results.append(
                RulePreviewItem(
                    filePath: file.url.path,
                    fileName: file.relativePath,
                    ruleName: rule.name,
                    actionSummary: summary.description,
                    proposedDestination: summary.destination,
                    captures: match.captures,
                    isWarning: summary.isWarning,
                    pendingDelaySeconds: pending))
        }
        return results
    }

    /// Each condition's verdict for one file, for the editor's Test a File; never runs an action.
    static func explainRule(
        _ rule: FolderRule,
        fileURL: URL,
        in folder: WatchedFolder,
        now: Date = .now
    ) -> [UUID: Bool]? {
        let rootURL = folder.url.standardizedFileURL
        let fileURL = fileURL.standardizedFileURL
        let depth = max(0, fileURL.pathComponents.count - rootURL.pathComponents.count - 1)
        guard let file = FileContentInspector.snapshot(of: fileURL, rootURL: rootURL, depth: depth)
        else { return nil }
        let dupes = FolderRuleEngine.needsDuplicateCheck(rule.conditionGroup)
            ? Set(
                duplicateURLSet(
                    from: FileContentInspector.scanEntries(
                        in: rootURL, maxDepth: folder.includeSubfoldersDepth)
                ).map(\.standardizedFileURL))
            : Set<URL>()
        return FolderRuleEngine.explain(
            group: rule.conditionGroup, file: file, context: makeContext(now: now, duplicates: dupes))
    }

    @concurrent
    static func previewFolder(
        _ folder: WatchedFolder,
        now: Date = .now
    ) async -> [RulePreviewItem] {
        let rootURL = folder.url
        guard FileManager.default.fileExists(atPath: rootURL.path) else { return [] }
        var items: [RulePreviewItem] = []
        let entries = FileContentInspector.scanEntries(in: rootURL, maxDepth: folder.includeSubfoldersDepth)

        // Hygiene preview
        if folder.hygiene.removeDSStore {
            for file in entries where file.fullName == ".DS_Store" {
                items.append(
                    RulePreviewItem(
                        filePath: file.url.path, fileName: file.relativePath,
                        ruleName: String(localized: "Smart Hygiene"),
                        actionSummary: String(localized: "Remove .DS_Store")))
            }
        }
        for stale in FolderHygienePlanner.stalePartialDownloads(files: entries, config: folder.hygiene, now: now) {
            items.append(
                RulePreviewItem(
                    filePath: stale.url.path, fileName: stale.relativePath,
                    ruleName: String(localized: "Smart Hygiene"),
                    actionSummary: String(localized: "Move stale partial download to Trash")))
        }
        for installer in FolderHygienePlanner.installersToTrash(files: entries, config: folder.hygiene, now: now) {
            items.append(
                RulePreviewItem(
                    filePath: installer.url.path, fileName: installer.relativePath,
                    ruleName: String(localized: "Smart Hygiene"),
                    actionSummary: String(localized: "Move installer to Trash")))
        }
        if folder.hygiene.deduplicateFiles {
            let groups = scanDuplicates(in: rootURL, strategy: folder.hygiene.deduplicateStrategy)
            for group in groups {
                for duplicate in group.duplicates {
                    items.append(
                        RulePreviewItem(
                            filePath: duplicate.url.path, fileName: duplicate.fullName,
                            ruleName: String(localized: "Smart Hygiene"),
                            actionSummary: String(
                                localized: "Trash duplicate (keep \(group.keeper.fullName))")))
                }
            }
        }
        if folder.hygiene.pruneEmptyFolders {
            let nodes = FileContentInspector.scanFolderTree(in: rootURL)
            let plan = FolderHygienePlanner.planEmptyFolderPrune(
                nodes: nodes, keepFolderNames: folder.hygiene.keepFolderNames)
            for emptyFolder in plan.foldersToRemove {
                items.append(
                    RulePreviewItem(
                        filePath: emptyFolder.url.path, fileName: emptyFolder.relativePath,
                        ruleName: String(localized: "Smart Hygiene"),
                        actionSummary: String(localized: "Prune empty folder")))
            }
        }

        // Custom rules preview
        let enabledRules = folder.rules.filter(\.isEnabled)
        let needsDupes = enabledRules.contains { FolderRuleEngine.needsDuplicateCheck($0.conditionGroup) }
        let dupes = needsDupes ? duplicateURLSet(from: entries) : Set<URL>()
        let subfolders = FileContentInspector.scanDirectSubfolderNames(in: rootURL)

        for file in entries {
            if Task.isCancelled { return [] }
            if FolderSafetyPolicy.isSystemMetadataFile(file.fullName)
                || DownloadStabilityPolicy.isPartialDownload(fullName: file.fullName)
            {
                continue
            }
            let context = makeContext(now: now, duplicates: dupes)
            for rule in enabledRules {
                let match = FolderRuleEngine.evaluate(
                    group: rule.conditionGroup, file: file, context: context)
                guard match.matched else { continue }
                let pending = FolderRuleEngine.remainingDelay(for: file, rule: rule, now: now)
                let summary = await previewActionsSummary(
                    rule.actions, for: file, rootURL: rootURL, captures: match.captures,
                    existingSubfolders: subfolders)
                items.append(
                    RulePreviewItem(
                        filePath: file.url.path,
                        fileName: file.relativePath,
                        ruleName: rule.name,
                        actionSummary: summary.description,
                        proposedDestination: summary.destination,
                        captures: match.captures,
                        isWarning: summary.isWarning,
                        pendingDelaySeconds: pending))
                if !rule.continueMatching { break }
            }
        }
        return items
    }

    static func scanDuplicates(
        in folderURL: URL, strategy: DedupeKeepStrategy = .oldestThenShortestName
    ) -> [DedupeGroup] {
        let entries = FileContentInspector.scanEntries(in: folderURL, maxDepth: 0)
        let candidates = entries.compactMap { entry -> DedupeCandidate? in
            guard !entry.isDirectory, !FolderSafetyPolicy.isSystemMetadataFile(entry.fullName),
                !DownloadStabilityPolicy.isPartialDownload(fullName: entry.fullName)
            else { return nil }
            return DedupeCandidate(
                url: entry.url, fullName: entry.fullName, sizeBytes: entry.sizeBytes,
                dateAdded: entry.dateAdded, dateCreated: entry.dateCreated,
                dateModified: entry.dateModified)
        }
        return FolderHygienePlanner.planDeduplication(
            candidates: candidates, strategy: strategy,
            hashProvider: { FileContentInspector.sha256Hex(of: $0) })
    }

    // MARK: - Execution

    @concurrent
    static func runFolder(
        _ folder: WatchedFolder,
        allowPermanentDelete: Bool,
        stability: [String: FileStabilityMark],
        enforceStability: Bool,
        suppressedPaths: Set<String> = [],
        alreadyMatchedKeys: Set<String> = [],
        onlyRuleID: UUID? = nil,
        respectDelays: Bool = true,
        now: Date = .now
    ) async -> (report: FolderRunReport, updatedStability: [String: FileStabilityMark]) {
        guard !Task.isCancelled else {
            return (
                FolderRunReport(entries: [], notifications: [], filesTouched: 0, errors: 0),
                stability
            )
        }
        let homePath = FileManager.default.homeDirectoryForCurrentUser.path
        guard FolderSafetyPolicy.isSafeWatchedFolder(path: folder.path, homePath: homePath) else {
            return (
                FolderRunReport(entries: [], notifications: [], filesTouched: 0, errors: 1),
                stability
            )
        }
        let rootURL = folder.url
        guard FileManager.default.fileExists(atPath: rootURL.path) else {
            return (FolderRunReport(entries: [], notifications: [], filesTouched: 0, errors: 0), stability)
        }

        var nextStability = stability
        var activityEntries: [FolderRuleActivityEntry] = []
        var notifications: [String] = []
        var errors = 0
        var hadUnstableFiles = false
        var matchedKeys = alreadyMatchedKeys

        let entries = FileContentInspector.scanEntries(in: rootURL, maxDepth: folder.includeSubfoldersDepth)
        var consumedPaths = Set<String>()

        // 1. Smart Hygiene: .DS_Store cleanup (regular files only, never directories or symlinks)
        if folder.hygiene.removeDSStore {
            for file in entries where !file.isDirectory && file.fullName == ".DS_Store" {
                if Task.isCancelled { break }
                do {
                    try removeRegularFileOnly(at: file.url)
                    consumedPaths.insert(file.url.path)
                    activityEntries.append(
                        FolderRuleActivityEntry(
                            timestamp: now, folderID: folder.id, folderName: folder.name,
                            ruleName: String(localized: "Smart Hygiene"), fileName: file.fullName,
                            actionSummary: String(localized: "Removed .DS_Store"),
                            sourcePath: file.url.path, undoKind: .none))
                } catch {
                    errors += 1
                }
            }
        }

        // 2. Smart Hygiene: stale partial downloads
        if !Task.isCancelled {
            for stale in FolderHygienePlanner.stalePartialDownloads(files: entries, config: folder.hygiene, now: now) {
                if Task.isCancelled { break }
                if let entry = trashFile(
                    at: stale.url, folderID: folder.id, folderName: folder.name,
                    ruleName: String(localized: "Smart Hygiene"),
                    summary: String(localized: "Trashed stale partial download"), now: now)
                {
                    activityEntries.append(entry)
                    if entry.errorMessage == nil { consumedPaths.insert(stale.url.path) } else { errors += 1 }
                }
            }
        }

        // 3. Smart Hygiene: installers (.dmg/.pkg)
        if !Task.isCancelled {
            for installer in FolderHygienePlanner.installersToTrash(files: entries, config: folder.hygiene, now: now) {
                if Task.isCancelled { break }
                guard !consumedPaths.contains(installer.url.path) else { continue }
                guard !enforceStability || checkStable(installer, stability: &nextStability, now: now) else { continue }
                if let entry = trashFile(
                    at: installer.url, folderID: folder.id, folderName: folder.name,
                    ruleName: String(localized: "Smart Hygiene"),
                    summary: String(localized: "Trashed installer"), now: now)
                {
                    activityEntries.append(entry)
                    if entry.errorMessage == nil { consumedPaths.insert(installer.url.path) } else { errors += 1 }
                }
            }
        }

        // 4. Smart Hygiene: auto-deduplicate (re-verifies keeper hash before trashing each copy)
        if !Task.isCancelled, folder.hygiene.deduplicateFiles {
            let groups = scanDuplicates(in: rootURL, strategy: folder.hygiene.deduplicateStrategy)
            for group in groups {
                if Task.isCancelled { break }
                guard isRegularFile(at: group.keeper.url),
                    FileContentInspector.sha256Hex(of: group.keeper.url) == group.hash
                else { continue }
                let keeperStandardPath = group.keeper.url.standardizedFileURL.path
                for dup in group.duplicates where !consumedPaths.contains(dup.url.path) {
                    if Task.isCancelled { break }
                    guard dup.url.standardizedFileURL.path != keeperStandardPath,
                        isRegularFile(at: dup.url),
                        FileContentInspector.sha256Hex(of: dup.url) == group.hash
                    else { continue }
                    if let entry = trashFile(
                        at: dup.url, folderID: folder.id, folderName: folder.name,
                        ruleName: String(localized: "Smart Hygiene"),
                        summary: String(localized: "Trashed duplicate (kept \(group.keeper.fullName))"),
                        now: now)
                    {
                        activityEntries.append(entry)
                        if entry.errorMessage == nil { consumedPaths.insert(dup.url.path) } else { errors += 1 }
                    }
                }
            }
        }

        // 5. Custom Rules
        let enabledRules: [FolderRule] = if let onlyRuleID {
            folder.rules.filter { $0.id == onlyRuleID }
        } else {
            folder.rules.filter(\.isEnabled)
        }
        if !Task.isCancelled, !enabledRules.isEmpty {
            let freshEntries = FileContentInspector.scanEntries(
                in: rootURL, maxDepth: folder.includeSubfoldersDepth)
            let needsDupes = enabledRules.contains { FolderRuleEngine.needsDuplicateCheck($0.conditionGroup) }
            let dupes = needsDupes ? duplicateURLSet(from: freshEntries) : Set<URL>()
            let subfolders = FileContentInspector.scanDirectSubfolderNames(in: rootURL)

            for file in freshEntries {
                if Task.isCancelled { break }
                guard !consumedPaths.contains(file.url.path) else { continue }
                if FolderSafetyPolicy.isSystemMetadataFile(file.fullName)
                    || DownloadStabilityPolicy.isPartialDownload(fullName: file.fullName)
                {
                    continue
                }
                if suppressedPaths.contains(file.url.path) { continue }
                if enforceStability, !checkStable(file, stability: &nextStability, now: now) {
                    hadUnstableFiles = true
                    continue
                }

                let context = makeContext(now: now, duplicates: dupes)
                var currentFile = file
                var fileGone = false

                for rule in enabledRules {
                    if Task.isCancelled { break }
                    guard !fileGone else { break }
                    let matchKey = "\(rule.id.uuidString)|\(currentFile.url.path)|\(Int(currentFile.dateModified.timeIntervalSince1970))"
                    if onlyRuleID == nil, matchedKeys.contains(matchKey) { continue }
                    let match = FolderRuleEngine.evaluate(
                        group: rule.conditionGroup, file: currentFile, context: context)
                    guard match.matched else { continue }
                    if respectDelays, FolderRuleEngine.remainingDelay(for: currentFile, rule: rule, now: now) != nil {
                        continue
                    }
                    matchedKeys.insert(matchKey)

                    for action in rule.actions {
                        if Task.isCancelled { break }
                        guard !fileGone else { break }
                        let outcome = await executeAction(
                            action, on: currentFile, rootURL: rootURL, folder: folder,
                            ruleName: rule.name, captures: match.captures,
                            existingSubfolders: subfolders,
                            allowPermanentDelete: allowPermanentDelete, now: now)
                        if let entry = outcome.entry {
                            activityEntries.append(entry)
                            if entry.errorMessage != nil { errors += 1 }
                        }
                        for extra in outcome.extraEntries {
                            activityEntries.append(extra)
                            if extra.errorMessage != nil { errors += 1 }
                        }
                        if let notice = outcome.notification { notifications.append(notice) }
                        if let newURL = outcome.updatedURL, newURL != currentFile.url {
                            if let updated = FileContentInspector.snapshot(
                                of: newURL, rootURL: rootURL, depth: currentFile.depth)
                            {
                                currentFile = updated
                            } else {
                                fileGone = true
                            }
                        }
                        if outcome.fileRemoved { fileGone = true }
                    }
                    if !rule.continueMatching { break }
                }
            }
        }

        // 6. Smart Hygiene: bottom-up recursive empty folder pruning (runs AFTER moves/trashes!)
        if !Task.isCancelled, folder.hygiene.pruneEmptyFolders {
            let nodes = FileContentInspector.scanFolderTree(in: rootURL)
            let plan = FolderHygienePlanner.planEmptyFolderPrune(
                nodes: nodes, keepFolderNames: folder.hygiene.keepFolderNames)
            for dsStore in plan.dsStoreFilesToRemove {
                if Task.isCancelled { break }
                try? removeRegularFileOnly(at: dsStore)
            }
            for emptyFolder in plan.foldersToRemove {
                if Task.isCancelled { break }
                do {
                    var trashedURL: NSURL?
                    try FileManager.default.trashItem(at: emptyFolder.url, resultingItemURL: &trashedURL)
                    activityEntries.append(
                        FolderRuleActivityEntry(
                            timestamp: now, folderID: folder.id, folderName: folder.name,
                            ruleName: String(localized: "Smart Hygiene"),
                            fileName: emptyFolder.relativePath,
                            actionSummary: String(localized: "Pruned empty folder"),
                            sourcePath: emptyFolder.url.path,
                            destinationPath: (trashedURL as URL?)?.path,
                            undoKind: trashedURL != nil ? .restoreFromTrash : .none))
                } catch {
                    errors += 1
                    Self.logger.error("Failed pruning empty folder \(emptyFolder.relativePath): \(error.localizedDescription)")
                }
            }
        }

        // Prune stale stability entries for files that no longer exist.
        nextStability = nextStability.filter { FileManager.default.fileExists(atPath: $0.key) }

        let report = FolderRunReport(
            entries: activityEntries,
            notifications: notifications,
            filesTouched: activityEntries.filter { $0.errorMessage == nil }.count,
            errors: errors,
            hadUnstableFiles: hadUnstableFiles,
            matchedKeys: matchedKeys)
        return (report, nextStability)
    }

    /// Re-verifies each keeper and duplicate hash before trashing copies from the De-duplicate UI.
    @concurrent
    static func trashVerifiedDuplicates(
        batches: [VerifiedDuplicateBatch], folderID: UUID?, folderName: String,
        ruleName: String, now: Date = .now
    ) async -> [FolderRuleActivityEntry] {
        var entries: [FolderRuleActivityEntry] = []
        for batch in batches {
            if Task.isCancelled { break }
            let keeperURL = URL(filePath: batch.keeperPath)
            guard isRegularFile(at: keeperURL),
                FileContentInspector.sha256Hex(of: keeperURL) == batch.expectedHash
            else { continue }
            let keeperStandardPath = keeperURL.standardizedFileURL.path
            for dupPath in batch.duplicatePaths {
                if Task.isCancelled { break }
                let dupURL = URL(filePath: dupPath)
                guard dupURL.standardizedFileURL.path != keeperStandardPath,
                    isRegularFile(at: dupURL),
                    FileContentInspector.sha256Hex(of: dupURL) == batch.expectedHash
                else { continue }
                if let entry = trashFile(
                    at: dupURL, folderID: folderID, folderName: folderName,
                    ruleName: ruleName, summary: String(localized: "Moved duplicate to Trash"), now: now)
                {
                    entries.append(entry)
                }
            }
        }
        return entries
    }

    /// Executes Trash retention only with explicit permanent-delete consent, skipping recent/undoable items.
    @concurrent
    static func runTrashCleanup(
        config: TrashManagementConfig,
        allowPermanentDelete: Bool,
        protectedTrashPaths: Set<String> = [],
        now: Date = .now
    ) async -> TrashCleanupResult {
        guard config.isEnabled, allowPermanentDelete, !Task.isCancelled else {
            return TrashCleanupResult(removedCount: 0, needsFullDiskAccess: false)
        }
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appending(
            path: ".Trash", directoryHint: .isDirectory)
        let urls: [URL]
        do {
            urls = try FileManager.default.contentsOfDirectory(
                at: trashURL,
                includingPropertiesForKeys: [
                    .addedToDirectoryDateKey,
                    .totalFileAllocatedSizeKey, .fileSizeKey
                ],
                options: [])
        } catch {
            let nsError = error as NSError
            let denied =
                (nsError.domain == NSCocoaErrorDomain && nsError.code == NSFileReadNoPermissionError)
                || (nsError.domain == NSPOSIXErrorDomain && (nsError.code == EPERM || nsError.code == EACCES))
            return TrashCleanupResult(removedCount: 0, needsFullDiskAccess: denied)
        }

        let items: [TrashItem] = urls.compactMap { url in
            guard url.lastPathComponent != ".DS_Store" else { return nil }
            let values = try? url.resourceValues(forKeys: [
                .addedToDirectoryDateKey,
                .totalFileAllocatedSizeKey, .fileSizeKey
            ])
            // Skip items lacking an added-to-Trash date rather than mistaking an old mtime as old Trash.
            guard let dateTrashed = values?.addedToDirectoryDate else { return nil }
            let size = Int64(values?.totalFileAllocatedSize ?? values?.fileSize ?? 0)
            return TrashItem(url: url, name: url.lastPathComponent, sizeBytes: size, dateTrashed: dateTrashed)
        }

        let plan = FolderHygienePlanner.planTrashCleanup(
            items: items, config: config, now: now, protectedPaths: protectedTrashPaths)
        var removed = 0
        for item in plan.itemsToDelete {
            if Task.isCancelled { break }
            do {
                try FileManager.default.removeItem(at: item.url)
                removed += 1
            } catch {
                Self.logger.error("Trash cleanup failed for \(item.name): \(error.localizedDescription)")
            }
        }
        return TrashCleanupResult(removedCount: removed, needsFullDiskAccess: false)
    }

    /// Reverses a recorded move, rename, trash, or tag mutation.
    static func undo(_ entry: FolderRuleActivityEntry) throws {
        guard entry.canUndo else { return }
        let fm = FileManager.default
        let sourceURL = URL(filePath: entry.sourcePath)

        switch entry.undoKind {
        case .moveBack, .restoreFromTrash:
            guard let destinationPath = entry.destinationPath else {
                throw UndoError.missingDestination
            }
            let currentURL = URL(filePath: destinationPath)
            guard fm.fileExists(atPath: currentURL.path) else {
                throw UndoError.itemNoLongerExists
            }
            let parent = sourceURL.deletingLastPathComponent()
            try fm.createDirectory(at: parent, withIntermediateDirectories: true)
            let restoreURL: URL
            if fm.fileExists(atPath: sourceURL.path) {
                let existing = Set((try? fm.contentsOfDirectory(atPath: parent.path)) ?? [])
                restoreURL = ConflictResolver.nextAvailableURL(
                    for: sourceURL, existingLowercased: Set(existing.map { $0.lowercased() }))
            } else {
                restoreURL = sourceURL
            }
            try fm.moveItem(at: currentURL, to: restoreURL)

        case .restoreTags:
            guard fm.fileExists(atPath: sourceURL.path) else { throw UndoError.itemNoLongerExists }
            if let previousTags = entry.previousTags {
                try (sourceURL as NSURL).setResourceValue(previousTags, forKey: .tagNamesKey)
            }
            if let previousLabel = entry.previousColorLabel {
                try (sourceURL as NSURL).setResourceValue(previousLabel, forKey: .labelNumberKey)
            }

        case .none:
            break
        }
    }

    enum UndoError: LocalizedError {
        case missingDestination
        case itemNoLongerExists

        var errorDescription: String? {
            switch self {
            case .missingDestination: String(localized: "Original location is unavailable.")
            case .itemNoLongerExists: String(localized: "The file is no longer at its recorded location.")
            }
        }
    }

    // MARK: - Private helpers

    private struct ActionOutcome {
        var entry: FolderRuleActivityEntry?
        var extraEntries: [FolderRuleActivityEntry] = []
        var updatedURL: URL?
        var fileRemoved = false
        var notification: String?
    }

    private static func executeAction(
        _ action: RuleAction,
        on file: FolderFileSnapshot,
        rootURL: URL,
        folder: WatchedFolder,
        ruleName: String,
        captures: [String],
        existingSubfolders: [String],
        allowPermanentDelete: Bool,
        now: Date
    ) async -> ActionOutcome {
        switch action.kind {
        case .autoCategorize(let config):
            guard let subpath = SmartCategorizer.resolveSubfolder(for: file, config: config) else {
                return ActionOutcome()
            }
            let targetDir = rootURL.appending(path: subpath, directoryHint: .isDirectory)
            return moveOrCopy(
                file: file, toDirectory: targetDir, newName: file.fullName, copy: false,
                conflict: config.conflict, folder: folder, ruleName: ruleName,
                summaryPrefix: String(localized: "Categorized into \(subpath)"), now: now)

        case .sortIntoSubfolder(let pattern, let conflict):
            let subpath = PatternTokenExpander.expandSubfolder(
                pattern: pattern, file: file, captures: captures)
            guard !subpath.isEmpty else { return ActionOutcome() }
            let targetDir = rootURL.appending(path: subpath, directoryHint: .isDirectory)
            return moveOrCopy(
                file: file, toDirectory: targetDir, newName: file.fullName, copy: false,
                conflict: conflict, folder: folder, ruleName: ruleName,
                summaryPrefix: String(localized: "Sorted into \(subpath)"), now: now)

        case .move(let destination, let conflict):
            let expanded = (destination as NSString).expandingTildeInPath
            let targetDir = URL(filePath: expanded, directoryHint: .isDirectory)
            return moveOrCopy(
                file: file, toDirectory: targetDir, newName: file.fullName, copy: false,
                conflict: conflict, folder: folder, ruleName: ruleName,
                summaryPrefix: String(localized: "Moved to \(targetDir.lastPathComponent)"), now: now)

        case .copy(let destination, let conflict):
            let expanded = (destination as NSString).expandingTildeInPath
            let targetDir = URL(filePath: expanded, directoryHint: .isDirectory)
            return moveOrCopy(
                file: file, toDirectory: targetDir, newName: file.fullName, copy: true,
                conflict: conflict, folder: folder, ruleName: ruleName,
                summaryPrefix: String(localized: "Copied to \(targetDir.lastPathComponent)"), now: now)

        case .rename(let pattern, let conflict):
            let newName = PatternTokenExpander.expandFileName(
                pattern: pattern, file: file, captures: captures)
            guard newName != file.fullName else { return ActionOutcome() }
            let targetDir = file.url.deletingLastPathComponent()
            return moveOrCopy(
                file: file, toDirectory: targetDir, newName: newName, copy: false,
                conflict: conflict, folder: folder, ruleName: ruleName,
                summaryPrefix: String(localized: "Renamed to \(newName)"), now: now)

        case .sortWithAI(let config):
            // Never silently move files unless the user explicitly enabled autoApply on this rule.
            guard config.autoApply else { return ActionOutcome() }
            guard let suggestion = await FolderAISortService.suggestSubfolder(
                for: file, existingSubfolders: existingSubfolders, config: config)
            else { return ActionOutcome() }
            let targetDir = rootURL.appending(path: suggestion, directoryHint: .isDirectory)
            return moveOrCopy(
                file: file, toDirectory: targetDir, newName: file.fullName, copy: false,
                conflict: config.conflict, folder: folder, ruleName: ruleName,
                summaryPrefix: String(localized: "AI sorted into \(suggestion)"), now: now)

        case .addTags(let tags):
            return mutateTags(file: file, folder: folder, ruleName: ruleName, now: now) { existing in
                var merged = existing
                for tag in tags where !merged.contains(where: { $0.caseInsensitiveCompare(tag) == .orderedSame }) {
                    merged.append(tag)
                }
                return merged
            }

        case .removeTags(let tags):
            let drop = Set(tags.map { $0.lowercased() })
            return mutateTags(file: file, folder: folder, ruleName: ruleName, now: now) { existing in
                existing.filter { !drop.contains($0.lowercased()) }
            }

        case .setTags(let tags):
            return mutateTags(file: file, folder: folder, ruleName: ruleName, now: now) { _ in tags }

        case .setColorLabel(let label):
            let previousLabel = (try? file.url.resourceValues(forKeys: [.labelNumberKey]).labelNumber) ?? 0
            do {
                try (file.url as NSURL).setResourceValue(label.rawValue, forKey: .labelNumberKey)
                return ActionOutcome(
                    entry: FolderRuleActivityEntry(
                        timestamp: now, folderID: folder.id, folderName: folder.name,
                        ruleName: ruleName, fileName: file.fullName,
                        actionSummary: String(localized: "Set color label to \(label.title)"),
                        sourcePath: file.url.path, previousColorLabel: previousLabel,
                        undoKind: .restoreTags))
            } catch {
                return failedOutcome(file: file, folder: folder, ruleName: ruleName, error: error, now: now)
            }

        case .moveToTrash:
            let entry = trashFile(
                at: file.url, folderID: folder.id, folderName: folder.name,
                ruleName: ruleName, summary: String(localized: "Moved to Trash"), now: now)
            return ActionOutcome(entry: entry, fileRemoved: entry?.errorMessage == nil)

        case .deletePermanently:
            guard allowPermanentDelete else {
                return ActionOutcome(
                    entry: FolderRuleActivityEntry(
                        timestamp: now, folderID: folder.id, folderName: folder.name,
                        ruleName: ruleName, fileName: file.fullName,
                        actionSummary: String(localized: "Permanent delete blocked by safety setting"),
                        sourcePath: file.url.path, undoKind: .none,
                        errorMessage: String(localized: "Enable Permanent Delete in Folder Rules settings.")))
            }
            do {
                try FileManager.default.removeItem(at: file.url)
                return ActionOutcome(
                    entry: FolderRuleActivityEntry(
                        timestamp: now, folderID: folder.id, folderName: folder.name,
                        ruleName: ruleName, fileName: file.fullName,
                        actionSummary: String(localized: "Deleted permanently"),
                        sourcePath: file.url.path, undoKind: .none),
                    fileRemoved: true)
            } catch {
                return failedOutcome(file: file, folder: folder, ruleName: ruleName, error: error, now: now)
            }

        case .unarchive(let trashArchiveAfter):
            return runDittoUnarchive(
                file: file, trashAfter: trashArchiveAfter, folder: folder, ruleName: ruleName, now: now)

        case .archive(let trashOriginalAfter):
            return runDittoArchive(
                file: file, trashAfter: trashOriginalAfter, folder: folder, ruleName: ruleName, now: now)

        case .runShortcut(let name):
            let trimmed = name.trimmingCharacters(in: .whitespacesAndNewlines)
            guard !trimmed.isEmpty else { return ActionOutcome() }
            do {
                let result = try await ToolRunner.run(
                    URL(filePath: "/usr/bin/shortcuts"), ["run", trimmed, "-i", file.url.path],
                    timeout: 60)
                guard result.succeeded else {
                    throw NSError(
                        domain: "FolderRules", code: Int(result.status),
                        userInfo: [NSLocalizedDescriptionKey: result.tail])
                }
                return ActionOutcome(
                    entry: FolderRuleActivityEntry(
                        timestamp: now, folderID: folder.id, folderName: folder.name,
                        ruleName: ruleName, fileName: file.fullName,
                        actionSummary: String(localized: "Ran Shortcut “\(trimmed)”"),
                        sourcePath: file.url.path, undoKind: .none))
            } catch {
                return failedOutcome(file: file, folder: folder, ruleName: ruleName, error: error, now: now)
            }

        case .runShellScript(let script):
            guard !script.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else {
                return ActionOutcome()
            }
            return runShellScript(script, on: file, folder: folder, ruleName: ruleName, now: now)

        case .openFile:
            _ = await MainActor.run { NSWorkspace.shared.open(file.url) }
            return ActionOutcome(
                entry: FolderRuleActivityEntry(
                    timestamp: now, folderID: folder.id, folderName: folder.name,
                    ruleName: ruleName, fileName: file.fullName,
                    actionSummary: String(localized: "Opened file"),
                    sourcePath: file.url.path, undoKind: .none))

        case .revealInFinder:
            await MainActor.run { NSWorkspace.shared.activateFileViewerSelecting([file.url]) }
            return ActionOutcome(
                entry: FolderRuleActivityEntry(
                    timestamp: now, folderID: folder.id, folderName: folder.name,
                    ruleName: ruleName, fileName: file.fullName,
                    actionSummary: String(localized: "Revealed in Finder"),
                    sourcePath: file.url.path, undoKind: .none))

        case .notify(let message):
            let expanded = PatternTokenExpander.expand(
                pattern: message, file: file, captures: captures)
            return ActionOutcome(
                entry: FolderRuleActivityEntry(
                    timestamp: now, folderID: folder.id, folderName: folder.name,
                    ruleName: ruleName, fileName: file.fullName,
                    actionSummary: String(localized: "Notified: \(expanded)"),
                    sourcePath: file.url.path, undoKind: .none),
                notification: expanded)
        }
    }

    private static func moveOrCopy(
        file: FolderFileSnapshot,
        toDirectory targetDir: URL,
        newName: String,
        copy: Bool,
        conflict: ConflictPolicy,
        folder: WatchedFolder,
        ruleName: String,
        summaryPrefix: String,
        now: Date
    ) -> ActionOutcome {
        let fm = FileManager.default
        let desiredURL = targetDir.appending(path: newName)
        if desiredURL.standardizedFileURL.path == file.url.standardizedFileURL.path {
            return ActionOutcome()
        }

        do {
            try fm.createDirectory(at: targetDir, withIntermediateDirectories: true)
            let existing = Set((try? fm.contentsOfDirectory(atPath: targetDir.path)) ?? [])
            let resolution = ConflictResolver.resolve(
                desiredURL: desiredURL,
                existingNamesInDirectory: existing,
                policy: conflict,
                isIdentical: {
                    guard !file.isDirectory,
                        let existingSize = try? desiredURL.resourceValues(forKeys: [.fileSizeKey]).fileSize,
                        Int64(existingSize) == file.sizeBytes,
                        let srcHash = FileContentInspector.sha256Hex(of: file.url),
                        let dstHash = FileContentInspector.sha256Hex(of: desiredURL)
                    else { return false }
                    return srcHash == dstHash
                })

            switch resolution {
            case .skip:
                return ActionOutcome()
            case .trashSourceAsDuplicate:
                let entry = trashFile(
                    at: file.url, folderID: folder.id, folderName: folder.name,
                    ruleName: ruleName,
                    summary: String(localized: "Trashed identical duplicate at destination"), now: now)
                return ActionOutcome(entry: entry, fileRemoved: entry?.errorMessage == nil)
            case .replace(let destination):
                var replacedTrashURL: NSURL?
                if fm.fileExists(atPath: destination.path) {
                    try fm.trashItem(at: destination, resultingItemURL: &replacedTrashURL)
                }
                if copy {
                    try fm.copyItem(at: file.url, to: destination)
                } else {
                    try fm.moveItem(at: file.url, to: destination)
                }
                var extras: [FolderRuleActivityEntry] = []
                if let trashed = replacedTrashURL as URL? {
                    extras.append(
                        FolderRuleActivityEntry(
                            timestamp: now, folderID: folder.id, folderName: folder.name,
                            ruleName: ruleName, fileName: destination.lastPathComponent,
                            actionSummary: String(localized: "Trashed replaced destination"),
                            sourcePath: destination.path, destinationPath: trashed.path,
                            undoKind: .restoreFromTrash))
                }
                return ActionOutcome(
                    entry: FolderRuleActivityEntry(
                        timestamp: now, folderID: folder.id, folderName: folder.name,
                        ruleName: ruleName, fileName: file.fullName,
                        actionSummary: summaryPrefix,
                        sourcePath: file.url.path, destinationPath: destination.path,
                        undoKind: copy ? .none : .moveBack),
                    extraEntries: extras,
                    updatedURL: copy ? file.url : destination)
            case .write(let destination):
                if copy {
                    try fm.copyItem(at: file.url, to: destination)
                } else {
                    try fm.moveItem(at: file.url, to: destination)
                }
                return ActionOutcome(
                    entry: FolderRuleActivityEntry(
                        timestamp: now, folderID: folder.id, folderName: folder.name,
                        ruleName: ruleName, fileName: file.fullName,
                        actionSummary: summaryPrefix,
                        sourcePath: file.url.path, destinationPath: destination.path,
                        undoKind: copy ? .none : .moveBack),
                    updatedURL: copy ? file.url : destination)
            }
        } catch {
            return failedOutcome(file: file, folder: folder, ruleName: ruleName, error: error, now: now)
        }
    }

    private static func mutateTags(
        file: FolderFileSnapshot,
        folder: WatchedFolder,
        ruleName: String,
        now: Date,
        transform: ([String]) -> [String]
    ) -> ActionOutcome {
        let updated = transform(file.tags)
        guard updated != file.tags else { return ActionOutcome() }
        do {
            try (file.url as NSURL).setResourceValue(updated, forKey: .tagNamesKey)
            return ActionOutcome(
                entry: FolderRuleActivityEntry(
                    timestamp: now, folderID: folder.id, folderName: folder.name,
                    ruleName: ruleName, fileName: file.fullName,
                    actionSummary: String(localized: "Updated tags"),
                    sourcePath: file.url.path, previousTags: file.tags,
                    undoKind: .restoreTags))
        } catch {
            return failedOutcome(file: file, folder: folder, ruleName: ruleName, error: error, now: now)
        }
    }

    private static func runDittoUnarchive(
        file: FolderFileSnapshot, trashAfter: Bool, folder: WatchedFolder, ruleName: String, now: Date
    ) -> ActionOutcome {
        let destinationDir = file.url.deletingLastPathComponent()
        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-x", "-k", file.url.path, destinationDir.path]
        do {
            let exit = try process.runObservingExit()
            exit.wait()
            guard process.terminationStatus == 0 else {
                throw NSError(
                    domain: "FolderRules", code: Int(process.terminationStatus),
                    userInfo: [NSLocalizedDescriptionKey: String(localized: "Could not unarchive file.")])
            }
            var trashedURL: NSURL?
            if trashAfter {
                try FileManager.default.trashItem(at: file.url, resultingItemURL: &trashedURL)
            }
            return ActionOutcome(
                entry: FolderRuleActivityEntry(
                    timestamp: now, folderID: folder.id, folderName: folder.name,
                    ruleName: ruleName, fileName: file.fullName,
                    actionSummary: String(localized: "Unarchived"),
                    sourcePath: file.url.path, destinationPath: (trashedURL as URL?)?.path,
                    undoKind: trashAfter && trashedURL != nil ? .restoreFromTrash : .none),
                fileRemoved: trashAfter)
        } catch {
            return failedOutcome(file: file, folder: folder, ruleName: ruleName, error: error, now: now)
        }
    }

    private static func runDittoArchive(
        file: FolderFileSnapshot, trashAfter: Bool, folder: WatchedFolder, ruleName: String, now: Date
    ) -> ActionOutcome {
        let parent = file.url.deletingLastPathComponent()
        let desiredZip = parent.appending(path: "\(file.name).zip")
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: parent.path)) ?? [])
        let zipURL = ConflictResolver.nextAvailableURL(
            for: desiredZip, existingLowercased: Set(existing.map { $0.lowercased() }))
        let targetZip = existing.contains(desiredZip.lastPathComponent) ? zipURL : desiredZip

        let process = Process()
        process.executableURL = URL(filePath: "/usr/bin/ditto")
        process.arguments = ["-c", "-k", "--sequesterRsrc", "--keepParent", file.url.path, targetZip.path]
        do {
            let exit = try process.runObservingExit()
            exit.wait()
            guard process.terminationStatus == 0 else {
                throw NSError(
                    domain: "FolderRules", code: Int(process.terminationStatus),
                    userInfo: [NSLocalizedDescriptionKey: String(localized: "Could not create ZIP archive.")])
            }
            var trashedURL: NSURL?
            if trashAfter {
                try FileManager.default.trashItem(at: file.url, resultingItemURL: &trashedURL)
            }
            return ActionOutcome(
                entry: FolderRuleActivityEntry(
                    timestamp: now, folderID: folder.id, folderName: folder.name,
                    ruleName: ruleName, fileName: file.fullName,
                    actionSummary: String(localized: "Archived as \(targetZip.lastPathComponent)"),
                    sourcePath: file.url.path, destinationPath: (trashedURL as URL?)?.path ?? targetZip.path,
                    undoKind: trashAfter && trashedURL != nil ? .restoreFromTrash : .none),
                fileRemoved: trashAfter)
        } catch {
            return failedOutcome(file: file, folder: folder, ruleName: ruleName, error: error, now: now)
        }
    }

    private static func runShellScript(
        _ script: String, on file: FolderFileSnapshot, folder: WatchedFolder, ruleName: String, now: Date
    ) -> ActionOutcome {
        let process = Process()
        process.executableURL = URL(filePath: "/bin/zsh")
        process.arguments = ["-c", script, "--", file.url.path]
        process.standardInput = FileHandle.nullDevice
        process.standardOutput = FileHandle.nullDevice
        process.standardError = FileHandle.nullDevice
        var env = ProcessInfo.processInfo.environment
        env["VALCAST_FILE_PATH"] = file.url.path
        env["VALCAST_FILE_NAME"] = file.fullName
        env["VALCAST_FOLDER_PATH"] = folder.expandedPath
        process.environment = env
        do {
            let exit = try process.runObservingExit()
            guard exit.wait(timeout: .now() + .seconds(60)) else {
                process.terminate()
                _ = exit.wait(timeout: .now() + .seconds(2))
                throw NSError(
                    domain: "FolderRules", code: Int(ETIMEDOUT),
                    userInfo: [
                        NSLocalizedDescriptionKey: String(
                            localized: "Shell script timed out after 60 seconds.")
                    ])
            }
            guard process.terminationStatus == 0 else {
                throw NSError(
                    domain: "FolderRules", code: Int(process.terminationStatus),
                    userInfo: [
                        NSLocalizedDescriptionKey: String(
                            localized: "Shell script exited with status \(process.terminationStatus).")
                    ])
            }
            return ActionOutcome(
                entry: FolderRuleActivityEntry(
                    timestamp: now, folderID: folder.id, folderName: folder.name,
                    ruleName: ruleName, fileName: file.fullName,
                    actionSummary: String(localized: "Ran shell script"),
                    sourcePath: file.url.path, undoKind: .none))
        } catch {
            return failedOutcome(file: file, folder: folder, ruleName: ruleName, error: error, now: now)
        }
    }

    private static func isRegularFile(at url: URL) -> Bool {
        var st = stat()
        guard lstat(url.path, &st) == 0 else { return false }
        return (st.st_mode & S_IFMT) == S_IFREG
    }

    private static func removeRegularFileOnly(at url: URL) throws {
        guard isRegularFile(at: url) else {
            throw NSError(
                domain: NSPOSIXErrorDomain, code: Int(EISDIR),
                userInfo: [NSLocalizedDescriptionKey: "Refusing to remove non-regular file"])
        }
        guard unlink(url.path) == 0 else {
            throw NSError(domain: NSPOSIXErrorDomain, code: Int(errno))
        }
    }

    private static func trashFile(
        at url: URL, folderID: UUID?, folderName: String, ruleName: String, summary: String, now: Date
    ) -> FolderRuleActivityEntry? {
        do {
            var trashedURL: NSURL?
            try FileManager.default.trashItem(at: url, resultingItemURL: &trashedURL)
            return FolderRuleActivityEntry(
                timestamp: now, folderID: folderID, folderName: folderName,
                ruleName: ruleName, fileName: url.lastPathComponent,
                actionSummary: summary, sourcePath: url.path,
                destinationPath: (trashedURL as URL?)?.path,
                undoKind: trashedURL != nil ? .restoreFromTrash : .none)
        } catch {
            return FolderRuleActivityEntry(
                timestamp: now, folderID: folderID, folderName: folderName,
                ruleName: ruleName, fileName: url.lastPathComponent,
                actionSummary: summary, sourcePath: url.path, undoKind: .none,
                errorMessage: error.localizedDescription)
        }
    }

    private static func failedOutcome(
        file: FolderFileSnapshot, folder: WatchedFolder, ruleName: String, error: Error, now: Date
    ) -> ActionOutcome {
        ActionOutcome(
            entry: FolderRuleActivityEntry(
                timestamp: now, folderID: folder.id, folderName: folder.name,
                ruleName: ruleName, fileName: file.fullName,
                actionSummary: String(localized: "Action failed"),
                sourcePath: file.url.path, undoKind: .none,
                errorMessage: error.localizedDescription))
    }

    private static func checkStable(
        _ file: FolderFileSnapshot, stability: inout [String: FileStabilityMark], now: Date
    ) -> Bool {
        let key = file.url.path
        let previous = stability[key]
        let measuredSize: Int64
        let measuredModified: Date
        if file.isDirectory {
            let sig = FileContentInspector.directoryStabilitySignature(
                of: file.url, fallbackModified: file.dateModified)
            measuredSize = sig.sizeBytes
            measuredModified = sig.modified
        } else {
            measuredSize = file.sizeBytes
            measuredModified = file.dateModified
        }
        stability[key] = FileStabilityMark(sizeBytes: measuredSize, modified: measuredModified)
        return DownloadStabilityPolicy.isFileStable(
            previousSize: previous?.sizeBytes,
            previousModified: previous?.modified,
            currentSize: measuredSize,
            currentModified: measuredModified,
            now: now)
    }

    private static func duplicateURLSet(from entries: [FolderFileSnapshot]) -> Set<URL> {
        let candidates = entries.compactMap { entry -> DedupeCandidate? in
            guard !entry.isDirectory, entry.fullName != ".DS_Store" else { return nil }
            return DedupeCandidate(
                url: entry.url, fullName: entry.fullName, sizeBytes: entry.sizeBytes,
                dateAdded: entry.dateAdded, dateCreated: entry.dateCreated,
                dateModified: entry.dateModified)
        }
        let groups = FolderHygienePlanner.planDeduplication(
            candidates: candidates, strategy: .oldestThenShortestName,
            hashProvider: { FileContentInspector.sha256Hex(of: $0) })
        var dupes = Set<URL>()
        for group in groups {
            for duplicate in group.duplicates { dupes.insert(duplicate.url) }
        }
        return dupes
    }

    private static func makeContext(now: Date, duplicates: Set<URL>) -> FolderEvaluationContext {
        FolderEvaluationContext(
            now: now,
            calendar: .current,
            contentProvider: { FileContentInspector.extractText(from: $0) },
            duplicateChecker: { duplicates.contains($0.url) })
    }

    private static func previewActionsSummary(
        _ actions: [RuleAction],
        for file: FolderFileSnapshot,
        rootURL: URL,
        captures: [String],
        existingSubfolders: [String]
    ) async -> (description: String, destination: String?, isWarning: Bool) {
        var parts: [String] = []
        var destination: String?
        var currentName = file.fullName
        var isWarning = false

        for action in actions {
            switch action.kind {
            case .autoCategorize(let config):
                if let subpath = SmartCategorizer.resolveSubfolder(for: file, config: config) {
                    parts.append(String(localized: "Categorize → \(subpath)"))
                    destination = "\(subpath)/\(currentName)"
                }
            case .sortIntoSubfolder(let pattern, _):
                let subpath = PatternTokenExpander.expandSubfolder(
                    pattern: pattern, file: file, captures: captures)
                if !subpath.isEmpty {
                    parts.append(String(localized: "Sort → \(subpath)"))
                    destination = "\(subpath)/\(currentName)"
                }
            case .move(let dest, _):
                parts.append(String(localized: "Move → \(dest)"))
                destination = "\(dest)/\(currentName)"
            case .copy(let dest, _):
                parts.append(String(localized: "Copy → \(dest)"))
                destination = "\(dest)/\(currentName)"
            case .rename(let pattern, _):
                let renamed = PatternTokenExpander.expandFileName(
                    pattern: pattern, file: file, captures: captures)
                currentName = renamed
                parts.append(String(localized: "Rename → \(renamed)"))
                destination = destination.map {
                    let parent = ($0 as NSString).deletingLastPathComponent
                    return parent.isEmpty ? renamed : "\(parent)/\(renamed)"
                } ?? renamed
            case .sortWithAI(let config):
                if let suggestion = await FolderAISortService.suggestSubfolder(
                    for: file, existingSubfolders: existingSubfolders, config: config)
                {
                    parts.append(String(localized: "AI Suggests → \(suggestion)"))
                    destination = "\(suggestion)/\(file.fullName)"
                } else {
                    parts.append(String(localized: "AI unavailable"))
                    isWarning = true
                }
            case .deletePermanently:
                parts.append(String(localized: "Delete Permanently"))
                isWarning = true
            default:
                parts.append(action.summaryTitle)
            }
        }
        let text = parts.isEmpty ? String(localized: "No change") : parts.joined(separator: " · ")
        return (text, destination, isWarning)
    }
}
