import Foundation

/// One directory inside a watched folder, represented purely for bottom-up empty pruning.
struct FolderNode: Equatable, Sendable {
    var url: URL
    var relativePath: String
    var name: String
    var depth: Int
    var isPackage: Bool
    /// Direct child file names (non-directories, plus packages).
    var directFiles: [String]
    /// Relative paths of direct non-package subdirectories.
    var directSubfolderPaths: [String]
    /// True when the directory could not be listed and must never be treated as empty.
    var isUnreadable: Bool = false
}

struct VerifiedDuplicateBatch: Codable, Equatable, Sendable {
    var keeperPath: String
    var expectedHash: String
    var duplicatePaths: [String]
}

struct EmptyFolderPrunePlan: Equatable, Sendable {
    /// Ordered deepest-first so deleting in sequence always leaves parent directories empty.
    var foldersToRemove: [FolderNode]
    /// `.DS_Store` files inside pruned folders that should be cleared first.
    var dsStoreFilesToRemove: [URL]
}

struct DedupeCandidate: Equatable, Sendable {
    var url: URL
    var fullName: String
    var sizeBytes: Int64
    var dateAdded: Date
    var dateCreated: Date
    var dateModified: Date
}

struct DedupeGroup: Identifiable, Equatable, Sendable {
    var id: String { hash }
    var hash: String
    var sizeBytes: Int64
    var keeper: DedupeCandidate
    var duplicates: [DedupeCandidate]

    var reclaimableBytes: Int64 {
        Int64(duplicates.count) * sizeBytes
    }
}

struct TrashItem: Equatable, Sendable {
    var url: URL
    var name: String
    var sizeBytes: Int64
    var dateTrashed: Date
}

struct TrashCleanupPlan: Equatable, Sendable {
    var itemsToDelete: [TrashItem]
    var bytesToReclaim: Int64
}

/// Pure planners for bottom-up empty folder pruning, deduplication, hygiene, and Trash cleanup.
enum FolderHygienePlanner {
    /// Walks bottom-up, treating `.DS_Store`-only folders as empty, pruning nested & emptied roots.
    static func planEmptyFolderPrune(
        nodes: [FolderNode],
        keepFolderNames: [String],
        treatDSStoreAsEmpty: Bool = true
    ) -> EmptyFolderPrunePlan {
        let protected = Set(
            keepFolderNames
                .map { $0.trimmingCharacters(in: .whitespacesAndNewlines).lowercased() }
                .filter { !$0.isEmpty })

        // Deepest folders first so newly emptied parents are discovered in the same pass.
        let ordered = nodes.sorted { lhs, rhs in
            if lhs.depth != rhs.depth { return lhs.depth > rhs.depth }
            return lhs.relativePath > rhs.relativePath
        }

        var removedPaths = Set<String>()
        var foldersToRemove: [FolderNode] = []
        var dsStoreFiles: [URL] = []

        for node in ordered {
            guard !node.isPackage, !node.isUnreadable else { continue }
            guard !protected.contains(node.name.lowercased()) else { continue }

            let realFiles = node.directFiles.filter { fileName in
                !(treatDSStoreAsEmpty && fileName == ".DS_Store")
            }
            guard realFiles.isEmpty else { continue }

            let hasSurvivingSubfolder = node.directSubfolderPaths.contains { !removedPaths.contains($0) }
            guard !hasSurvivingSubfolder else { continue }

            if treatDSStoreAsEmpty && node.directFiles.contains(".DS_Store") {
                dsStoreFiles.append(node.url.appending(path: ".DS_Store"))
            }
            removedPaths.insert(node.relativePath)
            foldersToRemove.append(node)
        }

        return EmptyFolderPrunePlan(
            foldersToRemove: foldersToRemove, dsStoreFilesToRemove: dsStoreFiles)
    }

    /// Buckets by byte size first so unique-size files are never hashed, then groups by hash.
    static func planDeduplication(
        candidates: [DedupeCandidate],
        strategy: DedupeKeepStrategy,
        ignoreEmptyFiles: Bool = true,
        hashProvider: (URL) -> String?
    ) -> [DedupeGroup] {
        var sizeBuckets: [Int64: [DedupeCandidate]] = [:]
        for candidate in candidates {
            if ignoreEmptyFiles, candidate.sizeBytes <= 0 { continue }
            sizeBuckets[candidate.sizeBytes, default: []].append(candidate)
        }

        var groups: [DedupeGroup] = []
        for (size, bucket) in sizeBuckets where bucket.count > 1 {
            var hashBuckets: [String: [DedupeCandidate]] = [:]
            for candidate in bucket {
                guard let hash = hashProvider(candidate.url), !hash.isEmpty else { continue }
                hashBuckets[hash, default: []].append(candidate)
            }
            for (hash, matches) in hashBuckets where matches.count > 1 {
                let sorted = sortForKeeping(matches, strategy: strategy)
                guard let keeper = sorted.first else { continue }
                let duplicates = Array(sorted.dropFirst())
                groups.append(
                    DedupeGroup(
                        hash: hash, sizeBytes: size, keeper: keeper, duplicates: duplicates))
            }
        }

        return groups.sorted { lhs, rhs in
            if lhs.reclaimableBytes != rhs.reclaimableBytes {
                return lhs.reclaimableBytes > rhs.reclaimableBytes
            }
            return lhs.keeper.fullName.localizedStandardCompare(rhs.keeper.fullName) == .orderedAscending
        }
    }

