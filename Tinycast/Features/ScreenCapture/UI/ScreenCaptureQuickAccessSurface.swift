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
        if case .swiping = gesture, let card { controller?.endSwipe(card, velocity: velocity) }
        if case .draggingOut = gesture { return }
        gesture = .idle
    }

    /// A trackpad swipe reads the fingers' direction, whichever way scrolling is set to go.
    override func scrollWheel(with event: NSEvent) {
        guard event.hasPreciseScrollingDeltas, event.momentumPhase.isEmpty, let card else { return }
        let fingers = event.scrollingDeltaX * (event.isDirectionInvertedFromDevice ? 1 : -1)
        switch (event.phase, gesture) {
        case (.began, .idle):
            gesture = .scrolling(translation: 0)
            lastSample = nil
        case (.changed, .scrolling(let translation)):
            guard translation != 0 || abs(event.scrollingDeltaX) > abs(event.scrollingDeltaY) else {
                gesture = .idle
                return
            }
            gesture = .scrolling(translation: translation + fingers)
            track(translation + fingers, at: event.timestamp)
        case (.ended, .scrolling), (.cancelled, .scrolling):
            gesture = .idle
            controller?.endSwipe(card, velocity: velocity)
        default:
            break
        }
    }

    private func track(_ translation: CGFloat, at time: TimeInterval) {
        if let lastSample, time > lastSample.time {
            velocity = (translation - lastSample.x) / (time - lastSample.time)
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
