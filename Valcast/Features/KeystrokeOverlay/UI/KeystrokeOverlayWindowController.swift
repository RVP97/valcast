import AppKit
import SwiftUI

/// Lazily owns the overlay NSPanel so zero window or hosting view exists while idle.
@MainActor
final class KeystrokeOverlayWindowController {
    var onCustomOriginChanged: ((KeystrokeCustomOrigin) -> Void)?

    private var panel: KeystrokeOverlayPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var lastDisplayTarget: KeystrokeOverlayDisplayTarget = .active
    private var lastState = KeystrokeOverlayRenderState()
    private var lastCustomOrigin: KeystrokeCustomOrigin?
    private var settleTask: Task<Void, Never>?

    private static var settleDelay: Duration {
        .milliseconds(Int(Motion.duration(KeystrokeOverlayView.exitDuration) * 1000) + 30)
    }

    func render(
        state: KeystrokeOverlayRenderState,
        displayTarget: KeystrokeOverlayDisplayTarget,
        customOrigin: KeystrokeCustomOrigin?
    ) {
        lastDisplayTarget = displayTarget
        lastState = state
        lastCustomOrigin = customOrigin
        settleTask?.cancel()
        settleTask = nil

        guard !state.lines.isEmpty || state.isPositionUnlocked else {
            fadeOut(thenTeardown: false)
            return
        }

        let panel = ensurePanel()
        panel.setDraggable(state.isPositionUnlocked)
        setRoot(state)
        // Shrinking now would clip a fading line, so the panel only narrows once it has gone.
        let shrinks = place(allowShrink: false)
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
        if shrinks {
            scheduleSettle { $0.place(allowShrink: true) }
        }
    }

    /// Lets the last line fade inside the panel before it leaves the screen.
    func fadeOut(thenTeardown: Bool) {
        settleTask?.cancel()
        guard let panel, panel.isVisible, hostingView != nil else {
            finishFade(thenTeardown: thenTeardown)
            return
        }
        var empty = lastState
        empty.lines = []
        empty.isPositionUnlocked = false
        setRoot(empty)
        scheduleSettle { $0.finishFade(thenTeardown: thenTeardown) }
    }

    private func finishFade(thenTeardown: Bool) {
        if thenTeardown {
            teardown()
        } else {
            hide()
        }
    }

    func hide() {
        settleTask?.cancel()
        settleTask = nil
        panel?.orderOut(nil)
    }

    func teardown() {
        settleTask?.cancel()
        settleTask = nil
        panel?.onDragFinished = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        hostingView = nil
    }

    private func setRoot(_ state: KeystrokeOverlayRenderState) {
        let root = AnyView(KeystrokeOverlayView(state: state).motionScope())
        if let hostingView {
            hostingView.rootView = root
        } else if let panel {
            let host = NSHostingView(rootView: root)
            host.sizingOptions = []
            panel.contentView = host
            hostingView = host
        }
    }

    /// Returns true when the panel stayed larger than its content and should shrink later.
    @discardableResult
    private func place(allowShrink: Bool) -> Bool {
        guard let panel, let hostingView, let screen = targetScreen(for: lastDisplayTarget) else {
            return false
        }
        hostingView.layoutSubtreeIfNeeded()
        let fitting = hostingView.fittingSize
        let current = panel.isVisible ? panel.frame.size : .zero
        let size =
            allowShrink
            ? fitting
            : CGSize(width: max(fitting.width, current.width), height: max(fitting.height, current.height))
        let frame = KeystrokeOverlayPlacement.frame(
            for: size,
            in: screen.visibleFrame,
            anchor: lastState.anchor,
            customOrigin: lastCustomOrigin)
        if frame != panel.frame {
            panel.setFrame(frame, display: true)
        }
        return size != fitting
    }

    private func scheduleSettle(_ action: @escaping (KeystrokeOverlayWindowController) -> Void) {
        settleTask?.cancel()
        let delay = Self.settleDelay
        settleTask = Task { [weak self] in
            do { try await Task.sleep(for: delay) } catch { return }
            guard let self else { return }
            settleTask = nil
            action(self)
        }
    }

    private func ensurePanel() -> KeystrokeOverlayPanel {
        if let panel { return panel }
        let created = KeystrokeOverlayPanel()
        created.onDragFinished = { [weak self] frame in
            guard let self, let screen = self.targetScreen(for: self.lastDisplayTarget) else { return }
            let normalized = KeystrokeOverlayPlacement.normalizedCustomOrigin(
                from: frame, in: screen.visibleFrame)
            self.onCustomOriginChanged?(normalized)
        }
        panel = created
        return created
    }

    private func targetScreen(for target: KeystrokeOverlayDisplayTarget) -> NSScreen? {
        switch target {
        case .active: return NSScreen.underCursor ?? NSScreen.primary
        case .primary: return NSScreen.primary ?? NSScreen.underCursor
        }
    }
}