    static func sortForKeeping(
        _ candidates: [DedupeCandidate], strategy: DedupeKeepStrategy
    ) -> [DedupeCandidate] {
        candidates.sorted { lhs, rhs in
            switch strategy {
            case .oldestThenShortestName:
                let lhsCopy = looksLikeDuplicateCopyName(lhs.fullName)
                let rhsCopy = looksLikeDuplicateCopyName(rhs.fullName)
                if lhsCopy != rhsCopy { return !lhsCopy }
                let lhsDate = min(lhs.dateAdded, lhs.dateCreated)
                let rhsDate = min(rhs.dateAdded, rhs.dateCreated)
                if lhsDate != rhsDate { return lhsDate < rhsDate }
                if lhs.fullName.count != rhs.fullName.count {
                    return lhs.fullName.count < rhs.fullName.count
                }
                return lhs.fullName.localizedStandardCompare(rhs.fullName) == .orderedAscending

            case .newest:
                if lhs.dateModified != rhs.dateModified { return lhs.dateModified > rhs.dateModified }
                let lhsCopy = looksLikeDuplicateCopyName(lhs.fullName)
                let rhsCopy = looksLikeDuplicateCopyName(rhs.fullName)
                if lhsCopy != rhsCopy { return !lhsCopy }
                return lhs.fullName.count < rhs.fullName.count

            case .shortestName:
                if lhs.fullName.count != rhs.fullName.count {
                    return lhs.fullName.count < rhs.fullName.count
                }
                let lhsCopy = looksLikeDuplicateCopyName(lhs.fullName)
                let rhsCopy = looksLikeDuplicateCopyName(rhs.fullName)
                if lhsCopy != rhsCopy { return !lhsCopy }
                return min(lhs.dateAdded, lhs.dateCreated) < min(rhs.dateAdded, rhs.dateCreated)
            }
        }
    }

    /// Detects browser/Finder copy suffixes like `Invoice (1).pdf`, `Report copy.pdf`, `Doc copy 2.txt`.
    static func looksLikeDuplicateCopyName(_ fullName: String) -> Bool {
        let stem = (fullName as NSString).deletingPathExtension
        let patterns = [
            #" \(\d+\)$"#,
            #"-\d+$"#,
            #" copy( \d+)?$"#,
            #" copia( \d+)?$"#
        ]
        for pattern in patterns
        where stem.range(of: pattern, options: [.regularExpression, .caseInsensitive]) != nil {
            return true
        }
        return false
    }

    /// Selects installers eligible for trashing under `FolderHygieneConfig`.
    static func installersToTrash(
        files: [FolderFileSnapshot],
        config: FolderHygieneConfig,
        now: Date,
        calendar: Calendar = .current
    ) -> [FolderFileSnapshot] {
        guard config.trashInstallers else { return [] }
        let extensions = Set(
            config.installerExtensions.map {
                $0.lowercased().trimmingCharacters(in: CharacterSet(charactersIn: "."))
            })
        guard !extensions.isEmpty else { return [] }

        let threshold: Date? = config.installerDelayDays > 0
            ? calendar.date(byAdding: .day, value: -config.installerDelayDays, to: now)
            : nil

        return files.filter { file in
            guard !file.isDirectory || file.isPackage else { return false }
            guard extensions.contains(file.fileExtension.lowercased()) else { return false }
            if let threshold { return file.dateAdded <= threshold }
            return true
        }
    }

    /// Selects stale partial download files older than `partialDownloadMaxAgeHours`.
    static func stalePartialDownloads(
        files: [FolderFileSnapshot],
        config: FolderHygieneConfig,
        now: Date
    ) -> [FolderFileSnapshot] {
        guard config.purgePartialDownloads else { return [] }
        let maxAge = TimeInterval(max(1, config.partialDownloadMaxAgeHours)) * 3_600
        return files.filter { file in
            guard DownloadStabilityPolicy.isPartialDownload(fullName: file.fullName) else {
                return false
            }
            return now.timeIntervalSince(file.dateModified) >= maxAge
        }
    }

    /// Pure planner for Hazel-style Trash retention (age threshold + max size cap, oldest first).
    static func planTrashCleanup(
        items: [TrashItem],
        config: TrashManagementConfig,
        now: Date,
        calendar: Calendar = .current,
        protectedPaths: Set<String> = [],
        minGracePeriod: TimeInterval = 600
    ) -> TrashCleanupPlan {
        guard config.isEnabled else {
            return TrashCleanupPlan(itemsToDelete: [], bytesToReclaim: 0)
        }

        let eligible = items.filter { item in
            guard !protectedPaths.contains(item.url.standardizedFileURL.path) else { return false }
            return now.timeIntervalSince(item.dateTrashed) >= minGracePeriod
        }

        var selectedIDs = Set<URL>()
        var toDelete: [TrashItem] = []

        if let days = config.deleteOlderThanDays, days > 0,
            let cutoff = calendar.date(byAdding: .day, value: -days, to: now)
        {
            for item in eligible where item.dateTrashed <= cutoff {
                selectedIDs.insert(item.url)
                toDelete.append(item)
            }
        }

        if let maxGB = config.maxSizeGB, maxGB > 0 {
            let capBytes = Int64(maxGB * 1_073_741_824)
            let remaining = eligible
                .filter { !selectedIDs.contains($0.url) }
                .sorted { $0.dateTrashed < $1.dateTrashed }
            var totalBytes = remaining.reduce(Int64(0)) { $0 + max(0, $1.sizeBytes) }
            for item in remaining where totalBytes > capBytes {
                selectedIDs.insert(item.url)
                toDelete.append(item)
                totalBytes -= max(0, item.sizeBytes)
            }
        }

        let bytes = toDelete.reduce(Int64(0)) { $0 + max(0, $1.sizeBytes) }
        return TrashCleanupPlan(itemsToDelete: toDelete, bytesToReclaim: bytes)
    }
}
