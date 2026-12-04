import AppKit
import SwiftUI

/// Native unified-titlebar window hosting the offline Toolbox suite.
@MainActor
final class ToolboxWindowController: NSObject, NSWindowDelegate {
    let window: NSWindow
    private let onClose: () -> Void

    init(coordinator: ToolboxCoordinator, metrics: InterfaceMetrics, onClose: @escaping () -> Void) {
        self.onClose = onClose
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let width: CGFloat = min(1020, screen.width - 80)
        let height: CGFloat = min(680, screen.height - 80)
        let origin = CGPoint(x: screen.midX - width / 2, y: screen.midY - height / 2)

        window = NSWindow(
            contentRect: NSRect(origin: origin, size: CGSize(width: width, height: height)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = String(localized: "Toolbox")
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.minSize = NSSize(width: 780, height: 520)
        window.isReleasedWhenClosed = false
        super.init()
        window.delegate = self

        let root = ToolboxView(coordinator: coordinator)
            .environment(\.metrics, metrics)
            .motionScope()
        window.contentView = NSHostingView(rootView: root)
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        onClose()
    }
}
