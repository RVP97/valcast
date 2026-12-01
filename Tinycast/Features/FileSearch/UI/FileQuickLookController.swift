import AppKit
import Carbon.HIToolbox
import SwiftUI

@MainActor
@Observable
final class FileQuickLookModel {
    var result: FileSearchResult
    var index: Int
    var total: Int
    var canNavigate: Bool
    var canDrillIntoFolder: Bool

    init(
        result: FileSearchResult,
        index: Int,
        total: Int,
        canNavigate: Bool,
        canDrillIntoFolder: Bool
    ) {
        self.result = result
        self.index = index
        self.total = total
        self.canNavigate = canNavigate
        self.canDrillIntoFolder = canDrillIntoFolder
    }
}

/// Raycast-inspired floating Quick Look panel with live ↑/↓ result navigation, metadata, and actions.
@MainActor
final class FileQuickLookController: NSObject, NSWindowDelegate {
    struct Callbacks {
        let onOpen: (FileSearchResult) -> Void
        let onShowInFinder: (FileSearchResult) -> Void
        let onShowInfo: (FileSearchResult) -> Void
        let onCopyFile: (FileSearchResult) -> Void
        let onCopyName: (FileSearchResult) -> Void
        let onCopyPath: (FileSearchResult) -> Void
        let onEnterFolder: ((URL) -> Void)?
        let onStep: ((Int) -> (result: FileSearchResult, index: Int, total: Int)?)?
        let onDismiss: () -> Void
    }

    private var panel: FileQuickLookPanel?
    private var model: FileQuickLookModel?
    private var callbacks: Callbacks?
    private var isPresenting = false

    private static let defaultWidth: CGFloat = 880
    private static let defaultHeight: CGFloat = 640
    private static let minWidth: CGFloat = 560
    private static let minHeight: CGFloat = 420
    private static let screenMargin: CGFloat = 32

    /// True as soon as the panel is allocated, before `makeKeyAndOrderFront` resigns the palette's key.
    var isVisible: Bool { panel != nil }

    func toggle(
        _ result: FileSearchResult,
        index: Int,
        total: Int,
        canNavigate: Bool,
        canDrillIntoFolder: Bool,
        metrics: InterfaceMetrics,
        anchorFrame: CGRect?,
        callbacks: Callbacks
    ) {
        if isVisible, model?.result.id == result.id {
            dismiss()
            return
        }
        present(
            result,
            index: index,
            total: total,
            canNavigate: canNavigate,
            canDrillIntoFolder: canDrillIntoFolder,
            metrics: metrics,
            anchorFrame: anchorFrame,
            callbacks: callbacks)
    }

    func present(
        _ result: FileSearchResult,
        index: Int,
        total: Int,
        canNavigate: Bool,
        canDrillIntoFolder: Bool,
        metrics: InterfaceMetrics,
        anchorFrame: CGRect?,
        callbacks: Callbacks
    ) {
        if let model, isVisible {
            model.result = result
            model.index = index
            model.total = total
            model.canNavigate = canNavigate
            model.canDrillIntoFolder = canDrillIntoFolder
            self.callbacks = callbacks
            panel?.makeKeyAndOrderFront(nil)
            return
        }

        dismiss(notify: false)
        let model = FileQuickLookModel(
            result: result,
            index: index,
            total: total,
            canNavigate: canNavigate,
            canDrillIntoFolder: canDrillIntoFolder)
        self.model = model
        self.callbacks = callbacks

        let screen = screenFor(anchorFrame: anchorFrame) ?? NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1280, height: 800)
        let size = NSSize(
            width: min(Self.defaultWidth, visible.width - Self.screenMargin * 2),
            height: min(Self.defaultHeight, visible.height - Self.screenMargin * 2))

