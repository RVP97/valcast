import AppKit
import SwiftUI

/// Floating non-activating corner pill shown while the microphone is muted; click to unmute.
@MainActor
final class MicMutedBadgeController {
    private static let edgeInset: CGFloat = 18

    private var panel: HUDPanel?
    private var currentCorner: AudioBadgeCorner = .topRight
    private let onUnmute: () -> Void

    init(onUnmute: @escaping () -> Void) {
        self.onUnmute = onUnmute
    }

    isolated deinit {
        hide(immediate: true)
    }

    func update(visible: Bool, corner: AudioBadgeCorner, micName: String?, metrics: InterfaceMetrics) {
        currentCorner = corner
        guard visible else {
            hide(immediate: false)
            return
        }
        let panel = panel ?? makePanel()
        let view = MicMutedBadgeView(micName: micName, onUnmute: onUnmute)
            .environment(\.metrics, metrics)
            .motionScope()
        let host = NSHostingView(rootView: view)
        let size = host.fittingSize
        host.setFrameSize(size)
        panel.setContentSize(size)
        panel.contentView = host
        place(panel, corner: corner)

        if panel.isVisible {
            panel.cancelFade()
        } else {
            panel.fadeIn(duration: Theme.Duration.enter) { panel.orderFrontRegardless() }
        }
    }

    func hide(immediate: Bool) {
        guard let panel else { return }
        if immediate {
            panel.orderOut(nil)
            self.panel = nil
        } else if panel.isVisible {
            panel.fadeOut(duration: Theme.Duration.exit)
        }
    }

    private func makePanel() -> HUDPanel {
        let panel = HUDPanel(acceptsMouseEvents: true)
        panel.level = .floating
        self.panel = panel
        return panel
    }

    private func place(_ panel: NSPanel, corner: AudioBadgeCorner) {
        guard let visible = (NSScreen.main ?? NSScreen.screens.first)?.visibleFrame else { return }
        let x: CGFloat
        let y: CGFloat
        switch corner {
        case .topRight:
            x = visible.maxX - panel.frame.width - Self.edgeInset
            y = visible.maxY - panel.frame.height - Self.edgeInset
        case .topLeft:
            x = visible.minX + Self.edgeInset
            y = visible.maxY - panel.frame.height - Self.edgeInset
        case .bottomRight:
            x = visible.maxX - panel.frame.width - Self.edgeInset
            y = visible.minY + Self.edgeInset
        case .bottomLeft:
            x = visible.minX + Self.edgeInset
            y = visible.minY + Self.edgeInset
        }
        panel.setFrameOrigin(NSPoint(x: x, y: y))
    }
}

private struct MicMutedBadgeView: View {
    let micName: String?
    let onUnmute: () -> Void
    @State private var hovered = false
    @Environment(\.metrics) private var metrics

    private var helpText: String {
        if let micName {
            return String(localized: "Click to unmute \(micName)")
        }
        return String(localized: "Click to unmute microphone")
    }

    private var pillContent: some View {
        HStack(spacing: metrics.spacing.sm) {
            Image(systemName: "mic.slash.fill")
                .font(.system(size: 13, weight: .semibold))
                .foregroundStyle(Color.red)
            Text("Mic Muted")
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.primary)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 7)
        .fixedSize()
        .background {
            Capsule().fill(Color.red.opacity(hovered ? 0.18 : 0.10))
        }
        .background(hovered ? Theme.Colors.controlHover : Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(Capsule())
        .overlay {
            Capsule().strokeBorder(
                Color.red.opacity(hovered ? 0.55 : 0.35),
                lineWidth: Theme.Size.hairline)
        }
    }

    var body: some View {
        Button(action: onUnmute) {
            pillContent
        }
        .buttonStyle(.plain)
        .onHover { isHovered in
            withAnimation(.easeOut(duration: Theme.Duration.hover)) {
                hovered = isHovered
            }
        }
        .help(helpText)
        .accessibilityLabel(String(localized: "Microphone Muted, click to unmute"))
    }
}
