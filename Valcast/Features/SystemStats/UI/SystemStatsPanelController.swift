import AppKit
import SwiftUI

/// Borderless non-activating floating panel displaying System Stats below the menu bar.
@MainActor
final class SystemStatsPanelController {
    private static let maxPanelHeight: CGFloat = 780
    private static let screenMargin: CGFloat = 10

    var onClose: (() -> Void)?

    private var panel: NSPanel?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var isPresented = false

    /// False once a hide starts, so a click during the fade-out reopens the panel.
    var isVisible: Bool { isPresented && (panel?.isVisible ?? false) }

    isolated deinit {
        tearDown()
    }

    func show(content: some View, anchorButton: NSStatusBarButton?) {
        let panel = ensurePanel()
        let root = content.motionScope()
        let hosting = NSHostingView(rootView: root)
        hosting.sizingOptions = []

        let screen = anchorButton?.window?.screen ?? cursorScreen() ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1280, height: 800)
        // Not `fittingSize`: a ScrollView reports almost no height, so the panel came out a sliver.
        let height = min(Self.maxPanelHeight, visible.height - 2 * Self.screenMargin)
        let size = CGSize(width: SystemStatsPanelView.width, height: height)
        let frame = targetFrame(size: size, anchorButton: anchorButton, visible: visible)

        panel.contentView = hosting
        panel.setFrame(frame, display: true)
        panel.invalidateShadow()
        panel.ignoresMouseEvents = false
        isPresented = true
        // A panel still on screen is mid-fade-out, so bring it back rather than start another.
        if panel.isVisible {
            panel.cancelFade()
        } else {
            panel.fadeIn(duration: Theme.Duration.enter) { panel.orderFrontRegardless() }
        }
        installDismissMonitors(anchorWindow: anchorButton?.window)
    }

    func hide() {
        removeDismissMonitors()
        guard let panel else { return }
        let wasVisible = isVisible
        isPresented = false
        panel.ignoresMouseEvents = true
        panel.fadeOut(duration: Theme.Duration.exit) { [weak self, weak panel] in
            guard self?.isPresented == false else { return }
            panel?.contentView = nil
        }
        if wasVisible { onClose?() }
    }

    func tearDown() {
        isPresented = false
        removeDismissMonitors()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel?.close()
        panel = nil
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let created = NSPanel(
            contentRect: .zero,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: true)
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = true
        created.level = .popUpMenu
        created.hidesOnDeactivate = false
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel = created
        return created
    }

    private func targetFrame(
        size: CGSize,
        anchorButton: NSStatusBarButton?,
        visible: NSRect
    ) -> NSRect {
        let topY = visible.maxY - 6
        let originX: CGFloat
        if let button = anchorButton, let buttonWindow = button.window {
            let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
            originX = buttonRect.midX - size.width / 2
        } else {
            originX = visible.maxX - size.width - Self.screenMargin
        }
        let clampedX = min(
            max(originX, visible.minX + Self.screenMargin),
            visible.maxX - size.width - Self.screenMargin)
        let clampedY = max(visible.minY + Self.screenMargin, topY - size.height)
        return NSRect(x: round(clampedX), y: round(clampedY), width: size.width, height: size.height)
    }

    private func cursorScreen() -> NSScreen? {
        let location = NSEvent.mouseLocation
        return NSScreen.screens.first { $0.frame.contains(location) }
    }

    private func installDismissMonitors(anchorWindow: NSWindow?) {
        removeDismissMonitors()
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor [weak self] in
                guard let self, let panel = self.panel, panel.isVisible else { return }
                let point = NSEvent.mouseLocation
                if panel.frame.contains(point) { return }
                if let anchorWindow, anchorWindow.frame.contains(point) { return }
                self.hide()
            }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor [weak self] in self?.hide() }
                return nil
            }
            return event
        }
    }

    private func removeDismissMonitors() {
        if let monitor = globalClickMonitor {
            NSEvent.removeMonitor(monitor)
            globalClickMonitor = nil
        }
        if let monitor = localKeyMonitor {
            NSEvent.removeMonitor(monitor)
            localKeyMonitor = nil
        }
    }
}
