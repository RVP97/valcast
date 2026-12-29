import AppKit
import SwiftUI

@MainActor
final class SelectionBarPanelController {
    private var panel: NSPanel?
    private var autoHideTask: Task<Void, Never>?
    private var dismissMonitors: [Any] = []

    var isVisible: Bool { panel?.isVisible == true }

    func contains(screenPoint: NSPoint) -> Bool {
        panel?.frame.contains(screenPoint) == true
    }

    func show(
        context: SelectionBarContext,
        near screenPoint: NSPoint,
        metrics: InterfaceMetrics,
        onAction: @escaping (SelectionBarAction) -> Void
    ) {
        dismiss()
        let content = SelectionBarView(actions: context.actions) { [weak self] action in
            self?.dismiss()
            onAction(action)
        }
        .environment(\.metrics, metrics)

        let hosting = NSHostingView(rootView: content)
        let fitting = hosting.fittingSize
        let size = NSSize(width: max(120, fitting.width), height: max(34, fitting.height))

        let screen = NSScreen.screens.first { $0.frame.contains(screenPoint) } ?? NSScreen.main
        let bounds = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        var originX = screenPoint.x - size.width / 2
        var originY = screenPoint.y + 18
        if originY + size.height > bounds.maxY - 8 {
            originY = screenPoint.y - size.height - 18
        }
        originX = min(max(bounds.minX + 8, originX), bounds.maxX - size.width - 8)
        originY = min(max(bounds.minY + 8, originY), bounds.maxY - size.height - 8)

        let panel = SelectionBarPanel(
            contentRect: NSRect(origin: NSPoint(x: originX, y: originY), size: size),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.contentView = hosting

        self.panel = panel
        panel.orderFrontRegardless()
        installDismissMonitors()

        autoHideTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(6))
            guard !Task.isCancelled else { return }
            self?.dismiss()
        }
    }

    func dismiss() {
        for token in dismissMonitors { NSEvent.removeMonitor(token) }
        dismissMonitors.removeAll()
        autoHideTask?.cancel()
        autoHideTask = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
    }

    private func installDismissMonitors() {
        for mask in [NSEvent.EventTypeMask.keyDown, .scrollWheel] {
            if let token = NSEvent.addGlobalMonitorForEvents(matching: mask, handler: {
                [weak self] _ in
                Task { @MainActor [weak self] in self?.dismiss() }
            }) {
                dismissMonitors.append(token)
            }
        }
    }
}

private final class SelectionBarPanel: NSPanel {
    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
}

private struct SelectionBarView: View {
    @Environment(\.metrics) private var metrics
    let actions: [SelectionBarAction]
    let onAction: (SelectionBarAction) -> Void

    var body: some View {
        HStack(spacing: 2) {
            ForEach(actions) { action in
                SelectionBarButton(action: action, onTap: { onAction(action) })
            }
        }
        .padding(.horizontal, 6)
        .padding(.vertical, 4)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
    }
}

private struct SelectionBarButton: View {
    @Environment(\.metrics) private var metrics
    let action: SelectionBarAction
    let onTap: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: onTap) {
            HStack(spacing: 4) {
                Image(systemName: action.systemImage)
                    .font(.system(size: 12, weight: .medium))
                Text(action.title)
                    .font(metrics.typography.keyCap.weight(.medium))
            }
            .foregroundStyle(.primary)
            .padding(.horizontal, 8)
            .padding(.vertical, 5)
            .background(hovered ? Theme.Colors.selection : Color.clear, in: Capsule())
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .help(action.title)
    }
}
