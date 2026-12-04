import AppKit
import os
@preconcurrency import QuickLookUI

/// Drives `QLPreviewPanel` for one or more file-backed shelf items.
@MainActor
final class ShelfQuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
    private final class PreviewItem: NSObject, QLPreviewItem, @unchecked Sendable {
        let url: URL
        let title: String

        init(url: URL, title: String) {
            self.url = url
            self.title = title
        }

        var previewItemURL: URL! { url }
        var previewItemTitle: String! { title }
    }

    private let previewItems = OSAllocatedUnfairLock(initialState: [PreviewItem]())
    private var closeObserver: NotificationToken?

    var isVisible: Bool {
        QLPreviewPanel.sharedPreviewPanelExists() && QLPreviewPanel.shared().isVisible
    }

    func canAcceptPreviewPanelControl() -> Bool {
        !previewItems.withLock { $0.isEmpty } || isVisible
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

    func toggle(items shelfItems: [ShelfItem], initialIndex: Int = 0) {
        let previewable = shelfItems.compactMap { item -> PreviewItem? in
            guard item.canQuickLook, let url = item.url else { return nil }
            return PreviewItem(url: url, title: item.title)
        }
        guard !previewable.isEmpty, let panel = QLPreviewPanel.shared() else { return }

        let currentURLs = previewItems.withLock { $0.map(\.url) }
        if panel.isVisible,
            panel.dataSource as AnyObject? === self,
            currentURLs == previewable.map(\.url)
        {
            dismiss()
            return
        }

        previewItems.withLock { $0 = previewable }
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: panel, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.previewItems.withLock { $0.removeAll() } }
        }
        closeObserver = NotificationToken(observer, center: .default)
        panel.hidesOnDeactivate = false
        panel.isFloatingPanel = true
        panel.level = NSWindow.Level(rawValue: max(panel.level.rawValue, NSWindow.Level.floating.rawValue + 1))
        panel.collectionBehavior.insert([.canJoinAllSpaces, .fullScreenAuxiliary])
        panel.updateController()
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = min(max(initialIndex, 0), previewable.count - 1)
        panel.makeKeyAndOrderFront(nil)
        panel.orderFrontRegardless()
    }

    func dismiss() {
        closeObserver = nil
        previewItems.withLock { $0.removeAll() }
        if QLPreviewPanel.sharedPreviewPanelExists(), let panel = QLPreviewPanel.shared() {
            if panel.dataSource as AnyObject? === self { panel.dataSource = nil }
            if panel.delegate as AnyObject? === self { panel.delegate = nil }
            if panel.isVisible { panel.orderOut(nil) }
        }
    }

    nonisolated func numberOfPreviewItems(in panel: QLPreviewPanel!) -> Int {
        previewItems.withLock { $0.count }
    }

    nonisolated func previewPanel(_ panel: QLPreviewPanel!, previewItemAt index: Int) -> (any QLPreviewItem)! {
        previewItems.withLock { items in
            items.indices.contains(index) ? items[index] : nil
        }
    }
}
