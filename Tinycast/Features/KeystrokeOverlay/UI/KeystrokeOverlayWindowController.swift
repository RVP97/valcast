import AppKit
import SwiftUI

/// Lazily owns the overlay NSPanel so zero window or hosting view exists while idle.
@MainActor
final class KeystrokeOverlayWindowController {
    var onCustomOriginChanged: ((KeystrokeCustomOrigin) -> Void)?

    private var panel: KeystrokeOverlayPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var lastDisplayTarget: KeystrokeOverlayDisplayTarget = .active

    func render(
        state: KeystrokeOverlayRenderState,
        displayTarget: KeystrokeOverlayDisplayTarget,
        customOrigin: KeystrokeCustomOrigin?
    ) {
        lastDisplayTarget = displayTarget

        guard !state.lines.isEmpty || state.isPositionUnlocked else {
            hide()
            return
        }

        let panel = ensurePanel()
        panel.setDraggable(state.isPositionUnlocked)
        let root = AnyView(KeystrokeOverlayView(state: state).motionScope())

        if let hostingView {
            hostingView.rootView = root
        } else {
            let host = NSHostingView(rootView: root)
            host.sizingOptions = []
            panel.contentView = host
            hostingView = host
        }

        guard let hostingView, let screen = targetScreen(for: displayTarget) else { return }
        hostingView.layoutSubtreeIfNeeded()
        let fittingSize = hostingView.fittingSize
        let frame = KeystrokeOverlayPlacement.frame(
            for: fittingSize,
            in: screen.visibleFrame,
            anchor: state.anchor,
            customOrigin: customOrigin)

        panel.setFrame(frame, display: true)
        if !panel.isVisible {
            panel.orderFrontRegardless()
        }
    }

    func hide() {
        panel?.orderOut(nil)
    }

    func teardown() {
        panel?.onDragFinished = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        hostingView = nil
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
