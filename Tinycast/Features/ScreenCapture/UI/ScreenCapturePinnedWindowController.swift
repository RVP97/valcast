import AppKit
import SwiftUI

/// A CleanShot-style pinned floating screenshot: movable, resizable, scroll-to-fade opacity.
@MainActor
final class ScreenCapturePinnedWindowController: NSObject, NSWindowDelegate {
    struct Actions {
        let onAnnotate: (CGImage, String, URL?) -> Void
        let onCopy: (Data) -> Void
        let onSave: (Data, String, URL?) -> Void
        let onClose: (ScreenCapturePinnedWindowController) -> Void
    }

    @Observable
    final class State {
        var opacity: Double = 1.0
        var showsOpacityBadge = false
        var isHovered = false
    }

    let panel: NSPanel
    let state = State()
    private let image: CGImage
    private let png: Data
    private let baseName: String
    private let savedURL: URL?
    private let actions: Actions
    private var badgeTask: Task<Void, Never>?

    init(image: CGImage, png: Data, baseName: String, savedURL: URL?, actions: Actions) {
        self.image = image
        self.png = png
        self.baseName = baseName
        self.savedURL = savedURL
        self.actions = actions

        let scale = NSScreen.main?.backingScaleFactor ?? 2
        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        var size = CGSize(
            width: CGFloat(image.width) / scale,
            height: CGFloat(image.height) / scale)
        let maxW = screen.width * 0.6
        let maxH = screen.height * 0.6
        if size.width > maxW || size.height > maxH {
            let ratio = min(maxW / size.width, maxH / size.height)
            size = CGSize(width: (size.width * ratio).rounded(), height: (size.height * ratio).rounded())
        }
        size.width = max(size.width, 160)
        size.height = max(size.height, 100)

        let origin = CGPoint(x: screen.midX - size.width / 2, y: screen.midY - size.height / 2)
        panel = PinnedScreenshotPanel(contentRect: NSRect(origin: origin, size: size))
        panel.contentAspectRatio = size
        panel.minSize = NSSize(width: 140, height: 90)
        super.init()
        panel.delegate = self

        let view = PinnedScreenshotView(
            image: image,
            state: state,
            onClose: { [weak self] in self?.panel.close() },
            onAnnotate: { [weak self] in self?.openAnnotate() },
            onCopy: { [weak self] in
                guard let self else { return }
                self.actions.onCopy(self.png)
            },
            onSave: { [weak self] in
                guard let self else { return }
                self.actions.onSave(self.png, self.baseName, self.savedURL)
            },
            onScrollOpacity: { [weak self] delta in self?.adjustOpacity(delta: delta) }
        )
        panel.contentView = NSHostingView(rootView: view)
    }

    func show() {
        panel.orderFrontRegardless()
    }

    func windowWillClose(_ notification: Notification) {
        badgeTask?.cancel()
        actions.onClose(self)
    }

    private func openAnnotate() {
        actions.onAnnotate(image, baseName, savedURL)
    }

    private func adjustOpacity(delta: CGFloat) {
        let next = min(max(state.opacity + Double(delta) * 0.015, 0.2), 1.0)
        state.opacity = next
        panel.alphaValue = next
        state.showsOpacityBadge = true
        badgeTask?.cancel()
        badgeTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            self?.state.showsOpacityBadge = false
        }
    }
}

private final class PinnedScreenshotPanel: NSPanel {
    init(contentRect: NSRect) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .resizable, .nonactivatingPanel],
            backing: .buffered, defer: false)
        level = .screenCaptureQuickAccess
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        isMovableByWindowBackground = true
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }
}

private struct PinnedScreenshotView: View {
    let image: CGImage
    let state: ScreenCapturePinnedWindowController.State
    let onClose: () -> Void
    let onAnnotate: () -> Void
    let onCopy: () -> Void
    let onSave: () -> Void
    let onScrollOpacity: (CGFloat) -> Void

    private let shape = RoundedRectangle(cornerRadius: 12, style: .continuous)

    var body: some View {
        ZStack {
            Image(decorative: image, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFill()
            PinnedScrollCatcher(onScroll: onScrollOpacity, onDoubleClick: onAnnotate)
            if state.isHovered {
                VStack {
                    HStack(spacing: 6) {
                        pinnedButton("xmark", label: "Close", action: onClose)
                        Spacer(minLength: 0)
                        pinnedButton("pencil", label: "Annotate", action: onAnnotate)
                        pinnedButton("doc.on.doc", label: "Copy", action: onCopy)
                        pinnedButton("square.and.arrow.down", label: "Save", action: onSave)
                    }
                    .padding(8)
                    Spacer(minLength: 0)
                }
                .transition(.opacity)
            }
            if state.showsOpacityBadge {
                Text(verbatim: "\(Int((state.opacity * 100).rounded()))%")
                    .font(.caption.weight(.semibold).monospacedDigit())
                    .foregroundStyle(Color.white)
                    .padding(.horizontal, 10)
                    .padding(.vertical, 5)
                    .background(Capsule().fill(Color.black.opacity(0.72)))
                    .transition(.opacity)
            }
        }
        .clipShape(shape)
        .overlay(shape.strokeBorder(Color.white.opacity(0.24), lineWidth: 1))
        .onHover { state.isHovered = $0 }
        .animation(.easeOut(duration: Theme.Duration.hover), value: state.isHovered)
        .animation(.easeOut(duration: Theme.Duration.hover), value: state.showsOpacityBadge)
    }

    private func pinnedButton(
        _ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(Color.white)
                .frame(width: 26, height: 26)
                .background(Circle().fill(Color.black.opacity(0.62)))
                .overlay(Circle().strokeBorder(Color.white.opacity(0.22), lineWidth: 0.5))
        }
        .buttonStyle(.plain)
        .help(Text(label))
    }
}

private struct PinnedScrollCatcher: NSViewRepresentable {
    let onScroll: (CGFloat) -> Void
    let onDoubleClick: () -> Void

    func makeNSView(context: Context) -> ScrollView {
        let view = ScrollView()
        view.onScroll = onScroll
        view.onDoubleClick = onDoubleClick
        return view
    }

    func updateNSView(_ view: ScrollView, context: Context) {
        view.onScroll = onScroll
        view.onDoubleClick = onDoubleClick
    }

    final class ScrollView: NSView {
        var onScroll: ((CGFloat) -> Void)?
        var onDoubleClick: (() -> Void)?

        override var mouseDownCanMoveWindow: Bool { true }

        override func scrollWheel(with event: NSEvent) {
            onScroll?(event.scrollingDeltaY)
        }

        override func mouseDown(with event: NSEvent) {
            if event.clickCount == 2 {
                onDoubleClick?()
            } else {
                super.mouseDown(with: event)
            }
        }
    }
}
