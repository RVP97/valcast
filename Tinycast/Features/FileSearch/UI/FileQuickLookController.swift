import AppKit
import Carbon.HIToolbox
import SwiftUI

/// Floating Quick Look panel for File Search results, toggled with ⌘Y.
@MainActor
final class FileQuickLookController: NSObject, NSWindowDelegate {
    private var panel: FileQuickLookPanel?
    private var currentID: String?
    private var onOpen: (() -> Void)?
    private var onShowInFinder: (() -> Void)?
    private var onDismiss: (() -> Void)?

    private static let defaultWidth: CGFloat = 820
    private static let defaultHeight: CGFloat = 600
    private static let screenMargin: CGFloat = 24

    var isVisible: Bool { panel?.isVisible == true }

    func toggle(
        _ result: FileSearchResult,
        metrics: InterfaceMetrics,
        anchorFrame: CGRect?,
        onOpen: @escaping () -> Void,
        onShowInFinder: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        if isVisible, currentID == result.id {
            dismiss()
            return
        }
        present(
            result,
            metrics: metrics,
            anchorFrame: anchorFrame,
            onOpen: onOpen,
            onShowInFinder: onShowInFinder,
            onDismiss: onDismiss)
    }

    func present(
        _ result: FileSearchResult,
        metrics: InterfaceMetrics,
        anchorFrame: CGRect?,
        onOpen: @escaping () -> Void,
        onShowInFinder: @escaping () -> Void,
        onDismiss: @escaping () -> Void
    ) {
        dismiss(notify: false)
        currentID = result.id
        self.onOpen = onOpen
        self.onShowInFinder = onShowInFinder
        self.onDismiss = onDismiss

        let screen = screenFor(anchorFrame: anchorFrame) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1200, height: 800)
        let size = NSSize(
            width: min(Self.defaultWidth, visible.width - Self.screenMargin * 2),
            height: min(Self.defaultHeight, visible.height - Self.screenMargin * 2))

        let hosting = NSHostingView(
            rootView: FileQuickLookView(
                result: result,
                onOpen: { [weak self] in self?.triggerOpen() },
                onShowInFinder: { [weak self] in self?.triggerShowInFinder() },
                onClose: { [weak self] in self?.dismiss() }
            )
            .environment(\.metrics, metrics)
            .motionScope())
        hosting.sizingOptions = []
        hosting.setFrameSize(size)

        let panel = FileQuickLookPanel(content: hosting)
        panel.delegate = self
        panel.onKey = { [weak self] key in
            guard let self else { return }
            switch key {
            case .close: self.dismiss()
            case .open: self.triggerOpen()
            case .showInFinder: self.triggerShowInFinder()
            }
        }
        self.panel = panel

        let origin = CGPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2)
        panel.setFrameOrigin(origin)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func dismiss(notify: Bool = true) {
        guard let closing = panel else { return }
        panel = nil
        currentID = nil
        let dismissCallback = notify ? onDismiss : nil
        onOpen = nil
        onShowInFinder = nil
        onDismiss = nil
        closing.delegate = nil
        closing.onKey = nil
        closing.orderOut(nil)
        dismissCallback?()
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }

    private func triggerOpen() {
        let callback = onOpen
        dismiss(notify: false)
        callback?()
    }

    private func triggerShowInFinder() {
        let callback = onShowInFinder
        dismiss(notify: false)
        callback?()
    }

    private func screenFor(anchorFrame: CGRect?) -> NSScreen? {
        guard let anchorFrame else { return nil }
        let center = CGPoint(x: anchorFrame.midX, y: anchorFrame.midY)
        return NSScreen.screens.first { $0.frame.contains(center) }
    }
}

private final class FileQuickLookPanel: NSPanel, AnimatedPanel {
    enum Key {
        case close
        case open
        case showInFinder
    }

    var onKey: ((Key) -> Void)?

    override var canBecomeKey: Bool { true }

    init(content: NSView) {
        super.init(
            contentRect: NSRect(origin: .zero, size: content.frame.size),
            styleMask: [.borderless, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        level = .dialog
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = true
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        followMotion()
        isReleasedWhenClosed = false
        isRestorable = false
        contentView = content
    }

    override func sendEvent(_ event: NSEvent) {
        guard event.type == .keyDown, let onKey else {
            super.sendEvent(event)
            return
        }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        if modifiers == .command {
            let char = ASCIIKeyboardLayout.character(for: event)?.lowercased()
                ?? event.charactersIgnoringModifiers?.lowercased()
            if char == "y" {
                onKey(.close)
                return
            }
            if Int(event.keyCode) == kVK_Return || Int(event.keyCode) == kVK_ANSI_KeypadEnter {
                onKey(.showInFinder)
                return
            }
        }
        if modifiers.isEmpty {
            switch Int(event.keyCode) {
            case kVK_Escape, kVK_Space:
                onKey(.close)
                return
            case kVK_Return, kVK_ANSI_KeypadEnter:
                onKey(.open)
                return
            default:
                break
            }
        }
        super.sendEvent(event)
    }
}

private struct FileQuickLookView: View {
    @Environment(\.metrics) private var metrics
    let result: FileSearchResult
    let onOpen: () -> Void
    let onShowInFinder: () -> Void
    let onClose: () -> Void

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.radius.panel, style: .continuous)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            previewBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(metrics.spacing.lg)
            Divider()
            footer
        }
        .background { Color.clear.glassEffect(.regular, in: shape) }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
    }

    private var header: some View {
        HStack(spacing: metrics.spacing.sm) {
            Image(systemName: result.isDirectory ? "folder" : "doc")
                .foregroundStyle(.secondary)
            VStack(alignment: .leading, spacing: 1) {
                Text(result.name)
                    .font(metrics.typography.rowTitle)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(result.parentPath)
                    .font(metrics.typography.keyCap)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 12, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(6)
            }
            .buttonStyle(.plain)
            .keyboardShortcut(.cancelAction)
        }
        .padding(.horizontal, metrics.spacing.lg)
        .padding(.vertical, metrics.spacing.md)
    }

    @ViewBuilder
    private var previewBody: some View {
        if result.isDirectory {
            VStack(spacing: metrics.spacing.sm) {
                Image(systemName: "folder")
                    .font(.system(size: 56))
                    .symbolRenderingMode(.hierarchical)
                    .foregroundStyle(.tertiary)
                Text(result.name)
                    .font(metrics.typography.rowTitle)
                    .foregroundStyle(.secondary)
            }
        } else {
            FileSearchSurface(url: result.url)
                .clipShape(cardShape)
                .overlay(cardShape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        }
    }

    private var footer: some View {
        HStack(spacing: metrics.spacing.md) {
            Spacer()
            Button(action: onShowInFinder) {
                Label("Show in Finder ⌘↵", systemImage: "folder")
            }
            .buttonStyle(.plain)
            .font(metrics.typography.keyCap)
            .foregroundStyle(.secondary)

            Button(action: onOpen) {
                Label(result.isDirectory ? "Open Folder ↵" : "Open File ↵", systemImage: "arrow.up.forward.app")
            }
            .buttonStyle(.plain)
            .font(metrics.typography.keyCap)
        }
        .padding(.horizontal, metrics.spacing.lg)
        .padding(.vertical, metrics.spacing.sm)
    }
}
