import AppKit
import Carbon.HIToolbox
@preconcurrency import QuickLookUI

/// Drives macOS's built-in Quick Look panel (`QLPreviewPanel`) from Valcast's palette,
/// keeping the palette open underneath and syncing ↑/↓ navigation with search results.
@MainActor
final class FileQuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    struct Callbacks {
        let onOpen: (FileSearchResult) -> Void
        let onShowInFinder: (FileSearchResult) -> Void
        let onStep: ((Int) -> (result: FileSearchResult, index: Int, total: Int)?)?
        let onDismiss: () -> Void
    }

    private final class PreviewItem: NSObject, QLPreviewItem, @unchecked Sendable {
        let result: FileSearchResult

        init(result: FileSearchResult) {
            self.result = result
        }

        var previewItemURL: URL! { result.url }
        var previewItemTitle: String! { result.name }
    }

    private var currentItem: PreviewItem?
    private var anchorFrame: CGRect?
    private var callbacks: Callbacks?
    private var isOpening = false
    private var closeObserver: NSObjectProtocol?

    var isVisible: Bool {
        if isOpening { return true }
        return QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func canAcceptPreviewPanelControl() -> Bool {
        currentItem != nil || isVisible
    }

    func attachPreviewPanel(_ panel: QLPreviewPanel) {
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
    }

    func detachPreviewPanel(_ panel: QLPreviewPanel) {
        if panel.dataSource as AnyObject? === self { panel.dataSource = nil }
        if panel.delegate as AnyObject? === self { panel.delegate = nil }
    }

    func toggle(
        _ result: FileSearchResult,
        anchorFrame: CGRect?,
        callbacks: Callbacks
    ) {
        if QLPreviewPanel.sharedPreviewPanelExists(),
           let ql = QLPreviewPanel.shared(),
           ql.isVisible
        {
            if currentItem?.result.id == result.id {
                dismiss(notify: true)
                return
            }
            self.currentItem = PreviewItem(result: result)
            self.anchorFrame = anchorFrame
            self.callbacks = callbacks
            ql.dataSource = self
            ql.delegate = self
            ql.reloadData()
            ql.makeKeyAndOrderFront(nil)
            return
        }

        present(result, anchorFrame: anchorFrame, callbacks: callbacks)
    }

    func present(
        _ result: FileSearchResult,
        anchorFrame: CGRect?,
        callbacks: Callbacks
    ) {
        guard let ql = QLPreviewPanel.shared() else { return }

        self.currentItem = PreviewItem(result: result)
        self.anchorFrame = anchorFrame
        self.callbacks = callbacks
        installCloseObserver(for: ql)

        isOpening = true
        ql.hidesOnDeactivate = false
        ql.isFloatingPanel = true
        ql.level = NSWindow.Level(rawValue: max(ql.level.rawValue, NSWindow.Level.palette.rawValue + 1))
        ql.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
        ql.updateController()
        ql.dataSource = self
        ql.delegate = self
        ql.reloadData()
        ql.currentPreviewItemIndex = 0
        ql.makeKeyAndOrderFront(nil)
        ql.orderFrontRegardless()
        isOpening = false
    }

    func dismiss(notify: Bool = true) {
        let onDismiss = notify ? callbacks?.onDismiss : nil
        removeCloseObserver()
        isOpening = false
        currentItem = nil
        callbacks = nil
        if QLPreviewPanel.sharedPreviewPanelExists(), let ql = QLPreviewPanel.shared() {
            if ql.dataSource as AnyObject? === self { ql.dataSource = nil }
            if ql.delegate as AnyObject? === self { ql.delegate = nil }
            if ql.isVisible {
                ql.orderOut(nil)
            }
        }
        onDismiss?()
    }

    // MARK: - QLPreviewPanelDataSource

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        MainActor.assumeIsolated { currentItem != nil ? 1 : 0 }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        MainActor.assumeIsolated { currentItem }
    }

    // MARK: - QLPreviewPanelDelegate

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, handle event: NSEvent!) -> Bool {
        nonisolated(unsafe) let unsafePanel = panel
        nonisolated(unsafe) let unsafeEvent = event
        return MainActor.assumeIsolated {
            guard let unsafePanel, let unsafeEvent else { return false }
            return handlePanelEvent(unsafePanel, event: unsafeEvent)
        }
    }

    nonisolated func previewPanel(
        _ panel: QLPreviewPanel!, sourceFrameOnScreenFor item: (any QLPreviewItem)!
    ) -> NSRect {
        MainActor.assumeIsolated {
            guard let frame = anchorFrame else { return .zero }
            // Anchor the native Quick Look spring animation to the right-hand preview pane.
            return CGRect(
                x: frame.midX,
                y: frame.midY - frame.height * 0.15,
                width: frame.width * 0.42,
                height: frame.height * 0.45)
        }
    }

    private func handlePanelEvent(_ panel: QLPreviewPanel, event: NSEvent) -> Bool {
        guard event.type == .keyDown else { return false }
        let modifiers = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let char = ASCIIKeyboardLayout.character(for: event)?.lowercased()
            ?? event.charactersIgnoringModifiers?.lowercased()

        if modifiers == .command {
            if char == "y" {
                dismiss(notify: true)
                return true
            }
            if Int(event.keyCode) == kVK_Return || Int(event.keyCode) == kVK_ANSI_KeypadEnter {
                guard let result = currentItem?.result, let onShow = callbacks?.onShowInFinder else {
                    return false
                }
                dismiss(notify: false)
                onShow(result)
                return true
            }
        }

        if modifiers == .control {
            if char == "p" {
                return step(by: -1, in: panel)
            }
            if char == "n" {
                return step(by: 1, in: panel)
            }
        }

        if modifiers.isEmpty {
            switch Int(event.keyCode) {
            case kVK_Escape, kVK_Space:
                dismiss(notify: true)
                return true
            case kVK_UpArrow:
                return step(by: -1, in: panel)
            case kVK_DownArrow:
                return step(by: 1, in: panel)
            case kVK_Return, kVK_ANSI_KeypadEnter:
                guard let result = currentItem?.result, let onOpen = callbacks?.onOpen else {
                    return false
                }
                dismiss(notify: false)
                onOpen(result)
                return true
            default:
                break
            }
        }

        return false
    }

    private func step(by delta: Int, in panel: QLPreviewPanel) -> Bool {
        guard let next = callbacks?.onStep?(delta) else { return true }
        currentItem = PreviewItem(result: next.result)
        panel.reloadData()
        return true
    }

    private func installCloseObserver(for panel: QLPreviewPanel) {
        removeCloseObserver()
        closeObserver = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification,
            object: panel,
            queue: .main
        ) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.currentItem != nil else { return }
                let onDismiss = self.callbacks?.onDismiss
                self.removeCloseObserver()
                self.currentItem = nil
                self.callbacks = nil
                onDismiss?()
            }
        }
    }

    private func removeCloseObserver() {
        if let closeObserver {
            NotificationCenter.default.removeObserver(closeObserver)
            self.closeObserver = nil
        }
    }
}
