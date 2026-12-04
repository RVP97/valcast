import AppKit
import SwiftUI

/// Borderless, non-activating panel anchored over the screen's top centre; never steals focus.
@MainActor
final class NotchPanel: NSPanel {
    init(contentRect: NSRect, allowsFullScreen: Bool) {
        super.init(
            contentRect: contentRect,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        level = .notch
        applyFullScreenBehavior(allowsFullScreen)
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    func applyFullScreenBehavior(_ allowsFullScreen: Bool) {
        var behavior: NSWindow.CollectionBehavior = [.canJoinAllSpaces, .stationary, .ignoresCycle]
        if allowsFullScreen { behavior.insert(.fullScreenAuxiliary) }
        collectionBehavior = behavior
    }
}

/// Hosting view with tight silhouette hit-testing, hover tracking, and file drag-and-drop.
@MainActor
final class NotchHostingView<Content: View>: NSHostingView<Content> {
    var interactiveRect: NSRect = .zero
    var isExpanded = false

    var onMouseEntered: (() -> Void)?
    var onMouseExited: (() -> Void)?
    var onClosedClick: (() -> Void)?
    var onDragEntered: (() -> Void)?
    var onDragExited: (() -> Void)?
    var onFilesDropped: (([URL]) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var isInsideInteractive = false

    required init(rootView: Content) {
        super.init(rootView: rootView)
        // Prevent SwiftUI from resizing or re-invalidating safe areas during panel frame morphs.
        sizingOptions = []
        safeAreaRegions = []
        registerForDraggedTypes([.fileURL])
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) is not supported")
    }

    override func acceptsFirstMouse(for event: NSEvent?) -> Bool {
        true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: .zero,
            options: [.mouseEnteredAndExited, .mouseMoved, .activeAlways, .inVisibleRect],
            owner: self,
            userInfo: nil)
        addTrackingArea(area)
        trackingArea = area
    }

    override func hitTest(_ point: NSPoint) -> NSView? {
        guard interactiveRect.contains(point) else { return nil }
        return super.hitTest(point)
    }

    override func mouseEntered(with event: NSEvent) {
        updateHover(for: event)
        super.mouseEntered(with: event)
    }

    override func mouseMoved(with event: NSEvent) {
        updateHover(for: event)
        super.mouseMoved(with: event)
    }

    override func mouseExited(with event: NSEvent) {
        if isInsideInteractive {
            isInsideInteractive = false
            onMouseExited?()
        }
        super.mouseExited(with: event)
    }

    override func mouseDown(with event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        if !isExpanded, interactiveRect.contains(local) {
            onClosedClick?()
            return
        }
        super.mouseDown(with: event)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard !Self.fileURLs(from: sender).isEmpty else { return [] }
        onDragEntered?()
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        Self.fileURLs(from: sender).isEmpty ? [] : .copy
    }

    override func draggingExited(_ sender: (any NSDraggingInfo)?) {
        onDragExited?()
    }

    override func performDragOperation(_ sender: any NSDraggingInfo) -> Bool {
        let urls = Self.fileURLs(from: sender)
        guard !urls.isEmpty else { return false }
        onFilesDropped?(urls)
        return true
    }

    private func updateHover(for event: NSEvent) {
        let local = convert(event.locationInWindow, from: nil)
        let inside = interactiveRect.contains(local)
        guard inside != isInsideInteractive else { return }
        isInsideInteractive = inside
        if inside {
            onMouseEntered?()
        } else {
            onMouseExited?()
        }
    }

    private static func fileURLs(from info: any NSDraggingInfo) -> [URL] {
        let objects = info.draggingPasteboard.readObjects(
            forClasses: [NSURL.self],
            options: [.urlReadingFileURLsOnly: true])
        return (objects as? [URL])?.filter(\.isFileURL) ?? []
    }
}
