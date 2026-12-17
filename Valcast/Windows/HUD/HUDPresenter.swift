import AppKit
import SwiftUI

/// What both HUDs agree on: one at a time, replace, fade, dwell, fade away.
@MainActor
final class HUDPresenter {
    enum Anchor {
        case edgeInset(CGFloat)
        case heightFraction(CGFloat)
    }

    private let anchor: Anchor
    private let dwell: TimeInterval
    private let screen: () -> NSScreen?
    private var panel: HUDPanel?
    private var dismissal: Task<Void, Never>?
    private var activeDwell: TimeInterval
    private var presentationID: UInt64 = 0

    init(anchor: Anchor, dwell: TimeInterval, screen: @escaping () -> NSScreen?) {
        self.anchor = anchor
        self.dwell = dwell
        self.activeDwell = dwell
        self.screen = screen
    }

    /// A nil `size` lets SwiftUI measure; progress has no dwell, so it waits to be replaced.
    func show(
        _ view: some View, size: CGSize? = nil, dwells: Bool = true,
        dwell: TimeInterval? = nil, interactive: Bool = false
    ) {
        presentationID &+= 1
        let token = presentationID
        activeDwell = dwell ?? self.dwell
        let panel = panel ?? make(acceptsMouseEvents: interactive)
        panel.ignoresMouseEvents = !interactive
        let root = Group {
            if dwells && interactive {
                view.onHover { [weak self] hovered in
                    self?.setDismissalPaused(hovered, for: token)
                }
            } else {
                view
            }
        }
        let host = HUDHostingView(rootView: root.motionScope())
        // Never size from `host.frame` after attaching: AppKit resets it to the content rect.
        let content = size ?? host.fittingSize
        host.sizingOptions = []
        host.safeAreaRegions = []
        host.setFrameSize(content)
        panel.setContentSize(content)
        panel.contentView = host
        place(panel)
        // A panel on screen may be mid-fade, so bring it back rather than start another.
        if panel.isVisible {
            panel.cancelFade()
            refreshShadowAfterEntrance(panel)
        } else {
            panel.fadeIn(duration: Theme.Duration.enter) { panel.orderFrontRegardless() }
        }
        if dwells { scheduleDismissal(after: activeDwell) } else { dismissal?.cancel() }
    }

    func dismiss() {
        presentationID &+= 1
        dismissal?.cancel()
        guard let panel, panel.isVisible else { return }
        panel.fadeOut(duration: Theme.Duration.exit)
    }

    /// Re-arms the dismissal, so a repeat extends the dwell rather than replaying it.
    func extend() {
        guard let panel, panel.isVisible else { return }
        panel.cancelFade()
        scheduleDismissal(after: activeDwell)
    }

    var isShowing: Bool { panel?.isVisible ?? false }

    private func setDismissalPaused(_ paused: Bool, for token: UInt64) {
        guard token == presentationID, let panel, panel.isVisible else { return }
        if paused {
            dismissal?.cancel()
            panel.cancelFade()
        } else {
            scheduleDismissal(after: dwell)
        }
    }

    private func scheduleDismissal(after delay: TimeInterval) {
        dismissal?.cancel()
        dismissal = Task { [weak self] in
            try? await Task.sleep(for: .seconds(delay))
            guard !Task.isCancelled else { return }
            self?.panel?.fadeOut(duration: Theme.Duration.exit)
        }
    }

    /// A replacement scales in, and AppKit caches the shadow from its first, smaller frame.
    private func refreshShadowAfterEntrance(_ panel: NSPanel) {
        Task { [weak panel] in
            try? await Task.sleep(for: .seconds(Motion.duration(Theme.Duration.enter)))
            panel?.invalidateShadow()
        }
    }

    private func make(acceptsMouseEvents: Bool) -> HUDPanel {
        let panel = HUDPanel(acceptsMouseEvents: acceptsMouseEvents)
        self.panel = panel
        return panel
    }

    private func place(_ panel: NSPanel) {
        guard let visible = screen()?.visibleFrame else { return }
        let y: CGFloat
        switch anchor {
        case .edgeInset(let inset):
            y = visible.minY + inset
        case .heightFraction(let fraction):
            y = visible.minY + visible.height * fraction
        }
        panel.setFrameOrigin(NSPoint(x: visible.midX - panel.frame.width / 2, y: y))
    }
}

/// Delivers the first click to interactive HUD controls without activating the app.
private final class HUDHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
