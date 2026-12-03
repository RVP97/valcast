import CoreGraphics
import Foundation
import ScreenCaptureKit

/// Small live pictures of other apps' windows, captured off-main through ScreenCaptureKit.
enum WindowThumbnailCapture {
    struct Request: Sendable {
        let handle: Int
        let windowID: CGWindowID
    }

    struct Thumbnail: Sendable {
        let handle: Int
        let windowID: CGWindowID
        let image: CGImage
    }

    /// One at a time, in the order asked: `SCWindow` isn't `Sendable`, so captures stay here.
    @concurrent
    static func capture(
        _ requests: [Request], fittingPixels box: CGSize,
        into continuation: AsyncStream<Thumbnail>.Continuation
    ) async {
        defer { continuation.finish() }
        guard !requests.isEmpty,
            let content = try? await SCShareableContent.excludingDesktopWindows(
                true, onScreenWindowsOnly: false)
        else { return }
        let windows = Dictionary(
            content.windows.map { ($0.windowID, $0) }, uniquingKeysWith: { first, _ in first })
        for request in requests {
            guard !Task.isCancelled else { return }
            guard let window = windows[request.windowID] else { continue }
            let size = WindowSwitchGrid.aspectFit(window.frame.size, in: box)
            guard size.width >= 1, size.height >= 1 else { continue }
            let configuration = SCScreenshotConfiguration()
            configuration.width = Int(size.width)
            configuration.height = Int(size.height)
            configuration.showsCursor = false
            configuration.ignoreShadows = true
            let filter = SCContentFilter(desktopIndependentWindow: window)
            guard
                let output = try? await SCScreenshotManager.captureScreenshot(
                    contentFilter: filter, configuration: configuration),
                let image = output.sdrImage
            else { continue }
            continuation.yield(
                Thumbnail(handle: request.handle, windowID: request.windowID, image: image))
        }
    }
}
