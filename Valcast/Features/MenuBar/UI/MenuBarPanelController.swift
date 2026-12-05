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
    var onMoveItem: ((_ item: MenuBarItem, _ section: MenuBarSection) -> Void)?
    var onHoverChanged: ((_ hovered: Bool) -> Void)?
    var onContextMenuOpenChanged: ((_ isOpen: Bool) -> Void)?
    var onSearch: (() -> Void)?
    var onOpenSettings: (() -> Void)?
    var onHidePanel: (() -> Void)?

    private var panel: MenuBarFloatingPanel?
    private var entries: [Entry] = []
    private var isPresented = false
    private var alwaysHiddenEnabled = false

    /// False once a hide starts, so the fade-out never counts as the pointer being in the panel.
    var isVisible: Bool { isPresented && (panel?.isVisible ?? false) }

    var windowID: CGWindowID? {
        guard let number = panel?.windowNumber, number > 0,
            let wid = CGWindowID(exactly: number)
        else { return nil }
        return wid
    }

    var frame: CGRect? {
        guard let panel, isVisible else { return nil }
        return panel.frame
    }

    func show(
        items: [MenuBarItem],
        images: [MenuBarItem.ID: CGImage],
        toggleFrame: CGRect?,
        screen: NSScreen,
        alwaysHiddenEnabled: Bool = false
    ) {
        self.alwaysHiddenEnabled = alwaysHiddenEnabled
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
            onActivate: { [weak self] item in
                self?.onActivate?(item, false)
            },
            onContextMenu: { [weak self] item, view, point in
                self?.presentContextMenu(for: item, in: view, at: point)
            },
            onHoverChanged: { [weak self] hovered in
                guard let self, self.isPresented else { return }
                self.onHoverChanged?(hovered)
            },
            onSearch: { [weak self] in
                self?.onSearch?()
            },
            onOpenSettings: { [weak self] in
                self?.onOpenSettings?()
            })
            .motionScope()

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        let fitting = hosting.fittingSize
        let size = CGSize(width: max(fitting.width, 84), height: max(fitting.height, 40))
        let notchRight = screen.safeAreaInsets.top > 0 ? screen.auxiliaryTopRightArea?.minX : nil
        let targetFrame = MenuBarPanelPlacement.frame(
            contentSize: size,
            toggleFrame: toggleFrame,
            screenVisibleFrame: screen.visibleFrame,
            avoidingNotchRightEdge: notchRight)

        panel.contentView = hosting
        panel.makeFirstResponder(nil)
        panel.setFrame(targetFrame, display: true)
        panel.invalidateShadow()
        panel.ignoresMouseEvents = false
        isPresented = true
        if panel.isVisible {
            panel.cancelFade()
        } else {
            panel.fadeIn(duration: Theme.Duration.enter) { panel.orderFrontRegardless() }
        }
    }

    /// Drops every captured CGImage once the panel has faded out, so memory returns to baseline.
    func hide() {
        entries = []
        guard let panel else { return }
        isPresented = false
        panel.ignoresMouseEvents = true
        panel.fadeOut(duration: Theme.Duration.exit) { [weak self, weak panel] in
            guard self?.isPresented == false else { return }
            panel?.contentView = nil
        }
    }

    func tearDown() {
        hide()
        panel?.orderOut(nil)
        panel?.contentView = nil
        panel?.close()
        panel = nil
    }

    private func ensurePanel() -> MenuBarFloatingPanel {
        if let panel { return panel }
        let created = MenuBarFloatingPanel(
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
        created.onBackgroundRightClick = { [weak self] view, point in
            self?.presentContextMenu(for: nil, in: view, at: point)
        }
        panel = created
        return created
    }

    private func presentContextMenu(for item: MenuBarItem?, in view: NSView, at point: CGPoint) {
        let menu = NSMenu()
        let target = MenuBarContextMenuTarget()

        func addItem(_ title: String, action: @escaping @MainActor () -> Void) {
            let menuItem = NSMenuItem(
                title: title, action: #selector(MenuBarContextMenuTarget.invoke(_:)), keyEquivalent: "")
            menuItem.target = target
            menuItem.representedObject = target.register(action)
            menu.addItem(menuItem)
        }

        if let item {
            addItem(String(localized: "Open \(item.displayName)")) { [weak self] in
                self?.onActivate?(item, false)
            }
            if !item.isPinnedSystemItem {
                addItem(String(localized: "Move to Always Visible")) { [weak self] in
                    self?.onMoveItem?(item, .visible)
                }
                if alwaysHiddenEnabled, item.section != .alwaysHidden {
                    addItem(String(localized: "Move to Always Hidden")) { [weak self] in
                        self?.onMoveItem?(item, .alwaysHidden)
                    }
                }
            }
            menu.addItem(.separator())
        }

        addItem(String(localized: "Search Menu Bar Icons")) { [weak self] in
            self?.onSearch?()
        }
        addItem(String(localized: "Menu Bar Settings…")) { [weak self] in
            self?.onOpenSettings?()
        }
        menu.addItem(.separator())
        addItem(String(localized: "Hide Menu Bar Items")) { [weak self] in
            self?.onHidePanel?()
        }

        onContextMenuOpenChanged?(true)
        _ = withExtendedLifetime(target) {
            menu.popUp(positioning: nil, at: point, in: view)
        }
        onContextMenuOpenChanged?(false)
    }
}

@MainActor
private final class MenuBarContextMenuTarget: NSObject {
    private var actions: [Int: @MainActor () -> Void] = [:]
    private var nextTag = 1

    func register(_ action: @escaping @MainActor () -> Void) -> NSNumber {
        let tag = nextTag
        nextTag += 1
        actions[tag] = action
        return NSNumber(value: tag)
    }

    @objc func invoke(_ sender: NSMenuItem) {
        guard let key = sender.representedObject as? NSNumber else { return }
        actions[key.intValue]?()
    }
}

/// Non-activating floating panel that pops up the panel context menu on background right-clicks.
private final class MenuBarFloatingPanel: NSPanel {
    var onBackgroundRightClick: ((_ view: NSView, _ point: CGPoint) -> Void)?

    override func rightMouseDown(with event: NSEvent) {
        guard let contentView else { return }
        let local = contentView.convert(event.locationInWindow, from: nil)
        onBackgroundRightClick?(contentView, local)
    }
}

private struct MenuBarPanelContentView: View {
    let entries: [MenuBarPanelController.Entry]
    let onActivate: (MenuBarItem) -> Void
    let onContextMenu: (MenuBarItem, NSView, CGPoint) -> Void
    let onHoverChanged: (Bool) -> Void
    let onSearch: () -> Void
    let onOpenSettings: () -> Void

    var body: some View {
        Group {
            if entries.isEmpty {
                HStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "menubar.rectangle")
                        .foregroundStyle(Theme.Colors.textSecondary)
                    Text("No hidden icons yet")
                        .font(Theme.Typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                    Button("Arrange…", action: onOpenSettings)
                        .buttonStyle(.bordered)
                        .controlSize(.small)
                }
                .padding(.horizontal, Theme.Spacing.lg)
                .padding(.vertical, Theme.Spacing.sm)
            } else {
                HStack(spacing: Theme.Spacing.xs) {
                    ForEach(entries) { entry in
                        MenuBarPanelItemButton(
                            entry: entry,
                            onActivate: onActivate,
                            onContextMenu: onContextMenu)
                    }
                    Divider()
                        .frame(height: 16)
                        .padding(.horizontal, 2)
                    MenuBarPanelToolButton(
                        symbol: "magnifyingglass",
                        label: String(localized: "Search Menu Bar Icons"),
                        action: onSearch)
                    MenuBarPanelToolButton(
                        symbol: "slider.horizontal.3",
                        label: String(localized: "Arrange Menu Bar Icons"),
                        action: onOpenSettings)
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

private struct MenuBarPanelToolButton: View {
    let symbol: String
    let label: String
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12, weight: .medium))
                .foregroundStyle(hovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .frame(width: 26, height: 26)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.menuRow, style: .continuous)
                        .fill(hovered ? Theme.Colors.rowHover : .clear)
                )
        }
        .buttonStyle(.plain)
        .onHover { hovered = $0 }
        .tooltip(label, edge: .bottom)
        .accessibilityLabel(label)
    }
}

