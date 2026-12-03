import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Captures menu bar item snapshots off-main via ScreenCaptureKit for the floating Menu Bar Panel.
enum MenuBarItemCapturer {
    /// Captures all visible target items in one ScreenCaptureKit call and crops each item's slot.
    @concurrent
    static func capture(
        items: [MenuBarItem],
        screenBounds: CGRect,
        scale: CGFloat
    ) async -> [MenuBarItem.ID: CGImage] {
        guard Permissions.hasScreenRecording(), !items.isEmpty else { return [:] }

        let visibleItems = items.filter {
            !$0.isOffScreen && $0.frame.width >= 4 && $0.frame.height >= 4
                && screenBounds.intersects($0.frame)
        }
        var images: [MenuBarItem.ID: CGImage] = [:]

        if !visibleItems.isEmpty {
            let union = visibleItems.reduce(CGRect.null) { $0.union($1.frame) }
                .intersection(screenBounds)
            if !union.isNull, union.width >= 4, union.height >= 4 {
                let config = SCScreenshotConfiguration()
                config.showsCursor = false
                if let output = try? await SCScreenshotManager.captureScreenshot(
                    rect: union, configuration: config),
                    let strip = output.sdrImage
                {
                    let scaleX = CGFloat(strip.width) / union.width
                    let scaleY = CGFloat(strip.height) / union.height
                    for item in visibleItems {
                        let localRect = CGRect(
                            x: ((item.frame.minX - union.minX) * scaleX).rounded(.down),
                            y: ((item.frame.minY - union.minY) * scaleY).rounded(.down),
                            width: (item.frame.width * scaleX).rounded(.up),
                            height: (item.frame.height * scaleY).rounded(.up))
                            .intersection(CGRect(x: 0, y: 0, width: strip.width, height: strip.height))
                        if !localRect.isNull, localRect.width >= 2, localRect.height >= 2,
                            let cropped = strip.cropping(to: localRect)
                        {
                            images[item.id] = cropped
                        }
                    }
                }
            }
        }

        // Fall back to per-window ScreenCaptureKit capture for items with independent status windows.
        let missingWithWindowIDs = items.filter { images[$0.id] == nil && $0.windowID != nil }
        guard !missingWithWindowIDs.isEmpty else { return images }
        guard
            let shareable = try? await SCShareableContent.excludingDesktopWindows(
                false, onScreenWindowsOnly: false)
        else { return images }
        let byID = Dictionary(
            shareable.windows.map { ($0.windowID, $0) },
            uniquingKeysWith: { first, _ in first })
        for item in missingWithWindowIDs {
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
        _ = scale
        return images
    }
}
