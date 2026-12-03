import AppKit
import QuickLookThumbnailing

/// Bounded thumbnail store for shelf previews, purged on close or disable.
@MainActor
enum ShelfThumbnailCache {
    private static let cache = ThumbnailCache(
        rowBytes: 4 * 1024 * 1024,
        previewBytes: 6 * 1024 * 1024
    )

    static func cached(_ url: URL, maxPixel: CGFloat) -> NSImage? {
        cache.cached(url, maxPixel: maxPixel)
    }

    static func purgePreviews() {
        cache.purgePreviews()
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
        if let cgImage = rendered?.cgImage {
            let image = NSImage(
                cgImage: cgImage,
                size: NSSize(width: cgImage.width, height: cgImage.height)
            )
            cache.store(
                image, for: url, maxPixel: maxPixel, cost: cgImage.bytesPerRow * cgImage.height)
            return image
        }
        return NSWorkspace.shared.icon(forFile: url.path)
    }
}
