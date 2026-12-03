import AppKit
import SwiftUI

@MainActor
final class WindowGesturePreviewController {
    private let model = WindowGesturePreviewModel()
    /// Kept briefly after a hide: a screen-sized glass host built per swipe costs the first frame.
    private var panels: [WindowGesturePreviewPanel] = []
    private var screenFrames: [CGRect] = []
    private var release: Task<Void, Never>?

    private(set) var isShowing = false

    private var allowsMotion: Bool {
        Motion.isEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func show(
        _ visual: WindowGesturePreviewVisual, animation: Animation = WindowGesturePreviewView.glide
    ) {
        model.glide = animation
        guard !isShowing else {
            withAnimation(allowsMotion ? animation : nil) {
                model.visual = visual
            }
            return
        }
        isShowing = true
        release?.cancel()
        preparePanels()
        model.visual = visual
        for panel in panels {
            // A panel still fading out from the last gesture comes straight back.
            if panel.isVisible {
                panel.cancelFade()
            } else if allowsMotion {
                panel.fadeIn(duration: Theme.Duration.roomCardEnter) { panel.orderFrontRegardless() }
            } else {
                panel.orderFrontRegardless()
            }
        }
    }

    func hide() {
        guard isShowing else {
            model.visual = nil
            return
        }
        isShowing = false
        scheduleRelease()
        guard allowsMotion else {
            panels.forEach { $0.orderOut(nil) }
            model.visual = nil
            return
        }
        for panel in panels {
            panel.fadeOut(duration: Theme.Duration.exit) { [weak self] in
                guard let self, !self.isShowing else { return }
                self.model.visual = nil
            }
        }
    }

    func tearDown() {
        isShowing = false
        release?.cancel()
        panels.forEach { $0.orderOut(nil) }
        panels = []
        screenFrames = []
        model.visual = nil
    }

    private func scheduleRelease() {
        release?.cancel()
        release = Task { [weak self] in
            try? await Task.sleep(for: Self.linger)
            guard !Task.isCancelled, let self, !self.isShowing else { return }
            self.tearDown()
        }
    }

    /// Long enough to span a run of swipes, short enough that idle memory stays at baseline.
    private static let linger = Duration.seconds(2)

    private func preparePanels() {
        let screens = NSScreen.screens
        let frames = screens.map(\.frame)
        guard frames != screenFrames else { return }
        panels.forEach { $0.orderOut(nil) }
        screenFrames = frames
        let geometry = AXGeometry(screens: screens)
        panels = screens.map { screen in
            let axFrame = geometry.flip(screen.frame)
            let host = NSHostingView(
                rootView: WindowGesturePreviewView(
                    model: model,
                    origin: axFrame.origin,
                    size: axFrame.size
                )
                .motionScope()
            )
            host.sizingOptions = []
            let panel = WindowGesturePreviewPanel()
            panel.contentView = host
            panel.setFrame(screen.frame, display: false)
            return panel
        }
    }
}

private final class WindowGesturePreviewPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .paletteDropGuide
        ignoresMouseEvents = true
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}
