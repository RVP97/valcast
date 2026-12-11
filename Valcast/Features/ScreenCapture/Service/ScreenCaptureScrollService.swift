import AppKit
import CoreGraphics
import Foundation

/// Captures frames while the user scrolls (or auto-scrolls) a region and stitches them vertically.
@MainActor
@Observable
final class ScreenCaptureScrollSession {
    private static let maxHeightPixels = 16_000
    private static let pollInterval: Duration = .milliseconds(260)
    private static let autoScrollPoints: Int32 = 120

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
    @ObservationIgnored private var scrollMonitor: Any?
    @ObservationIgnored private var pendingScrollPoints: Double = 0
    @ObservationIgnored private var scrollHintIsReliable = true

    init(region: CGRect) {
        self.region = region
    }

    func start() {
        pollTask?.cancel()
        startScrollMonitor()
        pollTask = Task { [weak self] in
            await self?.captureLoop()
        }
    }

    func stop() {
        pollTask?.cancel()
        pollTask = nil
        if let scrollMonitor {
            NSEvent.removeMonitor(scrollMonitor)
            self.scrollMonitor = nil
        }
    }

    func buildStitchedImage() -> CGImage? {
        guard let first = strips.first else { return nil }
        let width = first.width
        let totalHeight = strips.reduce(0) { $0 + $1.height }
        guard width > 0, totalHeight > 0 else { return nil }
        let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()
        guard let ctx = CGContext(
            data: nil, width: width, height: totalHeight, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue)
        else { return nil }
        ctx.setBlendMode(.copy)
        ctx.interpolationQuality = .none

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
            if let image = try? await ScreenCaptureRunner.capture(.region(region), hideOwnWindows: true),
                !Task.isCancelled
            {
                let frame = await Self.analyze(
                    image, previousLuma: lastLuma, previousWidth: lastWidth, previousHeight: lastHeight,
                    expectedShift: expectedShift(pixelsPerPoint: Double(image.width) / region.width))
                if !Task.isCancelled { ingest(image, frame: frame) }
            }
            if autoScroll, !Task.isCancelled {
                postScrollTick(at: CGPoint(x: region.midX, y: region.midY))
                pendingScrollPoints += Double(Self.autoScrollPoints)
            }
            try? await Task.sleep(for: Self.pollInterval)
        }
    }

    private struct Frame: Sendable {
        let luma: [UInt8]
        let match: ScreenCaptureStitcher.Match?
    }

    /// Off the main actor: a retina frame is millions of pixels and the search compares every offset.
    @concurrent
    private nonisolated static func analyze(
        _ image: CGImage, previousLuma: [UInt8], previousWidth: Int, previousHeight: Int,
        expectedShift: Int?
    ) async -> Frame? {
        guard let luma = grayscaleLuma(of: image) else { return nil }
        guard !previousLuma.isEmpty else { return Frame(luma: luma, match: nil) }
        guard image.width == previousWidth, image.height == previousHeight else {
            return Frame(luma: luma, match: .unmatched)
        }
        let match = ScreenCaptureStitcher.matchVerticalShift(
            previous: previousLuma, current: luma, width: image.width, height: image.height,
            expectedShift: expectedShift)
        return Frame(luma: luma, match: match)
    }

    private func expectedShift(pixelsPerPoint: Double) -> Int? {
        guard scrollHintIsReliable, pendingScrollPoints > 0 else { return nil }
        return Int((pendingScrollPoints * pixelsPerPoint).rounded())
    }

    private func ingest(_ image: CGImage, frame: Frame?) {
        guard let frame else { return }
        guard let match = frame.match else {
            guard strips.isEmpty else { return }
            strips.append(image)
            lastLuma = frame.luma
            lastWidth = image.width
            lastHeight = image.height
            stitchedWidth = image.width
            stitchedHeight = image.height
            frameCount = 1
            resetScrollHint()
            return
        }
        guard case .shifted(let shift) = match, shift > 0, shift < image.height else { return }

        let cropRect = CGRect(x: 0, y: image.height - shift, width: image.width, height: shift)
        guard let newStrip = image.cropping(to: cropRect) else { return }
        strips.append(newStrip)
        lastLuma = frame.luma
        stitchedHeight += shift
        frameCount += 1
        resetScrollHint()
    }

    private func resetScrollHint() {
        pendingScrollPoints = 0
        scrollHintIsReliable = true
    }

    /// Content moves up by the wheel's downward travel; line-based wheels give no usable distance.
    private func startScrollMonitor() {
        guard scrollMonitor == nil else { return }
        scrollMonitor = NSEvent.addGlobalMonitorForEvents(matching: .scrollWheel) { [weak self] event in
            guard let self, !self.autoScroll else { return }
            if event.hasPreciseScrollingDeltas {
                self.pendingScrollPoints -= Double(event.scrollingDeltaY)
            } else {
                self.scrollHintIsReliable = false
            }
        }
    }

    private func postScrollTick(at point: CGPoint) {
        if let move = CGEvent(
            mouseEventSource: nil, mouseType: .mouseMoved, mouseCursorPosition: point, mouseButton: .left)
        {
            move.post(tap: .cghidEventTap)
        }
        if let scroll = CGEvent(
            scrollWheelEvent2Source: nil, units: .pixel, wheelCount: 1, wheel1: -Self.autoScrollPoints,
            wheel2: 0, wheel3: 0)
        {
            scroll.post(tap: .cghidEventTap)
        }
    }

    private nonisolated static func grayscaleLuma(of image: CGImage) -> [UInt8]? {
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
