import AppKit
import SwiftUI

@MainActor
final class WindowGesturePreviewController {
    struct Telemetry: Equatable {
        enum PinchDirection: Equatable {
            case none
            case inward
            case outward
        }

        var sourceRect: CGRect?
        var direction: WindowGestureDirection?
        var progress: Double = 0
        var isStrong = false
        var showsProgressRing = false
        var pinchDirection: PinchDirection = .none
    }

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
        _ visual: WindowGesturePreviewVisual,
        telemetry: Telemetry = Telemetry(),
        animation: Animation = WindowGesturePreviewView.glide
    ) {
        model.glide = animation
        model.telemetry = telemetry
        model.isCommitted = false

        guard !isShowing else {
            withAnimation(allowsMotion ? animation : nil) {
                model.visual = visual
                model.isPresented = true
            }
            return
        }

        isShowing = true
        release?.cancel()
        preparePanels()

        // Seed geometry previews from the window's current frame so the glass morphs out of it.
        if allowsMotion, case .frame(_, let title, let symbol) = visual,
            let source = telemetry.sourceRect, source.width >= 64, source.height >= 64
        {
            model.isPresented = false
            model.visual = .frame(rect: source, title: title, symbol: symbol)
            orderPanelsInImmediately()
            Task { @MainActor [weak self] in
                guard let self, self.isShowing else { return }
                withAnimation(animation) {
                    self.model.visual = visual
                    self.model.isPresented = true
                }
            }
        } else {
            model.visual = visual
            model.isPresented = !allowsMotion
            orderPanelsInImmediately()
            if allowsMotion {
                Task { @MainActor [weak self] in
                    guard let self, self.isShowing else { return }
                    withAnimation(animation) {
                        self.model.isPresented = true
                    }
                }
            }
        }
    }

    func hide(committed: Bool = false) {
        guard isShowing else {
            model.visual = nil
            model.isPresented = false
            model.isCommitted = false
            return
        }
        isShowing = false
        scheduleRelease()
        guard allowsMotion else {
            panels.forEach { $0.orderOut(nil) }
            model.visual = nil
            model.isPresented = false
            model.isCommitted = false
            return
        }
        if committed {
            withAnimation(.easeOut(duration: 0.08)) {
                model.isCommitted = true
            }
        }
        let duration: TimeInterval = committed ? 0.11 : 0.13
        for panel in panels {
            panel.fadeOut(duration: duration) { [weak self] in
                guard let self, !self.isShowing else { return }
                self.model.visual = nil
                self.model.isPresented = false
                self.model.isCommitted = false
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
        model.isPresented = false
        model.isCommitted = false
    }

    private func orderPanelsInImmediately() {
        for panel in panels {
            if panel.isVisible {
                panel.cancelFade()
            } else {
                panel.alphaValue = 1
                panel.orderFrontRegardless()
            }
        }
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
            host.safeAreaRegions = []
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
