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
    private var continuation: CheckedContinuation<ScreenCaptureAllInOneChoice?, Never>?
    private lazy var precisionCrosshairCursor: NSCursor = Self.makeCrosshairCursor()

    var isPresenting: Bool { continuation != nil }

    /// Nil when the user cancels, or when a selection is already on screen.
    func select(
        allowsWindows: Bool, freezeScreen: Bool = false, metrics: InterfaceMetrics
    ) async -> ScreenCaptureTarget? {
        await run(
            allowsWindows: allowsWindows, freezeScreen: freezeScreen, metrics: metrics,
            allInOne: nil)?.target
    }

    /// The selection stays up with handles and an action bar until one is picked; nil cancels.
    func selectAllInOne(
        highlighting action: ScreenCaptureAllInOneAction, metrics: InterfaceMetrics
    ) async -> ScreenCaptureAllInOneChoice? {
        await run(allowsWindows: true, freezeScreen: false, metrics: metrics, allInOne: action)
    }

    private func run(
        allowsWindows: Bool, freezeScreen: Bool, metrics: InterfaceMetrics,
        allInOne: ScreenCaptureAllInOneAction?
    ) async -> ScreenCaptureAllInOneChoice? {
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
            windows: allowsWindows ? ScreenCaptureWindowScanner.windows(primaryHeight: primaryHeight) : [],
            isAdjustable: allInOne != nil, highlightedAction: allInOne ?? .screenshot)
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
                session: session, screenFrame: screen.frame, safeTop: safeTop, frozenBackdrop: frozen,
                onAction: { [weak self] action in self?.choose(action) },
                onCancel: { [weak self] in self?.finish(nil) })
                .environment(\.metrics, metrics)
                .motionScope()
            let view = ScreenCaptureTrackingView(
                content: content, accessory: loupe,
                cursor: { [weak self, weak session] in
                    guard let session, session.mode != .window else { return .pointingHand }
                    if let grip = session.grip(at: session.pointer) {
                        return Self.cursor(for: grip, dragging: session.isDragging)
                    }
                    return self?.precisionCrosshairCursor ?? .crosshair
                },
                interactiveRect: { [weak session] in
                    session.flatMap { ScreenCaptureOverlayView.barFrame(for: $0, on: screen.frame) }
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
        session.setZooming(NSEvent.modifierFlags.contains(.command))
        precisionCrosshairCursor.set()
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
            if let target = session.end(at: point) {
                finish(ScreenCaptureAllInOneChoice(target: target, action: .screenshot))
            }
        case .shape(let shape): session.reshape(shape)
        case .zoom(let zooming): session.setZooming(zooming)
        case .cancel: finish(nil)
        case .spaceDown where session.isDragging: session.setMoving(true)
        case .spaceDown:
            session.toggleMode()
            (session.mode == .window ? NSCursor.pointingHand : precisionCrosshairCursor).set()
        case .spaceUp: session.setMoving(false)
        case .confirm: choose(session.highlightedAction)
        case .action(let action): choose(action)
        }
        refreshLoupes()
    }

    /// Guides follow the pointer in region mode; the magnifier loupe appears only while holding ⌘.
    private func refreshLoupes() {
        guard let session else { return }
        let region = session.mode == .region
        let showCrosshair = region && !session.isDragging && !session.isSettled
        let showLoupe = region && session.isZooming
        for (index, screen) in screens.enumerated() where loupes.indices.contains(index) {
            let inside = screen.frame.contains(session.pointer)
            loupes[index].update(
                pointer: inside ? ScreenCaptureGeometry.local(session.pointer, in: screen.frame) : nil,
                showsCrosshair: showCrosshair,
                showsLoupe: showLoupe)
            if inside, region { requestSnapshot(of: screen, for: loupes[index]) }
        }
    }

    private func choose(_ action: ScreenCaptureAllInOneAction) {
        guard let choice = session?.choose(action) else { return }
        finish(choice)
    }

    private static func cursor(for grip: ScreenCaptureSelectionGrip, dragging: Bool) -> NSCursor {
        if grip.isMove { return dragging ? .closedHand : .openHand }
        let position: NSCursor.FrameResizePosition =
            switch (grip.left, grip.right, grip.bottom, grip.top) {
            case (true, _, _, true): .topLeft
            case (_, true, _, true): .topRight
            case (true, _, true, _): .bottomLeft
            case (_, true, true, _): .bottomRight
            case (true, _, _, _): .left
            case (_, true, _, _): .right
            case (_, _, _, true): .top
            default: .bottom
            }
        return .frameResize(position: position, directions: .all)
    }

    /// CleanShot-style thin crosshair with an open center pixel aperture and dark outer halo.
    private static func makeCrosshairCursor() -> NSCursor {
        let side: CGFloat = 25
        let center = side / 2
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            let armStart: CGFloat = 4
            let armEnd: CGFloat = 11.5
            let segments: [(CGPoint, CGPoint)] = [
                (CGPoint(x: center - armEnd, y: center), CGPoint(x: center - armStart, y: center)),
                (CGPoint(x: center + armStart, y: center), CGPoint(x: center + armEnd, y: center)),
                (CGPoint(x: center, y: center - armEnd), CGPoint(x: center, y: center - armStart)),
                (CGPoint(x: center, y: center + armStart), CGPoint(x: center, y: center + armEnd))
            ]

            ctx.setLineCap(.round)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.75).cgColor)
            ctx.setLineWidth(3)
            for (from, to) in segments {
                ctx.move(to: from)
                ctx.addLine(to: to)
            }
            ctx.strokePath()

            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.25)
            for (from, to) in segments {
                ctx.move(to: from)
                ctx.addLine(to: to)
            }
            ctx.strokePath()

            let ring = CGRect(x: center - 2.5, y: center - 2.5, width: 5, height: 5)
            ctx.setStrokeColor(NSColor.black.withAlphaComponent(0.6).cgColor)
            ctx.setLineWidth(1.8)
            ctx.strokeEllipse(in: ring)
            ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.95).cgColor)
            ctx.setLineWidth(0.9)
            ctx.strokeEllipse(in: ring)
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: center, y: center))
    }

    /// Read once the panels are up, without Valcast's windows, so the overlay never reaches it.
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
    private func finish(_ choice: ScreenCaptureAllInOneChoice?) {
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
        continuation?.resume(returning: choice)
        continuation = nil
    }
}
