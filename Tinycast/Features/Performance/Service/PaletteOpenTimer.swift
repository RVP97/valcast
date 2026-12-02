import AppKit
import QuartzCore

/// Times each summon to the first display refresh after it, the moment the panel can be on glass.
@MainActor
final class PaletteOpenTimer: NSObject {
    private(set) var samples = LatencySamples()
    private var start: ContinuousClock.Instant?
    private var displayLink: CADisplayLink?

    func begin() {
        start = .now
    }

    /// One link per summon, released on its first tick, so nothing runs while the palette is idle.
    func awaitFirstFrame(in view: NSView) {
        guard start != nil else { return }
        displayLink?.invalidate()
        let link = view.displayLink(target: self, selector: #selector(frameDidFire))
        link.add(to: .main, forMode: .common)
        displayLink = link
    }

    @objc private func frameDidFire(_ link: CADisplayLink) {
        link.invalidate()
        if displayLink === link { displayLink = nil }
        guard let start else { return }
        self.start = nil
        samples.append(.now - start)
    }
}
