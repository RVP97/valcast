// Adapted from Rooms (MIT): https://github.com/saragordic/rooms/blob/main/LICENSE
import AppKit
import SwiftUI

/// One window-to-be in the preview. The same window keeps the same id, so its card can glide.
struct RoomPreviewCard: Identifiable, Equatable {
    let id: String
    /// AX coordinates, the space the plan resolves in.
    var frame: CGRect
    var appName: String
    var title: String
    var appURL: URL?
}

/// What every display's preview panel draws: the cards back to front, and the palette to avoid.
@MainActor
@Observable
final class RoomPreviewModel {
    var cards: [RoomPreviewCard] = []
    /// The palette's frame in AX space, which a card's icon stays out from under.
    var avoiding: CGRect?
}

/// Owns the preview's panels: one click-through panel per display, just under the palette.
@MainActor
final class RoomPreviewController {
    private let model = RoomPreviewModel()
    private var panels: [RoomPreviewPanel] = []
    private var screenFrames: [CGRect] = []

    private(set) var roomID: UUID?
    private(set) var isShowing = false

    private var allowsMotion: Bool {
        Motion.isEnabled && !NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
    }

    /// `cards` back to front; `avoiding` is the palette's frame in screen coordinates.
    func show(_ cards: [RoomPreviewCard], roomID: UUID? = nil, avoiding: CGRect?) {
        self.roomID = roomID
        let screens = NSScreen.screens
        let geometry = AXGeometry(screens: screens)
        model.avoiding = avoiding.map(geometry.flip)
        guard isShowing else {
            isShowing = true
            preparePanels(screens: screens, geometry: geometry)
            model.cards = cards
            open()
            return
        }
        withAnimation(allowsMotion ? Theme.RoomMotion.glide : nil) { model.cards = cards }
    }

    func bindPickerPreview(to roomID: UUID) {
        if isShowing, self.roomID == nil { self.roomID = roomID }
    }

    /// `settling` is the hold after ↵: the windows move in under the preview, then it fades.
    func hide(settling: Bool = false) {
        roomID = nil
        guard isShowing else { return }
        isShowing = false
        guard allowsMotion else { return release() }
        let duration = settling ? Theme.Duration.roomSettle : Theme.Duration.exit
        for panel in panels {
            panel.fadeOut(duration: duration) { [weak self] in
                // A show that began during the fade owns the cards now.
                guard let self, !self.isShowing else { return }
                self.release()
            }
        }
    }

    /// Screen-sized buffered panels are costly to hold, so memory returns to baseline on hide.
    private func release() {
        panels.forEach { $0.orderOut(nil) }
        panels = []
        screenFrames = []
        model.cards = []
    }

    private func preparePanels(screens: [NSScreen], geometry: AXGeometry) {
        let frames = screens.map(\.frame)
        guard frames != screenFrames else { return }
        panels.forEach { $0.orderOut(nil) }
        screenFrames = frames
        panels = screens.map { screen in
            let frame = geometry.flip(screen.frame)
            let host = NSHostingView(
                rootView: RoomPreviewView(model: model, origin: frame.origin, size: frame.size)
                    .motionScope())
            // The controller owns the frame; without this the hosting view would size the window.
            host.sizingOptions = []
            let panel = RoomPreviewPanel()
            panel.contentView = host
            panel.setFrame(screen.frame, display: false)
            return panel
        }
    }

    private func open() {
        for panel in panels {
            // Still fading out from the last preview, so bring it back rather than restart.
            if panel.isVisible {
                panel.cancelFade()
            } else if allowsMotion {
                panel.fadeIn(duration: Theme.Duration.roomCardEnter) { panel.orderFrontRegardless() }
            } else {
                panel.orderFrontRegardless()
            }
        }
    }
}

/// Borderless, click-through, never key: the preview is a readout drawn under the palette.
private final class RoomPreviewPanel: NSPanel {
    init() {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered, defer: false)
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
