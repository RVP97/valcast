import AppKit
import SwiftUI

/// Owns the selector's panels, one per display, and answers with what the user picked.
@MainActor
final class ScreenCaptureOverlayController {
    private var panels: [ScreenCaptureOverlayPanel] = []
    private var session: ScreenCaptureSelectionSession?
    private var continuation: CheckedContinuation<ScreenCaptureTarget?, Never>?

    var isPresenting: Bool { continuation != nil }

    /// Nil when the user cancels, or when a selection is already on screen.
    func select(allowsWindows: Bool, metrics: InterfaceMetrics) async -> ScreenCaptureTarget? {
        guard continuation == nil, !Task.isCancelled, let primary = NSScreen.screens.first else {
            return nil
        }
        let primaryHeight = primary.frame.height
        let session = ScreenCaptureSelectionSession(
            screens: NSScreen.screens.map { .init(frame: $0.frame, scale: $0.backingScaleFactor) },
            primaryHeight: primaryHeight, pointer: NSEvent.mouseLocation,
            windows: allowsWindows ? ScreenCaptureWindowScanner.windows(primaryHeight: primaryHeight) : [])
        self.session = session
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                present(session, metrics: metrics)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(nil) }
        }
    }

    func cancel() {
        finish(nil)
    }

    private func present(_ session: ScreenCaptureSelectionSession, metrics: InterfaceMetrics) {
        panels = NSScreen.screens.map { screen in
            let content = ScreenCaptureOverlayView(session: session, screenFrame: screen.frame)
                .environment(\.metrics, metrics)
            let view = ScreenCaptureTrackingView(
                content: content,
                cursor: { [weak session] in
                    session?.mode == .window ? NSCursor.pointingHand : NSCursor.crosshair
                },
                onEvent: { [weak self] in self?.handle($0) })
            return ScreenCaptureOverlayPanel(screen: screen, content: view)
        }
        let pointer = NSEvent.mouseLocation
        for panel in panels {
            panel.orderFrontRegardless()
        }
        let key = panels.first { $0.frame.contains(pointer) } ?? panels.first
        key?.makeKey()
        key?.makeFirstResponder(key?.contentView)
        NSCursor.crosshair.set()
    }

    private func handle(_ event: ScreenCaptureTrackingView.Event) {
        guard let session else { return }
        switch event {
        case .moved(let point): session.move(to: point)
        case .down(let point): session.begin(at: point)
        case .dragged(let point): session.drag(to: point)
        case .up(let point):
            if let target = session.end(at: point) { finish(target) }
        case .cancel: finish(nil)
        case .toggleMode:
            session.toggleMode()
            (session.mode == .window ? NSCursor.pointingHand : NSCursor.crosshair).set()
        }
    }

    /// Resumes exactly once; the panels leave before the caller captures what was under them.
    private func finish(_ target: ScreenCaptureTarget?) {
        for panel in panels {
            panel.orderOut(nil)
        }
        panels = []
        session = nil
        NSCursor.arrow.set()
        continuation?.resume(returning: target)
        continuation = nil
    }
}
