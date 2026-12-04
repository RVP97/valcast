import AppKit
import SwiftUI

private final class KeyboardCleanOverlayPanel: NSPanel, AnimatedPanel {
    init(content: NSView) {
        super.init(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        contentView = content
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)) + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        followMotion()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

/// Manages one or more centered Liquid Glass cleaning lock cards and reports safe click rects.
@MainActor
final class KeyboardCleanOverlayController {
    let displayState = KeyboardCleanDisplayState()

    private struct HostedPanel {
        let id: UUID
        let panel: KeyboardCleanOverlayPanel
        var localControlsRect: CGRect?
    }

    private var panels: [HostedPanel] = []
    private var blackoutWindows: [NSWindow] = []
    private var activePlacement: KeyboardCleanOverlayPlacement = .primaryDisplay
    private var screenChangeToken: NotificationToken?
    private var onAllowedRectsChanged: (([KeyboardCleanRect]) -> Void)?

    func show(
        placement: KeyboardCleanOverlayPlacement,
        onUnlock: @escaping () -> Void,
        onExtend: @escaping () -> Void,
        onAllowedRectsChanged: @escaping ([KeyboardCleanRect]) -> Void
    ) -> [KeyboardCleanRect] {
        close()
        self.onAllowedRectsChanged = onAllowedRectsChanged
        self.activePlacement = placement
        displayState.isBlackout = false

        let screens = targetScreens(for: placement)
        for screen in screens {
            let panelID = UUID()
            let rootView = KeyboardCleanOverlayView(
                state: displayState,
                onUnlock: onUnlock,
                onExtend: onExtend,
                onToggleBlackout: { [weak self] in self?.toggleBlackout() },
                onControlsFrameChange: { [weak self] rect in
                    self?.updateControlsRect(rect, for: panelID)
                }
            )
            .motionScope()

            let hosting = NSHostingView(rootView: rootView)
            let fitting = hosting.fittingSize
            let panel = KeyboardCleanOverlayPanel(content: hosting)
            let frame = centeredFrame(size: fitting, on: screen)
            panel.setFrame(frame, display: true)
            panel.orderFrontRegardless()
            panels.append(HostedPanel(id: panelID, panel: panel, localControlsRect: nil))
        }

        let center = NotificationCenter.default
        let token = center.addObserver(
            forName: NSApplication.didChangeScreenParametersNotification,
            object: nil,
            queue: .main
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                self?.recenterPanels()
            }
        }
        screenChangeToken = NotificationToken(token, center: center)
        return currentAllowedPointerRects()
    }

    func close() {
        screenChangeToken = nil
        onAllowedRectsChanged = nil
        for hosted in panels {
            hosted.panel.orderOut(nil)
            hosted.panel.close()
        }
        panels.removeAll()
        removeBlackoutWindows()
        displayState.isBlackout = false
    }

    private func toggleBlackout() {
        displayState.isBlackout.toggle()
        if displayState.isBlackout {
            showBlackoutWindows()
        } else {
            removeBlackoutWindows()
        }
    }

    private func showBlackoutWindows() {
        removeBlackoutWindows()
        for screen in targetScreens(for: activePlacement) {
            let win = NSWindow(
                contentRect: screen.frame,
                styleMask: [.borderless],
                backing: .buffered,
                defer: false)
            win.backgroundColor = .black
            win.isOpaque = true
            win.hasShadow = false
            win.ignoresMouseEvents = true
            win.level = NSWindow.Level(rawValue: Int(CGWindowLevelForKey(.statusWindow)))
            win.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary]
            win.isReleasedWhenClosed = false
            win.orderFrontRegardless()
            blackoutWindows.append(win)
        }
        for hosted in panels {
            hosted.panel.orderFrontRegardless()
        }
    }

    private func removeBlackoutWindows() {
        for win in blackoutWindows {
            win.orderOut(nil)
            win.close()
        }
        blackoutWindows.removeAll()
    }

    func currentAllowedPointerRects() -> [KeyboardCleanRect] {
        guard let primaryHeight = primaryScreenHeight() else { return [] }
        return panels.map { hosted in
            let windowFrame = hosted.panel.frame
            let appKitRect: NSRect
            if let local = hosted.localControlsRect, !local.isEmpty {
                // SwiftUI card space is top-left y-down; flip inside the window to AppKit y-up.
                let flippedY = windowFrame.height - local.maxY
                appKitRect = NSRect(
                    x: windowFrame.minX + local.minX - 6,
                    y: windowFrame.minY + flippedY - 6,
                    width: local.width + 12,
                    height: local.height + 12
                )
            } else {
                appKitRect = windowFrame
            }
            return KeyboardCleanRect.fromAppKit(
                x: appKitRect.minX,
                y: appKitRect.minY,
                width: appKitRect.width,
                height: appKitRect.height,
                primaryScreenHeight: primaryHeight
            )
        }
    }

    private func updateControlsRect(_ rect: CGRect, for panelID: UUID) {
        guard let index = panels.firstIndex(where: { $0.id == panelID }) else { return }
        guard panels[index].localControlsRect != rect else { return }
        panels[index].localControlsRect = rect
        onAllowedRectsChanged?(currentAllowedPointerRects())
    }

    private func recenterPanels() {
        for hosted in panels {
            let screen = hosted.panel.screen ?? NSScreen.main ?? NSScreen.screens.first
            guard let screen else { continue }
            let size = hosted.panel.contentView?.fittingSize ?? hosted.panel.frame.size
            hosted.panel.setFrame(centeredFrame(size: size, on: screen), display: true)
        }
        onAllowedRectsChanged?(currentAllowedPointerRects())
    }

    private func targetScreens(for placement: KeyboardCleanOverlayPlacement) -> [NSScreen] {
        switch placement {
        case .primaryDisplay:
            if let primary = NSScreen.screens.first ?? NSScreen.main {
                return [primary]
            }
            return []
        case .allDisplays:
            return NSScreen.screens
        }
    }

    private func centeredFrame(size: NSSize, on screen: NSScreen) -> NSRect {
        let visible = screen.visibleFrame
        return NSRect(
            x: round(visible.midX - size.width / 2),
            y: round(visible.midY - size.height / 2),
            width: size.width,
            height: size.height
        )
    }

    private func primaryScreenHeight() -> Double? {
        (NSScreen.screens.first ?? NSScreen.main).map { Double($0.frame.height) }
    }
}
