import AppKit
import SwiftUI

/// Owns the selector's panels, one per display, and answers with what the user picked.
@MainActor
final class ScreenCaptureOverlayController {
    private var panels: [ScreenCaptureOverlayPanel] = []
    private var screens: [NSScreen] = []
    private var loupes: [ScreenCaptureLoupeView] = []
    private var session: ScreenCaptureSelectionSession?
    /// One display's snapshot at a time, so a wall of 5K displays never sits in memory at once.
    private var snapshotDisplay: CGDirectDisplayID?
    private var snapshotTask: Task<Void, Never>?
    private var continuation: CheckedContinuation<ScreenCaptureTarget?, Never>?

    var isPresenting: Bool { continuation != nil }

    /// Nil when the user cancels, or when a selection is already on screen.
    func select(
        allowsWindows: Bool, freezeScreen: Bool = false, metrics: InterfaceMetrics
    ) async -> ScreenCaptureTarget? {
        guard continuation == nil, !Task.isCancelled, let primary = NSScreen.screens.first else {
            return nil
        }
        var frozenImages: [CGDirectDisplayID: CGImage] = [:]
        if freezeScreen {
            for screen in NSScreen.screens {
                if let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber {
                    let displayID = CGDirectDisplayID(num.uint32Value)
                    let w = Int((screen.frame.width * screen.backingScaleFactor).rounded())
                    let h = Int((screen.frame.height * screen.backingScaleFactor).rounded())
                    if let snap = try? await ScreenCaptureRunner.snapshot(of: displayID, width: w, height: h) {
                        frozenImages[displayID] = snap
                    }
                }
            }
        }
        guard !Task.isCancelled else { return nil }
        let primaryHeight = primary.frame.height
        let session = ScreenCaptureSelectionSession(
            screens: NSScreen.screens.map { .init(frame: $0.frame, scale: $0.backingScaleFactor) },
            primaryHeight: primaryHeight, pointer: NSEvent.mouseLocation,
            windows: allowsWindows ? ScreenCaptureWindowScanner.windows(primaryHeight: primaryHeight) : [])
        self.session = session
        return await withTaskCancellationHandler {
            await withCheckedContinuation { continuation in
                self.continuation = continuation
                present(session, frozenImages: frozenImages, metrics: metrics)
            }
        } onCancel: {
            Task { @MainActor [weak self] in self?.finish(nil) }
        }
    }

    func cancel() {
        finish(nil)
    }

    private func present(
        _ session: ScreenCaptureSelectionSession,
        frozenImages: [CGDirectDisplayID: CGImage],
        metrics: InterfaceMetrics
    ) {
        screens = NSScreen.screens
        loupes = screens.map { _ in ScreenCaptureLoupeView() }
        panels = zip(screens, loupes).map { screen, loupe in
            let safeTop = max(screen.frame.maxY - screen.visibleFrame.maxY, 0)
            let displayID = (screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber)
                .map { CGDirectDisplayID($0.uint32Value) }
            let frozen = displayID.flatMap { frozenImages[$0] }
            if let frozen { loupe.snapshot = frozen }
            let content = ScreenCaptureOverlayView(
                session: session, screenFrame: screen.frame, safeTop: safeTop, frozenBackdrop: frozen)
                .environment(\.metrics, metrics)
                .motionScope()
            let view = ScreenCaptureTrackingView(
                content: content, accessory: loupe,
                cursor: { [weak session] in
                    session?.mode == .window ? NSCursor.pointingHand : NSCursor.crosshair
                },
                onEvent: { [weak self] in self?.handle($0) })
            return ScreenCaptureOverlayPanel(screen: screen, content: view)
        }
        let pointer = NSEvent.mouseLocation
        let key = panels.first { $0.frame.contains(pointer) } ?? panels.first
        for panel in panels where panel !== key {
            panel.orderFrontRegardless()
        }
        // A non-activating panel only takes Space/Esc from other apps via makeKeyAndOrderFront.
        key?.makeKeyAndOrderFront(nil)
        key?.makeFirstResponder(key?.contentView)
        NSCursor.crosshair.set()
        refreshLoupes()
    }

    private func handle(_ event: ScreenCaptureTrackingView.Event) {
        guard let session else { return }
        switch event {
        case .moved(let point):
            session.move(to: point)
            if let hovered = panels.first(where: { $0.frame.contains(point) }), !hovered.isKeyWindow {
                hovered.makeKeyAndOrderFront(nil)
                hovered.makeFirstResponder(hovered.contentView)
            }
        case .down(let point): session.begin(at: point)
        case .dragged(let point): session.drag(to: point)
        case .up(let point):
            if let target = session.end(at: point) { finish(target) }
        case .shape(let shape): session.reshape(shape)
        case .cancel: finish(nil)
        case .spaceDown where session.isDragging: session.setMoving(true)
        case .spaceDown:
            session.toggleMode()
            (session.mode == .window ? NSCursor.pointingHand : NSCursor.crosshair).set()
        case .spaceUp: session.setMoving(false)
        }
        refreshLoupes()
    }

    /// The guides show on the display under the pointer only, and never while picking a window.
    private func refreshLoupes() {
        guard let session else { return }
        let region = session.mode == .region
        for (index, screen) in screens.enumerated() where loupes.indices.contains(index) {
            let inside = screen.frame.contains(session.pointer)
            loupes[index].update(
                pointer: inside ? ScreenCaptureGeometry.local(session.pointer, in: screen.frame) : nil,
                showsCrosshair: region && !session.isDragging, showsLoupe: region)
            if inside, region { requestSnapshot(of: screen, for: loupes[index]) }
        }
    }

    /// Read once the panels are up, without Tinycast's windows, so the overlay never reaches it.
    private func requestSnapshot(of screen: NSScreen, for loupe: ScreenCaptureLoupeView) {
        guard
            let number = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return }
        let display = CGDirectDisplayID(number.uint32Value)
        guard display != snapshotDisplay else { return }
        snapshotDisplay = display
        snapshotTask?.cancel()
        loupes.forEach { $0.snapshot = nil }
        let width = Int((screen.frame.width * screen.backingScaleFactor).rounded())
        let height = Int((screen.frame.height * screen.backingScaleFactor).rounded())
        snapshotTask = Task { [weak self] in
            let image = try? await ScreenCaptureRunner.snapshot(of: display, width: width, height: height)
            guard let image, !Task.isCancelled, let self, self.snapshotDisplay == display,
                self.loupes.contains(where: { $0 === loupe })
            else { return }
            loupe.snapshot = image
            self.refreshLoupes()
        }
    }

    /// Resumes exactly once; the panels leave before the caller captures what was under them.
    private func finish(_ target: ScreenCaptureTarget?) {
        for panel in panels {
            panel.orderOut(nil)
        }
        panels = []
        snapshotTask?.cancel()
        snapshotTask = nil
        snapshotDisplay = nil
        loupes = []
        screens = []
        session = nil
        NSCursor.arrow.set()
        continuation?.resume(returning: target)
        continuation = nil
    }
}
