import AppKit
import Foundation
import QuickLookThumbnailing

/// Decoded QuickLook preview or fallback file icon for a staged Notch Drop Tray item.
struct NotchDropThumbnail {
    let image: NSImage
    let isPreview: Bool
}

/// Bounded in-memory QuickLook thumbnail cache for Notch Drop Tray tiles, purged on clear or disable.
@MainActor
enum NotchDropThumbnailCache {
    private final class Entry: NSObject {
        let thumbnail: NotchDropThumbnail
        init(_ thumbnail: NotchDropThumbnail) { self.thumbnail = thumbnail }
    }

    private static let cache: NSCache<NSString, Entry> = {
        let store = NSCache<NSString, Entry>()
        store.countLimit = 48
        store.totalCostLimit = 8 * 1024 * 1024
        return store
    }()

    private static let knownSizes: [Int] = [44, 56]

    static func cached(for url: URL, pixelSize: CGFloat) -> NotchDropThumbnail? {
        cache.object(forKey: key(for: url, pixelSize: Int(pixelSize)))?.thumbnail
    }

    static func load(for url: URL, pixelSize: CGFloat) async -> NotchDropThumbnail? {
        let sizeKey = Int(pixelSize)
        let cacheKey = key(for: url, pixelSize: sizeKey)
        if let existing = cache.object(forKey: cacheKey) {
            return existing.thumbnail
        }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: pixelSize, height: pixelSize),
            scale: 2,
            representationTypes: .all)
        let rendered = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        guard !Task.isCancelled else { return nil }

        let result: NotchDropThumbnail
        let cost: Int
        if let rendered {
            let cgImage = rendered.cgImage
            let image = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height))
            result = NotchDropThumbnail(image: image, isPreview: rendered.type == .thumbnail)
            cost = max(1, cgImage.bytesPerRow * cgImage.height)
        } else {
            result = NotchDropThumbnail(
                image: NSWorkspace.shared.icon(forFile: url.path),
                isPreview: false)
            cost = sizeKey * sizeKey * 4
        }
        cache.setObject(Entry(result), forKey: cacheKey, cost: cost)
        return result
    }

    static func remove(url: URL) {
        for size in knownSizes {
            cache.removeObject(forKey: key(for: url, pixelSize: size))
        }
    }

    static func purge() {
        cache.removeAllObjects()
    }

    private static func key(for url: URL, pixelSize: Int) -> NSString {
        "\(url.standardizedFileURL.path)#\(pixelSize)" as NSString
    }
}

/// Minimal self-contained drop tray; replaced when ShelfCoordinator is wired into NotchCoordinator.
@MainActor
@Observable
final class NotchDropTrayStore: NotchDropTarget {
    private(set) var items: [NotchDropItem] = []
    @ObservationIgnored var onAcceptURLs: (([URL]) -> Void)?
    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var isLoaded = false

    init(
        fileURL: URL = AppPaths.applicationSupport().appendingPathComponent("notch-drop-tray.json")
    ) {
        self.fileURL = fileURL
    }

    func loadIfNeeded() {
        guard !isLoaded else { return }
        isLoaded = true
        guard let data = try? Data(contentsOf: fileURL),
            let decoded = try? JSONDecoder().decode([NotchDropItem].self, from: data)
        else { return }
        let existing = decoded.filter { FileManager.default.fileExists(atPath: $0.url.path) }
        items = existing
        if existing.count != decoded.count { save() }
    }

    func accept(urls: [URL]) {
        loadIfNeeded()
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
        if !accepted.isEmpty {
            save()
            onAcceptURLs?(accepted)
        }
    }

    func remove(id: UUID) {
        loadIfNeeded()
        let before = items.count
        if let removed = items.first(where: { $0.id == id }) {
            NotchDropThumbnailCache.remove(url: removed.url)
        }
        items.removeAll { $0.id == id }
        if items.count != before { save() }
    }

    func clear() {
        isLoaded = true
        items.removeAll()
        NotchDropThumbnailCache.purge()
        save()
    }

    private func save() {
        if items.isEmpty {
            try? FileManager.default.removeItem(at: fileURL)
            return
        }
        guard let data = try? JSONEncoder().encode(items) else { return }
        try? FileManager.default.createDirectory(
            at: fileURL.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: fileURL, options: .atomic)
    }

    func open(_ item: NotchDropItem) {
        NSWorkspace.shared.open(item.url)
    }

    func revealInFinder(_ item: NotchDropItem) {
        NSWorkspace.shared.activateFileViewerSelecting([item.url])
    }
}
