import AppKit
import SwiftUI

@MainActor
final class ScratchpadCalcWindowController: NSObject, NSWindowDelegate {
    private static let frameAutosaveName = "ScratchpadCalc Window"
    private static let defaultSize = CGSize(width: 640, height: 480)

    private unowned let coordinator: ScratchpadCalcCoordinator
    private let activation: ActivationPolicy
    private var panel: ScratchpadCalcPanel?

    init(coordinator: ScratchpadCalcCoordinator, activation: ActivationPolicy) {
        self.coordinator = coordinator
        self.activation = activation
    }

    var isVisible: Bool { panel?.isVisible ?? false }

    func show() {
        activation.windowWillOpen()
        let panel = ensurePanel()
        panel.applyFloating(coordinator.isFloatingOnTop)
        panel.contentView?.layoutSubtreeIfNeeded()
        NSApp.activate(ignoringOtherApps: true)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        activation.windowDidOpen(panel)
        seatCloseButton(in: panel)
        panel.invalidateShadow()
    }

    func hide() {
        panel?.close()
    }

    func closeImmediately() {
        if let panel {
            panel.delegate = nil
            panel.orderOut(nil)
            panel.contentView = nil
            activation.windowDidClose(panel)
        }
        panel = nil
    }

    func applyFloatingLevel(_ floating: Bool) {
        panel?.applyFloating(floating)
    }

    func windowWillClose(_ notification: Notification) {
        if let panel {
            panel.delegate = nil
            panel.contentView = nil
            activation.windowDidClose(panel)
        }
        panel = nil
        coordinator.windowDidClose()
    }

    func windowDidResize(_ notification: Notification) {
        guard let panel else { return }
        seatCloseButton(in: panel)
    }

    private func ensurePanel() -> ScratchpadCalcPanel {
        if let panel { return panel }
        let rootView = ScratchpadCalcView(compact: false)
            .environment(coordinator)
        let hosting = NSHostingView(rootView: rootView)
        hosting.sizingOptions = []

        let panel = ScratchpadCalcPanel(
            content: hosting,
            size: Self.defaultSize,
            floating: coordinator.isFloatingOnTop
        )
        panel.delegate = self
        panel.setFrameAutosaveName(Self.frameAutosaveName)
        if panel.frame.origin == .zero {
            panel.center()
        }
        panel.onEscape = { [weak self] in self?.hide() }
        panel.onNewSheet = { [weak coordinator] in coordinator?.createNewSheet(openWindow: false) }
        panel.onCopyAll = { [weak coordinator] in coordinator?.copyAllWithResults() }
        panel.onToggleSidebar = { [weak coordinator] in coordinator?.toggleSidebar() }
        panel.onSelectSheetIndex = { [weak coordinator] index in coordinator?.selectSheet(at: index) }
        panel.onZoomDelta = { [weak coordinator] delta in coordinator?.adjustFontSize(delta: delta) }
        self.panel = panel
        return panel
    }

    private func seatCloseButton(in panel: ScratchpadCalcPanel) {
        guard let closeButton = panel.standardWindowButton(.closeButton),
            let superview = closeButton.superview
        else { return }
        let y = superview.bounds.height - 26 - closeButton.frame.height * 0.5
        closeButton.setFrameOrigin(NSPoint(x: 18, y: y))
    }
}
