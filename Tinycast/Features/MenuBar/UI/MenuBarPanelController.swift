import AppKit
import SwiftUI

/// Floating non-activating panel below the menu bar showing captured hidden items (Ice Bar style).
@MainActor
final class MenuBarPanelController {
    struct Entry: Identifiable {
        let item: MenuBarItem
        let image: CGImage?
        let fallbackIcon: NSImage?
        let fallbackSymbol: String

        var id: String { item.id }
    }

    var onActivate: ((_ item: MenuBarItem, _ rightClick: Bool) -> Void)?
    var onHoverChanged: ((_ hovered: Bool) -> Void)?

    private var panel: NSPanel?
    private var entries: [Entry] = []

    var isVisible: Bool { panel?.isVisible ?? false }

    var windowID: CGWindowID? {
        guard let number = panel?.windowNumber, number > 0 else { return nil }
        return CGWindowID(number)
    }

    var frame: CGRect? {
        guard let panel, panel.isVisible else { return nil }
        return panel.frame
    }

    func show(
        items: [MenuBarItem],
        images: [MenuBarItem.ID: CGImage],
        toggleFrame: CGRect?,
        screen: NSScreen
    ) {
        entries = items.map { item in
            Entry(
                item: item,
                image: images[item.id],
                fallbackIcon: MenuBarItemScanner.icon(for: item),
                fallbackSymbol: MenuBarItemScanner.fallbackSymbol(for: item))
        }

        let panel = ensurePanel()
        let content = MenuBarPanelContentView(
            entries: entries,
            onActivate: { [weak self] item, rightClick in
                self?.onActivate?(item, rightClick)
            },
            onHoverChanged: { [weak self] hovered in
                self?.onHoverChanged?(hovered)
            })
            .motionScope()

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        let fitting = hosting.fittingSize
        let size = CGSize(width: max(fitting.width, 84), height: max(fitting.height, 40))
        let targetFrame = MenuBarPanelPlacement.frame(
            contentSize: size,
            toggleFrame: toggleFrame,
            screenVisibleFrame: screen.visibleFrame)

        panel.contentView = hosting
        panel.setFrame(targetFrame, display: true)
        panel.invalidateShadow()
        panel.orderFrontRegardless()
    }

    /// Drops every captured CGImage and orders out the panel so memory returns immediately to baseline.
    func hide() {
        entries = []
        guard let panel else { return }
        panel.orderOut(nil)
        panel.contentView = nil
        onHoverChanged?(false)
    }

    func tearDown() {
        hide()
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
}

private struct MenuBarPanelContentView: View {
    let entries: [MenuBarPanelController.Entry]
    let onActivate: (MenuBarItem, Bool) -> Void
    let onHoverChanged: (Bool) -> Void

    var body: some View {
        Group {
            if entries.isEmpty {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "menubar.rectangle")
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Text("⌘-drag icons left of the divider to hide them")
                        .font(Theme.Typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
                .padding(.horizontal, Theme.Spacing.xl)
                .padding(.vertical, Theme.Spacing.md)
            } else {
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(entries) { entry in
                        MenuBarPanelItemButton(entry: entry, onActivate: onActivate)
                    }
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
            }
        }
        .fixedSize()
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous))
        .overlay {
            RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
                .strokeBorder(Theme.Colors.border, lineWidth: Theme.Size.hairline)
        }
        .onHover(perform: onHoverChanged)
    }
}

private struct MenuBarPanelItemButton: View {
    let entry: MenuBarPanelController.Entry
    let onActivate: (MenuBarItem, Bool) -> Void
    @State private var hovered = false

    private var slotWidth: CGFloat {
        if let image = entry.image, image.height > 0 {
            let ratio = CGFloat(image.width) / CGFloat(image.height)
            return min(max(round(22 * ratio), 26), 120)
        }
        return 28
    }

    var body: some View {
        ZStack {
            if let cgImage = entry.image {
                Image(decorative: cgImage, scale: NSScreen.main?.backingScaleFactor ?? 2)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: 22)
            } else if let icon = entry.fallbackIcon {
                Image(nsImage: icon)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(width: 18, height: 18)
            } else {
                Image(systemName: entry.fallbackSymbol)
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
        }
        .frame(width: slotWidth, height: 28)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.menuRow, style: .continuous)
                .fill(hovered ? Theme.Colors.rowHover : .clear)
        )
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .overlay {
            MenuBarPanelClickOverlay(
                onLeftClick: { onActivate(entry.item, false) },
                onRightClick: { onActivate(entry.item, true) })
        }
        .tooltip(entry.item.displayName, edge: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.item.displayName)
        .accessibilityAddTraits(.isButton)
    }
}

/// Captures both left and right clicks inside the non-activating floating panel.
private struct MenuBarPanelClickOverlay: NSViewRepresentable {
    let onLeftClick: () -> Void
    let onRightClick: () -> Void

    func makeNSView(context: Context) -> ClickCaptureView {
        let view = ClickCaptureView()
        view.onLeftClick = onLeftClick
        view.onRightClick = onRightClick
        return view
    }

    func updateNSView(_ nsView: ClickCaptureView, context: Context) {
        nsView.onLeftClick = onLeftClick
        nsView.onRightClick = onRightClick
    }

    final class ClickCaptureView: NSView {
        var onLeftClick: (() -> Void)?
        var onRightClick: (() -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func mouseUp(with event: NSEvent) {
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            onLeftClick?()
        }

        override func rightMouseUp(with event: NSEvent) {
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            onRightClick?()
        }
    }
}
