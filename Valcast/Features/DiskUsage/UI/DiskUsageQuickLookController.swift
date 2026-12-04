import AppKit
import os
@preconcurrency import QuickLookUI

/// Drives `QLPreviewPanel` for the currently selected file or folder in Disk Usage Map.
@MainActor
final class DiskUsageQuickLookController: NSObject, QLPreviewPanelDataSource, QLPreviewPanelDelegate {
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

    func toggle(path: String, title: String) {
        let url = URL(fileURLWithPath: path)
        guard FileManager.default.fileExists(atPath: path), let panel = QLPreviewPanel.shared() else {
            return
        }

        let currentURLs = previewItems.withLock { $0.map(\.url) }
        if panel.isVisible, panel.dataSource as AnyObject? === self, currentURLs == [url] {
            dismiss()
            return
        }

        previewItems.withLock { $0 = [PreviewItem(url: url, title: title)] }
        let observer = NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: panel, queue: .main
        ) { [weak self] _ in
            Task { @MainActor in self?.previewItems.withLock { $0.removeAll() } }
        }
        closeObserver = NotificationToken(observer, center: .default)
        panel.updateController()
        panel.dataSource = self
        panel.delegate = self
        panel.reloadData()
        panel.currentPreviewItemIndex = 0
        panel.makeKeyAndOrderFront(nil)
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
