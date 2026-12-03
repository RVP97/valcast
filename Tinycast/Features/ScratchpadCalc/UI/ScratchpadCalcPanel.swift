import AppKit
import Carbon.HIToolbox

final class ScratchpadCalcPanel: NSPanel, AnimatedPanel {
    var onEscape: (() -> Void)?
    var onNewSheet: (() -> Void)?
    var onCopyAll: (() -> Void)?
    var onToggleSidebar: (() -> Void)?
    var onSelectSheetIndex: ((Int) -> Void)?
    var onZoomDelta: ((Double) -> Void)?

    init(content: NSView, size: CGSize, floating: Bool) {
        super.init(
            contentRect: NSRect(origin: .zero, size: size),
            styleMask: [.titled, .closable, .resizable, .fullSizeContentView, .nonactivatingPanel],
            backing: .buffered,
            defer: false
        )
        titleVisibility = .hidden
        titlebarAppearsTransparent = true
        standardWindowButton(.miniaturizeButton)?.isHidden = true
        standardWindowButton(.zoomButton)?.isHidden = true
        isFloatingPanel = floating
        hidesOnDeactivate = false
        level = floating ? .floating : .normal
        collectionBehavior = floating ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
        isMovableByWindowBackground = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        followMotion()
        isReleasedWhenClosed = false
        isRestorable = false
        minSize = NSSize(width: 420, height: 300)
        contentView = content
    }

    func applyFloating(_ floating: Bool) {
        isFloatingPanel = floating
        level = floating ? .floating : .normal
        collectionBehavior = floating ? [.canJoinAllSpaces, .fullScreenAuxiliary] : []
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()

        if modifiers == [.command, .shift], key == "c" {
            onCopyAll?()
            return true
        }
        if modifiers == .command, let key {
            if key == "n" {
                onNewSheet?()
                return true
            }
            if key == "w" {
                close()
                return true
            }
            if key == "\\" {
                onToggleSidebar?()
                return true
            }
            if key == "=" || key == "+" {
                onZoomDelta?(1)
                return true
            }
            if key == "-" {
                onZoomDelta?(-1)
                return true
            }
            if let digit = Int(key), (1...9).contains(digit) {
                onSelectSheetIndex?(digit - 1)
                return true
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .keyDown, Int(event.keyCode) == kVK_Escape, !event.isARepeat,
            (firstResponder as? NSTextView)?.isFieldEditor != true
        {
            onEscape?()
            return
        }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
}
