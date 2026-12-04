import AppKit
import Foundation

struct ShelfOperationProgress: Equatable, Sendable {
    let id: UUID
    let title: String
    var completed: Int
    var total: Int

    var fraction: Double? {
        guard total > 1 else { return nil }
        return min(max(Double(completed) / Double(total), 0), 1)
    }
}

enum ShelfUndoEntry: Sendable {
    case removedItems(shelfID: UUID, items: [ShelfItem])
    case clearedShelf(shelfID: UUID, items: [ShelfItem])
    case closedShelf(ShelfRecord)
}

@MainActor
@Observable
final class ShelfStore {
    private static let maxRecentClosed = 10
    private static let maxRecentFolders = 8
    private static let maxUndoEntries = 20

    private let rootDirectory: URL
    private let snapshotURL: URL
    let stagingDirectory: URL

    private(set) var openShelves: [ShelfRecord] = []
    private(set) var recentClosed: [ShelfRecord] = []
    private(set) var recentFolders: [URL] = []
    private(set) var activeOperations: [UUID: ShelfOperationProgress] = [:]
    private(set) var isLoaded = false

    @ObservationIgnored private var undoStack: [ShelfUndoEntry] = []

    init(rootDirectory: URL = AppPaths.applicationSupport().appending(path: "Shelf", directoryHint: .isDirectory)) {
        self.rootDirectory = rootDirectory
        self.snapshotURL = rootDirectory.appending(path: "shelves.json", directoryHint: .notDirectory)
        self.stagingDirectory = rootDirectory.appending(path: "Staging", directoryHint: .isDirectory)
    }

    var canUndo: Bool { !undoStack.isEmpty }

    func loadIfNeeded() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data = try? Data(contentsOf: snapshotURL),
            let snapshot = try? JSONDecoder().decode(ShelfStoreSnapshot.self, from: data)
        else { return }

        var dirty = false
        let resolvedPinned = snapshot.pinnedShelves.map { shelf -> ShelfRecord in
            let (updated, changed) = resolveBookmarks(in: shelf)
            if changed { dirty = true }
            return updated
        }
        let resolvedRecent = snapshot.recentClosed.map { shelf -> ShelfRecord in
            let (updated, changed) = resolveBookmarks(in: shelf)
            if changed { dirty = true }
            return updated
        }

        openShelves = resolvedPinned
        recentClosed = Array(resolvedRecent.prefix(Self.maxRecentClosed))
        recentFolders = snapshot.recentFolders
            .map { URL(fileURLWithPath: $0, isDirectory: true) }
            .filter { FileManager.default.fileExists(atPath: $0.path) }
            .prefix(Self.maxRecentFolders)
            .map { $0 }