        let hosting = NSHostingView(
            rootView: FileQuickLookView(
                model: model,
                onStep: { [weak self] delta in self?.step(by: delta) },
                onOpen: { [weak self] in self?.runClosing { $0.onOpen($1) } },
                onShowInFinder: { [weak self] in self?.runClosing { $0.onShowInFinder($1) } },
                onCopyFile: { [weak self] in self?.runKeepingOpen { $0.onCopyFile($1) } },
                onEnterFolder: { [weak self] url in self?.enterFolder(url) },
                onOpenFileURL: { [weak self] url in
                    guard let self else { return }
                    let child = FileSearchResult(
                        url: url,
                        isDirectory: false,
                        homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
                    let cb = self.callbacks
                    self.dismiss(notify: false)
                    cb?.onOpen(child)
                },
                onClose: { [weak self] in self?.dismiss() }
            )
            .environment(\.metrics, metrics)
            .motionScope())
        hosting.sizingOptions = []
        hosting.setFrameSize(size)

        let panel = FileQuickLookPanel(content: hosting)
        panel.minSize = NSSize(width: Self.minWidth, height: Self.minHeight)
        panel.delegate = self
        panel.onKey = { [weak self] key in
            self?.handleKey(key)
        }
        self.panel = panel

        let origin = CGPoint(
            x: visible.midX - size.width / 2,
            y: visible.midY - size.height / 2)
        panel.setFrameOrigin(origin)
        panel.alphaValue = 0
        isPresenting = true
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
        isPresenting = false
        NSAnimationContext.runAnimationGroup { ctx in
            ctx.duration = 0.14
            ctx.timingFunction = CAMediaTimingFunction(name: .easeOut)
            panel.animator().alphaValue = 1
        }
    }

    func dismiss(notify: Bool = true) {
        guard let closing = panel else { return }
        panel = nil
        model = nil
        isPresenting = false
        let dismissCallback = notify ? callbacks?.onDismiss : nil
        callbacks = nil
        closing.delegate = nil
        closing.onKey = nil
        closing.orderOut(nil)
        dismissCallback?()
    }

    func windowDidResignKey(_ notification: Notification) {
        guard !isPresenting else { return }
        dismiss()
    }

    private func handleKey(_ key: FileQuickLookPanel.Key) {
        switch key {
        case .close:
            dismiss()
        case .previous:
            step(by: -1)
        case .next:
            step(by: 1)
        case .open:
            runClosing { $0.onOpen($1) }
        case .showInFinder:
            runClosing { $0.onShowInFinder($1) }
        case .showInfo:
            runClosing { $0.onShowInfo($1) }
        case .copyFile:
            runKeepingOpen { $0.onCopyFile($1) }
        case .copyName:
            runKeepingOpen { $0.onCopyName($1) }
        case .copyPath:
            runKeepingOpen { $0.onCopyPath($1) }
        case .drillIntoFolder:
            guard let model, model.canDrillIntoFolder, model.result.isDirectory else { return }
            enterFolder(model.result.url)
        }
    }

    private func step(by delta: Int) {
        guard let model, model.canNavigate,
              let next = callbacks?.onStep?(delta)
        else { return }
        model.result = next.result
        model.index = next.index
        model.total = next.total
    }

    private func enterFolder(_ url: URL) {
        let onEnter = callbacks?.onEnterFolder
        dismiss(notify: true)
        onEnter?(url)
    }

    private func runClosing(_ action: (Callbacks, FileSearchResult) -> Void) {
        guard let callbacks, let result = model?.result else { return }
        dismiss(notify: false)
        action(callbacks, result)
    }

    private func runKeepingOpen(_ action: (Callbacks, FileSearchResult) -> Void) {
        guard let callbacks, let result = model?.result else { return }
        action(callbacks, result)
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
        case previous
        case next
        case open
        case showInFinder
        case showInfo
        case copyFile
        case copyName
        case copyPath
        case drillIntoFolder
    }

    var onKey: ((Key) -> Void)?

    override var canBecomeKey: Bool { true }

