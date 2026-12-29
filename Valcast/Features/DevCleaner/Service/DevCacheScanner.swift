import Foundation

struct DevCacheCleanResult: Equatable, Sendable {
    let movedCount: Int
    let failedCount: Int

    var isFullSuccess: Bool { movedCount > 0 && failedCount == 0 }
    var isPartialSuccess: Bool { movedCount > 0 && failedCount > 0 }
}

enum DevCacheScanner {
    @concurrent
    static func scan(homeDirectory: URL = FileManager.default.homeDirectoryForCurrentUser) async
        -> [DevCacheEntry]
    {
        var results: [DevCacheEntry] = []
        let fm = FileManager.default
        for target in DevCacheCatalog.targets() {
            if Task.isCancelled { return [] }
            let url = target.url(homeDirectory: homeDirectory)
            guard !isSymlink(url) else { continue }
            var isDir: ObjCBool = false
            guard fm.fileExists(atPath: url.path, isDirectory: &isDir), isDir.boolValue else {
                continue
            }
            let bytes = directorySize(at: url, fm: fm)
            guard bytes > 0 else { continue }
            results.append(DevCacheEntry(target: target, path: url.path, sizeBytes: bytes))
        }
        return results.sorted { $0.sizeBytes > $1.sizeBytes }
    }

    /// Moves a cache folder's children to Trash so Finder can put them back; skips symlinked roots.
    @concurrent
    static func moveToTrash(path: String) async -> DevCacheCleanResult {
        let url = URL(fileURLWithPath: path)
        let fm = FileManager.default
        guard !isSymlink(url), fm.fileExists(atPath: path),
            let children = try? fm.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil, options: [])
        else { return DevCacheCleanResult(movedCount: 0, failedCount: 1) }
        var moved = 0
        var failed = 0
        for child in children {
            if (try? fm.trashItem(at: child, resultingItemURL: nil)) != nil {
                moved += 1
            } else {
                failed += 1
            }
        }
        return DevCacheCleanResult(movedCount: moved, failedCount: failed)
    }

    nonisolated private static func isSymlink(_ url: URL) -> Bool {
        (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) == true
    }

    nonisolated private static func directorySize(at url: URL, fm: FileManager) -> UInt64 {
        let keys: [URLResourceKey] = [.isRegularFileKey, .totalFileAllocatedSizeKey, .fileAllocatedSizeKey]
        // Include package descendants so `.app` and `.xctest` bundles in DerivedData are counted.
        guard let enumerator = fm.enumerator(
            at: url, includingPropertiesForKeys: keys, options: [])
        else { return 0 }
        var total: UInt64 = 0
        for case let fileURL as URL in enumerator {
            if Task.isCancelled { return total }
            guard let values = try? fileURL.resourceValues(forKeys: Set(keys)),
                values.isRegularFile == true
            else { continue }
            let size = values.totalFileAllocatedSize ?? values.fileAllocatedSize ?? 0
            if size > 0 { total &+= UInt64(size) }
        }
        return total
    }
}
