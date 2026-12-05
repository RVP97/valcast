import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Captures transparent per-window status icons off-main via ScreenCaptureKit when available.
enum MenuBarItemCapturer {
    /// Only captures independent status windows so icons stay transparent without flashing the bar.
    @concurrent
    static func capture(
        items: [MenuBarItem],
        screenBounds: CGRect,
        scale: CGFloat
    ) async -> [MenuBarItem.ID: CGImage] {
        _ = screenBounds
        _ = scale
        let windowItems = items.filter { $0.windowID != nil }
        guard Permissions.hasScreenRecording(), !windowItems.isEmpty else { return [:] }

        guard
            let shareable = try? await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: false)
        else { return [:] }
        let byID = Dictionary(
            shareable.windows.map { ($0.windowID, $0) },
            uniquingKeysWith: { first, _ in first })
        var images: [MenuBarItem.ID: CGImage] = [:]
        for item in windowItems {
            guard let wid = item.windowID, let window = byID[wid] else { continue }
            let config = SCScreenshotConfiguration()
            config.showsCursor = false
            config.ignoreShadows = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            if let output = try? await SCScreenshotManager.captureScreenshot(
                contentFilter: filter, configuration: config),
                let cgImage = output.sdrImage
            {
                images[item.id] = cgImage
            }
        }
        return images
    }
}