    init(content: NSView) {
        super.init(
            contentRect: NSRect(origin: .zero, size: content.frame.size),
            styleMask: [.borderless, .resizable, .fullSizeContentView, .nonactivatingPanel],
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
        let char = ASCIIKeyboardLayout.character(for: event)?.lowercased()
            ?? event.charactersIgnoringModifiers?.lowercased()

        if modifiers == .command {
            if char == "c" {
                if let responder = firstResponder,
                   responder.tryToPerform(#selector(NSText.copy(_:)), with: nil)
                {
                    return
                }
            }
            if char == "a" {
                if let responder = firstResponder,
                   responder.tryToPerform(#selector(NSText.selectAll(_:)), with: nil)
                {
                    return
                }
            }
            if char == "y" {
                onKey(.close)
                return
            }
            if char == "i" {
                onKey(.showInfo)
                return
            }
            if Int(event.keyCode) == kVK_Return || Int(event.keyCode) == kVK_ANSI_KeypadEnter {
                onKey(.showInFinder)
                return
            }
        }
        if modifiers == [.command, .shift], char == "c" {
            onKey(.copyFile)
            return
        }
        if modifiers == [.command, .option], char == "c" {
            onKey(.copyName)
            return
        }
        if modifiers == [.command, .control], char == "c" {
            onKey(.copyPath)
            return
        }
        if modifiers == .control {
            if char == "p" {
                onKey(.previous)
                return
            }
            if char == "n" {
                onKey(.next)
                return
            }
        }
        if modifiers.isEmpty {
            switch Int(event.keyCode) {
            case kVK_Escape, kVK_Space:
                onKey(.close)
                return
            case kVK_UpArrow:
                onKey(.previous)
                return
            case kVK_DownArrow:
                onKey(.next)
                return
            case kVK_Tab:
                onKey(.drillIntoFolder)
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
    let model: FileQuickLookModel
    let onStep: (Int) -> Void
    let onOpen: () -> Void
    let onShowInFinder: () -> Void
    let onCopyFile: () -> Void
    let onEnterFolder: (URL) -> Void
    let onOpenFileURL: (URL) -> Void
    let onClose: () -> Void

    @State private var metadata = FileMetadataSnapshot()

    private var result: FileSearchResult { model.result }

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.radius.panel, style: .continuous)
    }

    private var cardShape: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Rectangle()
                .fill(Theme.Colors.separator)
                .frame(height: Theme.Size.hairline)
            previewBody
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .padding(.horizontal, metrics.spacing.lg)
                .padding(.vertical, metrics.spacing.md)
            Rectangle()
                .fill(Theme.Colors.separator)
                .frame(height: Theme.Size.hairline)
            footer
        }
        .background { Color.clear.glassEffect(.regular, in: shape) }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        .task(id: result.id) {
            metadata = FileMetadataSnapshot()
            let url = result.url
            let isDir = result.isDirectory
            let loaded = await Task.detached(priority: .userInitiated) {
                FileMetadataSnapshot.load(for: url, isDirectory: isDir)
            }.value
            guard !Task.isCancelled else { return }
            metadata = loaded
        }
    }

    private var header: some View {
        HStack(spacing: metrics.spacing.md) {
            Image(nsImage: NSWorkspace.shared.icon(forFile: result.id))
                .resizable()
                .interpolation(.high)
                .frame(width: 28, height: 28)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: metrics.spacing.sm) {
                    Text(result.name)
                        .font(.system(size: 13.5, weight: .semibold))
                        .lineLimit(1)
                        .truncationMode(.middle)
                    if result.matchKind == .content {
                        Text("Content Match")
                            .font(.system(size: 10, weight: .medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 6)
                            .padding(.vertical, 2)
                            .background(Capsule().fill(Theme.Colors.cardFill))
                            .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5))
                    }
                }
                HStack(spacing: metrics.spacing.sm) {
                    Text(result.parentPath)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    let summary = metadata.summary(isDirectory: result.isDirectory)
                    if !summary.isEmpty {
                        Text("·")
                            .foregroundStyle(.quaternary)
                        Text(summary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                    }
                }
                .font(.system(size: 11.5))
                .foregroundStyle(.secondary)
            }
            .textSelection(.enabled)

            Spacer(minLength: metrics.spacing.md)

            if model.canNavigate, model.total > 1 {
                HStack(spacing: 2) {
                    Button { onStep(-1) } label: {
                        Image(systemName: "chevron.up")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.index <= 0)
                    .opacity(model.index <= 0 ? 0.35 : 0.85)
                    .help("Previous result (↑)")

                    Text("\(model.index + 1) / \(model.total)")
                        .font(.system(size: 11, weight: .medium).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .padding(.horizontal, 4)

                    Button { onStep(1) } label: {
                        Image(systemName: "chevron.down")
                            .font(.system(size: 10.5, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .disabled(model.index >= model.total - 1)
                    .opacity(model.index >= model.total - 1 ? 0.35 : 0.85)
                    .help("Next result (↓)")
                }
                .padding(.horizontal, 4)
                .padding(.vertical, 2)
                .background(Capsule().fill(Theme.Colors.cardFill))
                .overlay(Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5))
            }

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .frame(width: 24, height: 24)
                    .background(Circle().fill(Theme.Colors.cardFill))
                    .overlay(Circle().strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5))
            }
            .buttonStyle(.plain)
            .help("Close Quick Look (⌘Y or Esc)")
        }
        .padding(.horizontal, metrics.spacing.lg)
        .padding(.vertical, metrics.spacing.md)
    }

    @ViewBuilder
    private var previewBody: some View {
        if result.isDirectory {
            FolderContentsPreviewView(
                folderURL: result.url,
                maxRows: 50,
                onOpenFolder: model.canDrillIntoFolder ? onEnterFolder : nil,
                onOpenFile: onOpenFileURL
            )
            .clipShape(cardShape)
            .overlay(cardShape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        } else {
            FileSearchSurface(url: result.url)
                .clipShape(cardShape)
                .overlay(cardShape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        }
    }

    private var footer: some View {
        HStack(spacing: metrics.spacing.lg) {
            HStack(spacing: metrics.spacing.md) {
                if model.canNavigate, model.total > 1 {
                    HStack(spacing: 4) {
                        KeyCapChip(text: "↑", style: .outline, scale: .compact)
                        KeyCapChip(text: "↓", style: .outline, scale: .compact)
                        Text("Navigate")
                            .font(metrics.typography.keyCap)
                            .foregroundStyle(.secondary)
                    }
                }
                if model.canDrillIntoFolder, result.isDirectory {
                    HStack(spacing: 4) {
                        KeyCapChip(text: "⇥", style: .outline, scale: .compact)
                        Text("Search Inside")
                            .font(metrics.typography.keyCap)
                            .foregroundStyle(.secondary)
                    }
                }
                HStack(spacing: 4) {
                    KeyCapChip(text: "⌘Y", style: .outline, scale: .compact)
                    Text("Close")
                        .font(metrics.typography.keyCap)
                        .foregroundStyle(.secondary)
                }
            }

            Spacer(minLength: metrics.spacing.md)

            HStack(spacing: metrics.spacing.md) {
                Button(action: onCopyFile) {
                    HStack(spacing: 5) {
                        Text("Copy File")
                            .font(metrics.typography.keyCap)
                            .foregroundStyle(.secondary)
                        KeyCapChip(text: "⇧⌘C", style: .outline, scale: .compact)
                    }
                }
                .buttonStyle(.plain)

                Button(action: onShowInFinder) {
                    HStack(spacing: 5) {
                        Text("Show in Finder")
                            .font(metrics.typography.keyCap)
                            .foregroundStyle(.secondary)
                        KeyCapChip(text: "⌘↵", style: .outline, scale: .compact)
                    }
                }
                .buttonStyle(.plain)

                Button(action: onOpen) {
                    HStack(spacing: 6) {
                        Text(result.isDirectory ? "Open Folder" : "Open File")
                            .font(.system(size: 12, weight: .medium))
                        KeyCapChip(text: "↵", style: .filled, scale: .compact)
                    }
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(
                        RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                            .fill(Theme.Colors.selection)
                    )
                    .overlay(
                        RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                            .strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5)
                    )
                }
                .buttonStyle(.plain)
            }
        }
        .padding(.horizontal, metrics.spacing.lg)
        .padding(.vertical, metrics.spacing.sm + 2)
    }
}
