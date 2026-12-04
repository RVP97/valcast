import AppKit
import SwiftUI

private final class FilePreviewWindow: NSWindow {
    var onSpaceClose: (() -> Void)?
    var onEscapePress: (() -> Bool)?
    var onStepFile: ((Int) -> Void)?
    var onFindCommand: (() -> Void)?
    var onToggleInspector: (() -> Void)?

    private var isEditingText: Bool {
        guard let responder = firstResponder else { return false }
        return responder is NSTextView || responder is NSTextField
    }

    override func cancelOperation(_ sender: Any?) {
        if onEscapePress?() == true { return }
        close()
    }

    override func keyDown(with event: NSEvent) {
        let flags = event.modifierFlags.intersection(.deviceIndependentFlagsMask)

        if flags == .command, let chars = event.charactersIgnoringModifiers?.lowercased() {
            if chars == "f" {
                onFindCommand?()
                return
            }
            if chars == "i" {
                onToggleInspector?()
                return
            }
        }

        if event.keyCode == 53 {
            cancelOperation(nil)
            return
        }

        if !isEditingText && flags.isEmpty {
            switch event.keyCode {
            case 49: // Space
                onSpaceClose?()
                return
            case 123: // Left arrow
                onStepFile?(-1)
                return
            case 124: // Right arrow
                onStepFile?(1)
                return
            default:
                break
            }
        }

        super.keyDown(with: event)
    }
}

/// Resizable floating preview window torn down completely on close so all media and caches release.
@MainActor
final class FilePreviewWindowController: NSObject, NSWindowDelegate {
    private static let autosaveName = "UniversalFilePreviewWindow"
    private static let defaultSize = CGSize(width: 980, height: 680)
    private static let minimumSize = CGSize(width: 640, height: 440)

    private let activation: ActivationPolicy?
    private let onClose: () -> Void
    private var window: FilePreviewWindow?

    var onEscapePress: (() -> Bool)?
    var onStepFile: ((Int) -> Void)?
    var onFindCommand: (() -> Void)?
    var onToggleInspector: (() -> Void)?

    var isVisible: Bool { window?.isVisible == true }

    init(activation: ActivationPolicy?, onClose: @escaping () -> Void) {
        self.activation = activation
        self.onClose = onClose
    }

    func show<Content: View>(title: String, @ViewBuilder content: () -> Content) {
        if let window {
            window.title = title
            raise(window)
            return
        }

        activation?.windowWillOpen()
        let hosting = NSHostingController(rootView: content().motionScope())
        hosting.sizingOptions = []

        let style: NSWindow.StyleMask = [
            .titled, .closable, .miniaturizable, .resizable, .fullSizeContentView
        ]
        let window = FilePreviewWindow(
            contentRect: NSRect(origin: .zero, size: Self.defaultSize),
            styleMask: style,
            backing: .buffered,
            defer: false
        )
        window.title = title
        window.titlebarAppearsTransparent = true
        window.titleVisibility = .hidden
        window.isMovableByWindowBackground = true
        window.isReleasedWhenClosed = false
        window.isRestorable = false
        window.contentMinSize = Self.minimumSize
        window.delegate = self

        window.onSpaceClose = { [weak self] in self?.close() }
        window.onEscapePress = { [weak self] in self?.onEscapePress?() ?? false }
        window.onStepFile = { [weak self] delta in self?.onStepFile?(delta) }
        window.onFindCommand = { [weak self] in self?.onFindCommand?() }
        window.onToggleInspector = { [weak self] in self?.onToggleInspector?() }

        window.contentViewController = hosting
        window.setContentSize(Self.defaultSize)
        window.setFrameAutosaveName(Self.autosaveName)
        if !window.setFrameUsingName(Self.autosaveName) {
            window.center()
        }

        self.window = window
        activation?.windowDidOpen(window)
        raise(window)
    }

    func updateTitle(_ title: String) {
        window?.title = title
    }

    func close() {
        window?.close()
    }

    func closeIfKey() -> Bool {
        guard let window, NSApp.keyWindow === window else { return false }
        window.close()
        return true
    }

    // MARK: - NSWindowDelegate

    func windowWillClose(_ notification: Notification) {
        guard let window else { return }
        window.contentViewController = nil
        self.window = nil
        activation?.windowDidClose(window)
        onClose()
    }

    private func raise(_ window: NSWindow) {
        if window.isMiniaturized { window.deminiaturize(nil) }
        NSApp.activate()
        window.makeKeyAndOrderFront(nil)
        window.orderFrontRegardless()
        DispatchQueue.main.async { [weak self, weak window] in
            guard let window, self?.window === window else { return }
            NSApp.activate()
            window.makeKeyAndOrderFront(nil)
            window.orderFrontRegardless()
        }
    }
}
