import AppKit
import SwiftUI

/// A card's body: a swipe toward the edge dismisses it, and any other drag carries the file out.
struct ScreenCaptureQuickAccessSurface: NSViewRepresentable {
    let card: ScreenCaptureQuickAccessCard
    let corner: ScreenCaptureQuickAccessCorner
    let controller: ScreenCaptureQuickAccessController

    func makeNSView(context: Context) -> ScreenCaptureQuickAccessSurfaceView {
        let view = ScreenCaptureQuickAccessSurfaceView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ view: ScreenCaptureQuickAccessSurfaceView, context: Context) {
        view.card = card
        view.corner = corner
        view.controller = controller
    }
}

final class ScreenCaptureQuickAccessSurfaceView: NSView, NSDraggingSource {
    private enum Gesture {
        case idle
        case pending(start: CGPoint)
        case swiping(start: CGPoint)
        case scrolling(translation: CGFloat)
        case draggingOut
    }

    weak var card: ScreenCaptureQuickAccessCard?
    weak var controller: ScreenCaptureQuickAccessController?
    var corner: ScreenCaptureQuickAccessCorner = .bottomLeft
    private var gesture = Gesture.idle
    private var lastSample: (time: TimeInterval, x: CGFloat)?
    private var velocity: CGFloat = 0
    private var peakOutwardSpeed: CGFloat = 0

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
    override var mouseDownCanMoveWindow: Bool { false }

    override func mouseDown(with event: NSEvent) {
        gesture = .pending(start: NSEvent.mouseLocation)
        guard event.clickCount == 2, let card else { return }
        gesture = .idle
        controller?.annotate(card)
    }

    /// Screen points, so the reading stays steady while the card itself moves under the pointer.
    override func mouseDragged(with event: NSEvent) {
        let point = NSEvent.mouseLocation
        switch gesture {
        case .pending(let start):
            let translation = CGSize(width: point.x - start.x, height: point.y - start.y)
            guard hypot(translation.width, translation.height) > ScreenCaptureQuickAccessLayout.dragThreshold
            else { return }
            if ScreenCaptureQuickAccessLayout.isSwipe(translation, corner: corner) {
                gesture = .swiping(start: start)
                lastSample = nil
                peakOutwardSpeed = 0
                track(translation.width, at: event.timestamp)
            } else {
                beginDragOut(with: event)
            }
        case .swiping(let start):
            track(point.x - start.x, at: event.timestamp)
        default:
            break
        }
    }

    override func mouseUp(with event: NSEvent) {
        if case .swiping = gesture, let card {
            let effectiveVelocity = peakOutwardSpeed * corner.outward
            controller?.endSwipe(card, velocity: abs(effectiveVelocity) > abs(velocity) ? effectiveVelocity : velocity)
        }
        if case .draggingOut = gesture { return }
        gesture = .idle
        peakOutwardSpeed = 0
    }

    override func rightMouseDown(with event: NSEvent) {
        guard let card, let controller else { return }
        let menu = controller.makeContextMenu(for: card)
        NSMenu.popUpContextMenu(menu, with: event, for: self)
    }

    /// Trackpad two-finger swipe is also routed from the hosting view so hovering buttons never blocks it.
    override func scrollWheel(with event: NSEvent) {
        guard let card else { return }
        handleScrollSwipe(event, for: card)
    }

    func handleScrollSwipe(_ event: NSEvent, for card: ScreenCaptureQuickAccessCard) {
        guard event.hasPreciseScrollingDeltas else { return }
        let fingers = event.scrollingDeltaX * (event.isDirectionInvertedFromDevice ? 1 : -1)
        if event.momentumPhase == .began {
            if fingers * corner.outward > 1.5, card.swipeOffset * corner.outward > 6 {
                gesture = .idle
                peakOutwardSpeed = 0
                controller?.dismissBySwipe(card)
            }
            return
        }
        guard event.momentumPhase.isEmpty else { return }
        switch (event.phase, gesture) {
        case (.began, .idle), (.mayBegin, .idle):
            gesture = .scrolling(translation: 0)
            lastSample = nil
            peakOutwardSpeed = 0
        case (.changed, .idle):
            guard abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else { return }
            gesture = .scrolling(translation: fingers)
            lastSample = nil
            peakOutwardSpeed = 0
            track(fingers, at: event.timestamp)
        case (.changed, .scrolling(let translation)):
            guard translation != 0 || abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) * 0.75 else {
                gesture = .idle
                return
            }
            let next = translation + fingers
            gesture = .scrolling(translation: next)
            track(next, at: event.timestamp)
        case (.ended, .scrolling), (.cancelled, .scrolling):
            gesture = .idle
            let effectiveVelocity = peakOutwardSpeed * corner.outward
            controller?.endSwipe(card, velocity: abs(effectiveVelocity) > abs(velocity) ? effectiveVelocity : velocity)
            peakOutwardSpeed = 0
        default:
            break
        }
    }

    private func track(_ translation: CGFloat, at time: TimeInterval) {
        if let lastSample, time > lastSample.time {
            velocity = (translation - lastSample.x) / (time - lastSample.time)
            let outwardSpeed = velocity * corner.outward
            if outwardSpeed > peakOutwardSpeed {
                peakOutwardSpeed = outwardSpeed
            }
        } else {
            velocity = 0
        }
        lastSample = (time, translation)
        if let card { controller?.swipe(card, translation: translation) }
    }

    private func beginDragOut(with event: NSEvent) {
        guard let card else { return }
        gesture = .draggingOut
        let item = NSDraggingItem(pasteboardWriter: (card.savedURL ?? card.file) as NSURL)
        item.setDraggingFrame(bounds, contents: NSImage(cgImage: card.thumbnail, size: bounds.size))
        beginDraggingSession(with: [item], event: event, source: self)
        controller?.beginDragOut(card)
    }

    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        .copy
    }

    func draggingSession(
        _ session: NSDraggingSession, endedAt screenPoint: NSPoint, operation: NSDragOperation
    ) {
        gesture = .idle
        guard let card else { return }
        controller?.endDragOut(card, delivered: !operation.isEmpty)
    }
}
