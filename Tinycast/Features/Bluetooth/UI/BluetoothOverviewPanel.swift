import AppKit
import SwiftUI

/// Borderless Liquid Glass dropdown panel anchored beneath the Bluetooth menu bar status item.
@MainActor
final class BluetoothOverviewPanel: NSObject, NSWindowDelegate {
    private static let panelWidth: CGFloat = 340
    private static let maxHeight: CGFloat = 540
    private static let screenMargin: CGFloat = 8

    private var panel: OverviewPanel?
    private var globalClickMonitor: Any?
    private var localKeyMonitor: Any?
    private var onClose: (() -> Void)?

    var isVisible: Bool {
        panel?.isVisible ?? false
    }

    func toggle(relativeTo button: NSStatusBarButton, coordinator: BluetoothCoordinator, onClose: @escaping () -> Void) {
        if isVisible {
            close()
            return
        }
        show(relativeTo: button, coordinator: coordinator, onClose: onClose)
    }

    func show(relativeTo button: NSStatusBarButton, coordinator: BluetoothCoordinator, onClose: @escaping () -> Void) {
        close()
        self.onClose = onClose

        let rootView = BluetoothOverviewPopoverView(
            coordinator: coordinator,
            onDismiss: { [weak self] in self?.close() }
        ).motionScope()

        let host = NSHostingView(rootView: rootView)
        host.sizingOptions = []
        let fitting = host.fittingSize
        let height = min(max(fitting.height, 140), Self.maxHeight)
        let size = NSSize(width: Self.panelWidth, height: height)
        host.frame = NSRect(origin: .zero, size: size)

        let window = OverviewPanel(contentRect: NSRect(origin: .zero, size: size))
        window.delegate = self
        window.contentView = host
        position(window, relativeTo: button, size: size)
        window.invalidateShadow()

        self.panel = window
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        installDismissMonitors()
    }

    func close() {
        removeDismissMonitors()
        if let panel {
            panel.delegate = nil
            panel.orderOut(nil)
            panel.contentView = nil
            self.panel = nil
        }
        let callback = onClose
        onClose = nil
        callback?()
    }

    func windowDidResignKey(_ notification: Notification) {
        close()
    }

    private func position(_ window: NSPanel, relativeTo button: NSStatusBarButton, size: NSSize) {
        guard let buttonWindow = button.window else { return }
        let buttonRect = buttonWindow.convertToScreen(button.convert(button.bounds, to: nil))
        let screen = buttonWindow.screen ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)

        var originX = buttonRect.midX - size.width / 2
        originX = max(visible.minX + Self.screenMargin, min(originX, visible.maxX - size.width - Self.screenMargin))
        let originY = max(visible.minY + Self.screenMargin, buttonRect.minY - size.height - 6)
        window.setFrame(NSRect(origin: NSPoint(x: originX, y: originY), size: size), display: true)
    }

    private func installDismissMonitors() {
        globalClickMonitor = NSEvent.addGlobalMonitorForEvents(
            matching: [.leftMouseDown, .rightMouseDown]
        ) { [weak self] _ in
            Task { @MainActor in self?.close() }
        }
        localKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown]) { [weak self] event in
            if event.keyCode == 53 {
                Task { @MainActor in self?.close() }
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

private final class OverviewPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        level = .popUpMenu
        hidesOnDeactivate = false
        isFloatingPanel = true
        animationBehavior = Motion.isEnabled ? .utilityWindow : .none
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}
