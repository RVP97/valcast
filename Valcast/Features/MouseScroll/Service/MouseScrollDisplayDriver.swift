import AppKit
import QuartzCore

/// On-demand display-synchronized animation loop; zero idle wakeups once scroll velocity settles.
@MainActor
final class MouseScrollDisplayDriver {
    var onFrame: ((TimeInterval) -> Bool)?

    private var displayLink: CADisplayLink?
    private var proxy: DisplayLinkProxy?
    private var fallbackTimer: DispatchSourceTimer?
    private var lastTimestamp: CFTimeInterval?

    isolated deinit {
        stop()
    }

    var isRunning: Bool {
        displayLink != nil || fallbackTimer != nil
    }

    func startIfNeeded() {
        guard !isRunning else { return }
        lastTimestamp = nil

        if let screen = activeScreen() {
            let proxy = DisplayLinkProxy { [weak self] link in
                self?.handleDisplayLink(link)
            }
            let link = screen.displayLink(target: proxy, selector: #selector(DisplayLinkProxy.tick(_:)))
            link.add(to: .main, forMode: .common)
            self.proxy = proxy
            self.displayLink = link
            return
        }

        // Headless fallback when no display is attached.
        let timer = DispatchSource.makeTimerSource(queue: .main)
        timer.schedule(deadline: .now(), repeating: .microseconds(8_333), leeway: .microseconds(500))
        timer.setEventHandler { [weak self] in
            self?.handleFallbackTick()
        }
        timer.resume()
        fallbackTimer = timer
    }

    func stop() {
        displayLink?.invalidate()
        displayLink = nil
        proxy = nil
        fallbackTimer?.cancel()
        fallbackTimer = nil
        lastTimestamp = nil
    }

    private func activeScreen() -> NSScreen? {
        let cursor = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(cursor, $0.frame, false) }
            ?? NSScreen.main
            ?? NSScreen.screens.first
    }

    private func handleDisplayLink(_ link: CADisplayLink) {
        let now = link.timestamp
        let dt: TimeInterval
        if let lastTimestamp {
            let delta = now - lastTimestamp
            dt = delta > 0 ? delta : (link.targetTimestamp - now)
        } else {
            let frameDuration = link.targetTimestamp - now
            dt = frameDuration > 0 ? frameDuration : (1.0 / 120.0)
        }
        lastTimestamp = now

        let keepGoing = onFrame?(dt) ?? false
        if !keepGoing {
            stop()
        }
    }

    private func handleFallbackTick() {
        let now = CACurrentMediaTime()
        let dt = lastTimestamp.map { max(now - $0, 1.0 / 240.0) } ?? (1.0 / 120.0)
        lastTimestamp = now

        let keepGoing = onFrame?(dt) ?? false
        if !keepGoing {
            stop()
        }
    }
}

@MainActor
private final class DisplayLinkProxy: NSObject {
    private let handler: (CADisplayLink) -> Void

    init(handler: @escaping (CADisplayLink) -> Void) {
        self.handler = handler
    }

    @objc func tick(_ link: CADisplayLink) {
        handler(link)
    }
}
