import AppKit
import QuickLookThumbnailing

/// Bounded thumbnail store for shelf previews, purged on close or disable.
@MainActor
enum ShelfThumbnailCache {
    private static let cache = ThumbnailCache(
        rowBytes: 4 * 1024 * 1024,
        previewBytes: 6 * 1024 * 1024
    )

    /// Paths whose best representation was the file's icon, so a view never frames one as a page.
    private(set) static var iconPaths: Set<String> = []

    static func cached(_ url: URL, maxPixel: CGFloat) -> NSImage? {
        cache.cached(url, maxPixel: maxPixel)
    }

    static func isIcon(_ url: URL) -> Bool {
        iconPaths.contains(url.path)
    }

    static func purgePreviews() {
        cache.purgePreviews()
        iconPaths.removeAll()
    }

    static func loadAsync(_ url: URL, maxPixel: CGFloat) async -> NSImage? {
        if let cached = cache.cached(url, maxPixel: maxPixel) { return cached }
        guard FileManager.default.fileExists(atPath: url.path) else { return nil }
        let request = QLThumbnailGenerator.Request(
            fileAt: url,
            size: CGSize(width: maxPixel, height: maxPixel),
            scale: 2,
            representationTypes: .all
        )
        let rendered = try? await QLThumbnailGenerator.shared.generateBestRepresentation(for: request)
        guard !Task.isCancelled else { return nil }
        if rendered?.type == .icon {
            iconPaths.insert(url.path)
        } else {
            iconPaths.remove(url.path)
        }
        if let cgImage = rendered?.cgImage {
            let image = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
            cache.store(
                image, for: url, maxPixel: maxPixel, cost: cgImage.bytesPerRow * cgImage.height)
            return image
        }
        iconPaths.insert(url.path)
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