        if dirty { persist() }
        pruneOrphanedStagingFiles()
    }

    /// Drops transient in-memory state while keeping pinned shelves persisted on disk.
    func unload() {
        guard isLoaded else { return }
        persist()
        openShelves.removeAll()
        recentClosed.removeAll()
        recentFolders.removeAll()
        activeOperations.removeAll()
        undoStack.removeAll()
        isLoaded = false
    }

    func shelf(id: UUID) -> ShelfRecord? {
        openShelves.first { $0.id == id }
    }

    @discardableResult
    func createShelf(
        items: [ShelfItem] = [],
        layoutMode: ShelfLayoutMode = .list,
        origin: ShelfPoint? = nil,
        isPinned: Bool = false
    ) -> ShelfRecord {
        loadIfNeeded()
        let shelf = ShelfRecord(
            items: items,
            isPinned: isPinned,
            isExpanded: false,
            layoutMode: layoutMode,
            origin: origin
        )
        openShelves.append(shelf)
        if isPinned { persist() }
        return shelf
    }

    func appendItems(_ items: [ShelfItem], to shelfID: UUID) {
        guard !items.isEmpty, let index = openShelves.firstIndex(where: { $0.id == shelfID }) else { return }
        var shelf = openShelves[index]
        let existingPaths = Set(shelf.items.compactMap { $0.isFileBacked ? $0.url?.standardizedFileURL.path : nil })
        let additions = items.filter { item in
            guard item.isFileBacked, let path = item.url?.standardizedFileURL.path else { return true }
            return !existingPaths.contains(path)
        }
        guard !additions.isEmpty else { return }
        shelf.items.append(contentsOf: additions)
        shelf.updatedAt = Date()
        openShelves[index] = shelf
        if shelf.isPinned { persist() }
    }

    func removeItems(ids: Set<UUID>, from shelfID: UUID, recordUndo: Bool = true) {
        guard !ids.isEmpty, let index = openShelves.firstIndex(where: { $0.id == shelfID }) else { return }
        var shelf = openShelves[index]
        let removed = shelf.items.filter { ids.contains($0.id) }
        guard !removed.isEmpty else { return }
        shelf.items.removeAll { ids.contains($0.id) }
        shelf.updatedAt = Date()
        openShelves[index] = shelf
        if recordUndo {
            pushUndo(.removedItems(shelfID: shelfID, items: removed))
        } else {
            cleanupManagedFiles(for: removed)
        }
        if shelf.isPinned { persist() }
    }

    func clearShelf(id: UUID) {
        guard let index = openShelves.firstIndex(where: { $0.id == id }) else { return }
        var shelf = openShelves[index]
        guard !shelf.items.isEmpty else { return }
        let removed = shelf.items
        shelf.items.removeAll()
        shelf.updatedAt = Date()
        openShelves[index] = shelf
        pushUndo(.clearedShelf(shelfID: id, items: removed))
        if shelf.isPinned { persist() }
    }

    func markItemsDraggedOut(ids: Set<UUID>, in shelfID: UUID) {
        guard let index = openShelves.firstIndex(where: { $0.id == shelfID }) else { return }
        var shelf = openShelves[index]
        var changed = false
        for itemIndex in shelf.items.indices where ids.contains(shelf.items[itemIndex].id) {
            if !shelf.items[itemIndex].wasDraggedOut {
                shelf.items[itemIndex].wasDraggedOut = true
                changed = true
            }
        }
        guard changed else { return }
        shelf.updatedAt = Date()
        openShelves[index] = shelf
        if shelf.isPinned { persist() }
    }

    func updateShelf(id: UUID, _ mutate: (inout ShelfRecord) -> Void) {
        guard let index = openShelves.firstIndex(where: { $0.id == id }) else { return }
        var shelf = openShelves[index]
        let wasPinned = shelf.isPinned
        mutate(&shelf)
        shelf.updatedAt = Date()
        openShelves[index] = shelf
        if wasPinned || shelf.isPinned { persist() }
    }

    func replaceItem(_ item: ShelfItem, in shelfID: UUID) {
        updateShelf(id: shelfID) { shelf in
            guard let itemIndex = shelf.items.firstIndex(where: { $0.id == item.id }) else { return }
            shelf.items[itemIndex] = item
        }
    }

    @discardableResult
    func closeShelf(id: UUID, rememberInRecent: Bool = true) -> ShelfRecord? {
        guard let index = openShelves.firstIndex(where: { $0.id == id }) else { return nil }
        let removed = openShelves.remove(at: index)
        activeOperations.removeValue(forKey: id)
        if rememberInRecent, !removed.isEmpty {
            recentClosed.removeAll { $0.id == removed.id }
            recentClosed.insert(removed, at: 0)
            if recentClosed.count > Self.maxRecentClosed {
                let evicted = Array(recentClosed.dropFirst(Self.maxRecentClosed))
                recentClosed = Array(recentClosed.prefix(Self.maxRecentClosed))
                for shelf in evicted { cleanupManagedFiles(for: shelf.items) }
            }
            pushUndo(.closedShelf(removed))
        } else {
            cleanupManagedFiles(for: removed.items)
        }
        persist()
        return removed
    }

    @discardableResult
    func reopenRecentShelf(id: UUID) -> ShelfRecord? {
        guard let index = recentClosed.firstIndex(where: { $0.id == id }) else { return nil }
        let shelf = recentClosed.remove(at: index)
        let (resolved, _) = resolveBookmarks(in: shelf)
        openShelves.append(resolved)
        persist()
        return resolved
    }

    func removeRecentClosed(id: UUID) {
        guard let index = recentClosed.firstIndex(where: { $0.id == id }) else { return }
        let removed = recentClosed.remove(at: index)
        cleanupManagedFiles(for: removed.items)
        persist()
    }

    func recordRecentFolder(_ folder: URL) {
        let standardized = folder.standardizedFileURL
        recentFolders.removeAll { $0.standardizedFileURL.path == standardized.path }
        recentFolders.insert(standardized, at: 0)
        if recentFolders.count > Self.maxRecentFolders {
            recentFolders = Array(recentFolders.prefix(Self.maxRecentFolders))
        }
        persist()
    }

    func setOperation(_ progress: ShelfOperationProgress?, for shelfID: UUID) {
        if let progress {
            activeOperations[shelfID] = progress
        } else {
            activeOperations.removeValue(forKey: shelfID)
        }
    }

    @discardableResult
    func popUndo() -> ShelfUndoEntry? {
        guard let entry = undoStack.popLast() else { return nil }
        switch entry {
        case .removedItems(let shelfID, let items), .clearedShelf(let shelfID, let items):
            appendItems(items, to: shelfID)
        case .closedShelf(let shelf):
            recentClosed.removeAll { $0.id == shelf.id }
            if !openShelves.contains(where: { $0.id == shelf.id }) {
                openShelves.append(shelf)
            }
            persist()
        }
        return entry
    }

    func ensureStagingDirectory() throws -> URL {
        try FileManager.default.createDirectory(at: stagingDirectory, withIntermediateDirectories: true)
        return stagingDirectory
    }

    func persist() {
        guard isLoaded else { return }
        let pinned = openShelves.filter(\.isPinned)
        let snapshot = ShelfStoreSnapshot(
            pinnedShelves: pinned,
            recentClosed: recentClosed,
            recentFolders: recentFolders.map(\.path)
        )
        do {
            try FileManager.default.createDirectory(at: rootDirectory, withIntermediateDirectories: true)
            let data = try JSONEncoder().encode(snapshot)
            try data.write(to: snapshotURL, options: .atomic)
        } catch {
            return
        }
    }

    private func pushUndo(_ entry: ShelfUndoEntry) {
        undoStack.append(entry)
        if undoStack.count > Self.maxUndoEntries {
            let evicted = undoStack.removeFirst()
            switch evicted {
            case .removedItems(_, let items), .clearedShelf(_, let items):
                cleanupManagedFiles(for: items)
            case .closedShelf(let shelf):
                if !recentClosed.contains(where: { $0.id == shelf.id }) {
                    cleanupManagedFiles(for: shelf.items)
                }
            }
        }
    }

    private func referencedStagingPaths() -> Set<String> {
        var paths = Set<String>()
        for shelf in openShelves + recentClosed {
            for item in shelf.items where item.isManagedFile {
                if let path = item.url?.standardizedFileURL.path { paths.insert(path) }
            }
        }
        for entry in undoStack {
            let items: [ShelfItem]
            switch entry {
            case .removedItems(_, let removed), .clearedShelf(_, let removed): items = removed
            case .closedShelf(let shelf): items = shelf.items
            }
            for item in items where item.isManagedFile {
                if let path = item.url?.standardizedFileURL.path { paths.insert(path) }
            }
        }
        return paths
    }

    private func cleanupManagedFiles(for items: [ShelfItem]) {
        let kept = referencedStagingPaths()
        let stagingPrefix = stagingDirectory.standardizedFileURL.path + "/"
        for item in items where item.isManagedFile {
            guard let url = item.url?.standardizedFileURL else { continue }
            guard url.path.hasPrefix(stagingPrefix), !kept.contains(url.path) else { continue }
            try? FileManager.default.removeItem(at: url)
        }
    }

    private func pruneOrphanedStagingFiles() {
        guard let contents = try? FileManager.default.contentsOfDirectory(
            at: stagingDirectory, includingPropertiesForKeys: nil
        ) else { return }
        let kept = referencedStagingPaths()
        for url in contents {
            if !kept.contains(url.standardizedFileURL.path) {
                try? FileManager.default.removeItem(at: url)
            }
        }
    }

    private func resolveBookmarks(in shelf: ShelfRecord) -> (ShelfRecord, Bool) {
        var updated = shelf
        var changed = false
        var resolvedItems: [ShelfItem] = []
        for var item in shelf.items {
            if let bookmark = item.bookmarkData {
                var isStale = false
                if let resolved = try? URL(
                    resolvingBookmarkData: bookmark, options: [.withoutUI],
                    relativeTo: nil, bookmarkDataIsStale: &isStale
                ) {
                    if resolved.path != item.url?.path {
                        item.url = resolved
                        item.title = resolved.lastPathComponent
                        changed = true
                    }
                    if isStale, let refreshed = try? resolved.bookmarkData(
                        options: [], includingResourceValuesForKeys: nil, relativeTo: nil
                    ) {
                        item.bookmarkData = refreshed
                        changed = true
                    }
                }
            }
            if item.isFileBacked, let path = item.url?.path,
                !FileManager.default.fileExists(atPath: path)
            {
                changed = true
                continue
            }
            resolvedItems.append(item)
        }
        updated.items = resolvedItems
        return (updated, changed)
    }
}