private struct MenuBarPanelItemButton: View {
    let entry: MenuBarPanelController.Entry
    let onActivate: (MenuBarItem) -> Void
    let onContextMenu: (MenuBarItem, NSView, CGPoint) -> Void
    @State private var hovered = false
    @State private var pressed = false

    private var slotWidth: CGFloat {
        if let image = entry.image, image.height > 0 {
            let ratio = CGFloat(image.width) / CGFloat(image.height)
            return min(max(round(20 * ratio), 28), 120)
        }
        return 30
    }

    var body: some View {
        ZStack {
            if let cgImage = entry.image {
                Image(decorative: cgImage, scale: NSScreen.main?.backingScaleFactor ?? 2)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .frame(height: 20)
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
        .brightness(pressed ? Theme.PressMotion.darken : 0)
        .pressScale(pressed)
        .frame(width: slotWidth, height: 28)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.menuRow, style: .continuous)
                .fill(hovered ? Theme.Colors.rowHover : .clear)
        )
        .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
        .contentShape(Rectangle())
        .onHover { hovered = $0 }
        .overlay {
            MenuBarPanelClickOverlay(
                onPress: { pressed = $0 },
                onLeftClick: { onActivate(entry.item) },
                onContextMenu: { view, point in onContextMenu(entry.item, view, point) })
        }
        .tooltip(entry.item.displayName, edge: .bottom)
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.item.displayName)
        .accessibilityAddTraits(.isButton)
    }
}

/// Captures left clicks and native right-click context menus inside the non-activating floating panel.
private struct MenuBarPanelClickOverlay: NSViewRepresentable {
    let onPress: (Bool) -> Void
    let onLeftClick: () -> Void
    let onContextMenu: (NSView, CGPoint) -> Void

    func makeNSView(context: Context) -> ClickCaptureView {
        let view = ClickCaptureView()
        updateNSView(view, context: context)
        return view
    }

    func updateNSView(_ nsView: ClickCaptureView, context: Context) {
        nsView.onPress = onPress
        nsView.onLeftClick = onLeftClick
        nsView.onContextMenu = onContextMenu
    }

    final class ClickCaptureView: NSView {
        var onPress: ((Bool) -> Void)?
        var onLeftClick: (() -> Void)?
        var onContextMenu: ((NSView, CGPoint) -> Void)?

        override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

        override func menu(for event: NSEvent) -> NSMenu? { nil }

        override func mouseDown(with event: NSEvent) {
            if event.modifierFlags.contains(.control) {
                let pt = convert(event.locationInWindow, from: nil)
                onContextMenu?(self, pt)
                return
            }
            onPress?(true)
        }

        override func mouseDragged(with event: NSEvent) {
            onPress?(bounds.contains(convert(event.locationInWindow, from: nil)))
        }

        override func mouseUp(with event: NSEvent) {
            onPress?(false)
            guard bounds.contains(convert(event.locationInWindow, from: nil)) else { return }
            onLeftClick?()
        }

        override func rightMouseDown(with event: NSEvent) {
            let pt = convert(event.locationInWindow, from: nil)
            onContextMenu?(self, pt)
        }
    }
}
