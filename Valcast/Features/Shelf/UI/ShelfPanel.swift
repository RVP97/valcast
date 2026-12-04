import AppKit
import Carbon.HIToolbox
@preconcurrency import QuickLookUI

/// Borderless, non-activating floating shelf panel with keyboard shortcuts and Quick Look control.
final class ShelfPanel: NSPanel {
    var onQuickLook: (() -> Void)?
    var onOpenSelected: (() -> Void)?
    var onCopy: (() -> Void)?
    var onSelectAll: (() -> Void)?
    var onRemoveSelected: (() -> Void)?
    var onTrashSelected: (() -> Void)?
    var onUndo: (() -> Void)?
    var onCloseRequested: (() -> Void)?
    var onEscape: (() -> Void)?
    var onFocus: (() -> Void)?
    weak var quickLookController: ShelfQuickLookController?

    init(contentView: NSView, frame: NSRect) {
        super.init(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel, .fullSizeContentView],
            backing: .buffered,
            defer: false
        )
        isFloatingPanel = true
        hidesOnDeactivate = false
        level = .floating
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary]
        isMovableByWindowBackground = false
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // The card pops and morphs itself; AppKit's own window zoom would play over it.
        animationBehavior = .none
        isReleasedWhenClosed = false
        isRestorable = false
        self.contentView = contentView
    }

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func becomeKey() {
        super.becomeKey()
        onFocus?()
    }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .leftMouseDown || event.type == .rightMouseDown {
            onFocus?()
        }
        if event.type == .keyDown, !event.isARepeat, !isEditingText {
            let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
            if modifiers.isEmpty {
                switch Int(event.keyCode) {
                case kVK_Space:
                    onQuickLook?()
                    return
                case kVK_Return, kVK_ANSI_KeypadEnter:
                    onOpenSelected?()
                    return
                case kVK_Delete, kVK_ForwardDelete:
                    onRemoveSelected?()
                    return
                case kVK_Escape:
                    onEscape?()
                    return
                default:
                    break
                }
            }
        }
        super.sendEvent(event)
    }

    override func performKeyEquivalent(with event: NSEvent) -> Bool {
        guard !event.isARepeat else { return false }
        if isEditingText { return super.performKeyEquivalent(with: event) }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let key = event.charactersIgnoringModifiers?.lowercased()
        if modifiers == .command {
            if Int(event.keyCode) == kVK_Delete {
                onTrashSelected?()
                return true
            }
            switch key {
            case "c":
                onCopy?()
                return true
            case "a":
                onSelectAll?()
                return true
            case "z":
                onUndo?()
                return true
            case "w":
                onCloseRequested?()
                return true
            default:
                break
            }
        }
        return super.performKeyEquivalent(with: event)
    }

    private var isEditingText: Bool {
        (firstResponder as? NSTextView)?.isFieldEditor == true
    }

    override nonisolated func acceptsPreviewPanelControl(_ panel: QLPreviewPanel!) -> Bool {
        MainActor.assumeIsolated { quickLookController?.canAcceptPreviewPanelControl() ?? false }
    }

    override nonisolated func beginPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { quickLookController?.attachPreviewPanel(panel) }
    }

    override nonisolated func endPreviewPanelControl(_ panel: QLPreviewPanel!) {
        MainActor.assumeIsolated { quickLookController?.detachPreviewPanel(panel) }
    }
}
