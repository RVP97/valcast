import AppKit
import SwiftUI

/// Click-through ripple ring drawn at the cursor when mouse click visualization is enabled.
@MainActor
final class MouseClickRingController {
    private static let panelSide: CGFloat = 88
    private static let rippleDuration: Double = 0.36

    private var panel: NSPanel?
    private var hostingView: NSHostingView<AnyView>?
    private var dismissTask: Task<Void, Never>?
    private var generation = 0

    isolated deinit {
        teardown()
    }

    func showClick(
        at screenPoint: CGPoint,
        button: KeystrokeMouseButton,
        clickCount: Int,
        modifiers: KeystrokeModifiers
    ) {
        dismissTask?.cancel()
        generation += 1
        let currentGeneration = generation

        let panel = ensurePanel()
        let frame = CGRect(
            x: round(screenPoint.x - Self.panelSide / 2),
            y: round(screenPoint.y - Self.panelSide / 2),
            width: Self.panelSide,
            height: Self.panelSide)
        panel.setFrame(frame, display: false)

        let view = MouseClickRingView(
            id: currentGeneration,
            button: button,
            isDoubleClick: clickCount >= 2,
            hasModifiers: !modifiers.isEmpty)
        let root = AnyView(view.motionScope())

        if let hostingView {
            hostingView.rootView = root
        } else {
            let host = NSHostingView(rootView: root)
            host.sizingOptions = []
            panel.contentView = host
            hostingView = host
        }

        panel.orderFrontRegardless()
        dismissTask = Task { [weak self] in
            let milliseconds = Int(Self.rippleDuration * 1000) + 40
            do { try await Task.sleep(for: .milliseconds(milliseconds)) } catch { return }
            guard let self, self.generation == currentGeneration else { return }
            self.panel?.orderOut(nil)
        }
    }

    func teardown() {
        dismissTask?.cancel()
        dismissTask = nil
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
        hostingView = nil
    }

    private func ensurePanel() -> NSPanel {
        if let panel { return panel }
        let created = NSPanel(
            contentRect: CGRect(origin: .zero, size: CGSize(width: Self.panelSide, height: Self.panelSide)),
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        created.isOpaque = false
        created.backgroundColor = .clear
        created.hasShadow = false
        created.level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        created.ignoresMouseEvents = true
        created.hidesOnDeactivate = false
        created.animationBehavior = .none
        created.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        created.isReleasedWhenClosed = false
        panel = created
        return created
    }
}

private struct MouseClickRingView: View {
    let id: Int
    let button: KeystrokeMouseButton
    let isDoubleClick: Bool
    let hasModifiers: Bool

    @State private var expanded = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var grows: Bool { expanded && !reduceMotion }

    private var ringColor: Color {
        switch button {
        case .right: return .orange
        case .other: return .purple
        case .left: return hasModifiers ? .indigo : .accentColor
        }
    }

    var body: some View {
        ZStack {
            Circle()
                .fill(ringColor.opacity(expanded ? 0 : 0.22))
                .frame(width: 62, height: 62)
                .scaleEffect(grows ? 1 : 0.26)

            Circle()
                .strokeBorder(ringColor.opacity(expanded ? 0 : 0.9), lineWidth: grows ? 1.5 : 10)
                .frame(width: 72, height: 72)
                .scaleEffect(grows ? 1 : 0.25)

            if isDoubleClick {
                Circle()
                    .strokeBorder(ringColor.opacity(expanded ? 0 : 0.7), lineWidth: grows ? 2 : 10)
                    .frame(width: 50, height: 50)
                    .scaleEffect(grows ? 1 : 0.2)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .onAppear {
            // With animations off the ring holds at rest; jumping to expanded would show nothing.
            guard Motion.isEnabled else { return }
            withAnimation(.easeOut(duration: 0.34)) {
                expanded = true
            }
        }
        .id(id)
    }
}
