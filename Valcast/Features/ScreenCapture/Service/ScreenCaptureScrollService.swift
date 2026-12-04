import CoreGraphics
import Foundation

/// Captures frames while the user scrolls (or auto-scrolls) a region and stitches them vertically.
@MainActor
@Observable
final class ScreenCaptureScrollSession {
    private static let maxHeightPixels = 16_000
    private static let pollInterval: Duration = .milliseconds(260)

    let region: CGRect
    private(set) var stitchedWidth = 0
    private(set) var stitchedHeight = 0
    private(set) var frameCount = 0
    var autoScroll = false

    @ObservationIgnored private var strips: [CGImage] = []
    @ObservationIgnored private var lastLuma: [UInt8] = []
    @ObservationIgnored private var lastWidth = 0
    @ObservationIgnored private var lastHeight = 0
    @ObservationIgnored private var pollTask: Task<Void, Never>?

    init(region: CGRect) {
        self.region = region
    }

    func start() {
        pollTask?.cancel()
        pollTask = Task { [weak self] in
            await self?.captureLoop()
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
    }

    func buildStitchedImage() -> CGImage? {
        guard let first = strips.first else { return nil }
        let width = first.width
        let totalHeight = strips.reduce(0) { $0 + $1.height }
        guard width > 0, totalHeight > 0 else { return nil }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: width, height: totalHeight, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        // Core Graphics draws from bottom-left, so the first strip lands at the top.
        var cursorTop = totalHeight
        for strip in strips {
            cursorTop -= strip.height
            ctx.draw(strip, in: CGRect(x: 0, y: cursorTop, width: width, height: strip.height))
        }
        return ctx.makeImage()
    }

    private func captureLoop() async {
        while !Task.isCancelled, stitchedHeight < Self.maxHeightPixels {
            if let image = try? await ScreenCaptureRunner.capture(.region(region)) {
                ingest(image)
            }
            if autoScroll {
                postScrollTick(at: CGPoint(x: region.midX, y: region.midY))
            }
            try? await Task.sleep(for: Self.pollInterval)
        }
    }

    private func ingest(_ image: CGImage) {
        guard let luma = Self.grayscaleLuma(of: image) else { return }
        if strips.isEmpty {
            strips.append(image)
            lastLuma = luma
            lastWidth = image.width
            lastHeight = image.height
            stitchedWidth = image.width
            stitchedHeight = image.height
            frameCount = 1
            return
        }
        guard image.width == lastWidth, image.height == lastHeight else { return }
        guard let shift = ScreenCaptureStitcher.matchVerticalShift(
            previous: lastLuma, current: luma, width: lastWidth, height: lastHeight),
            shift > 0, shift < image.height
        else { return }

        let cropRect = CGRect(x: 0, y: image.height - shift, width: image.width, height: shift)
        guard let newStrip = image.cropping(to: cropRect) else { return }
        strips.append(newStrip)
        lastLuma = luma
        stitchedHeight += shift
        frameCount += 1
    }

    private func postScrollTick(at point: CGPoint) {
        if let move = CGEvent(
            mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
        {
            move.post(tap: .cghidEventTap)
        }
        if let scroll = CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -120, wheel2: 0, wheel3: 0)
        {
            scroll.post(tap: .cghidEventTap)
        }
    }

    private static func grayscaleLuma(of image: CGImage) -> [UInt8]? {
        let width = image.width
        let height = image.height
        guard width > 0, height > 0 else { return nil }
        var bytes = [UInt8](repeating: 0, count: width * height)
        let gray = CGColorSpaceCreateDeviceGray()
        guard let ctx = CGContext(
            data: &bytes, width: width, height: height, bitsPerComponent: 8, bytesPerRow: width,
            space: gray, bitmapInfo: CGImageAlphaInfo.none.rawValue)
        else { return nil }
        ctx.draw(image, in: CGRect(x: 0, y: 0, width: width, height: height))
        return bytes
    }
}
