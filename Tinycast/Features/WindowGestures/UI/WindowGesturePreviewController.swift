import AppKit
import SwiftUI

@MainActor
final class WindowGesturePreviewController {
    private let model = WindowGesturePreviewModel()
    private var panels: [WindowGesturePreviewPanel] = []

    var isShowing: Bool { !panels.isEmpty }

    private var allowsMotion: Bool {
        Motion.isEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    func show(_ visual: WindowGesturePreviewVisual) {
        if !isShowing {
            model.visual = visual
            openPanels()
            return
        }
        let animation: Animation? = allowsMotion ? .spring(duration: 0.24, bounce: 0.14) : nil
        withAnimation(animation) {
            model.visual = visual
        }
    }

    func hide() {
        guard isShowing else {
            model.visual = nil
            return
        }
        let closing = panels
        panels = []
        guard allowsMotion else {
            closing.forEach { $0.orderOut(nil) }
            model.visual = nil
            return
        }
        for panel in closing {
            panel.fadeOut(duration: Theme.Duration.exit) { [weak self] in
                guard let self, !self.isShowing else { return }
                self.model.visual = nil
            }
        }
    }

    func tearDown() {
        let closing = panels
        panels = []
        closing.forEach { $0.orderOut(nil) }
        model.visual = nil
    }

    private func openPanels() {
        let screens = NSScreen.screens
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

        for panel in panels {
            if !allowsMotion {
                panel.orderFrontRegardless()
            } else {
                panel.fadeIn(duration: Theme.Duration.roomCardEnter) {
                    panel.orderFrontRegardless()
                }
            }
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
