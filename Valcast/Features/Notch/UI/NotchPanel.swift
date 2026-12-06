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
    var onClosedClick: ((NSEvent.ModifierFlags) -> Void)?
    /// The file a closed-state flash offers, so a press there can drag it out.
    var closedDragFile: (() -> URL?)?
    var onDragEntered: (() -> Void)?
    var onDragExited: (() -> Void)?
    var onFilesDropped: (([URL]) -> Void)?

    private var trackingArea: NSTrackingArea?
    private var isInsideInteractive = false
    private let fileDragSource = NotchFileDragSource()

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
            if let url = closedDragFile?() {
                trackFilePress(event, url: url)
            } else {
                onClosedClick?(event.modifierFlags)
            }
            return
        }
        super.mouseDown(with: event)
    }

    /// A click answers the flash; moving a few points first drags the file out instead.
    private func trackFilePress(_ event: NSEvent, url: URL) {
        let start = event.locationInWindow
        while let next = window?.nextEvent(matching: [.leftMouseUp, .leftMouseDragged]) {
            if next.type == .leftMouseUp {
                onClosedClick?(event.modifierFlags)
                return
            }
            let location = next.locationInWindow
            if hypot(location.x - start.x, location.y - start.y) >= 4 {
                beginFileDrag(url, event: next)
                return
            }
        }
    }

    private func beginFileDrag(_ url: URL, event: NSEvent) {
        let item = NSDraggingItem(pasteboardWriter: url as NSURL)
        let point = convert(event.locationInWindow, from: nil)
        item.setDraggingFrame(
            NSRect(x: point.x - 16, y: point.y - 16, width: 32, height: 32),
            contents: NSWorkspace.shared.icon(forFile: url.path))
        beginDraggingSession(with: [item], event: event, source: fileDragSource)
    }

    override func draggingEntered(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource as AnyObject? !== fileDragSource,
            !Self.fileURLs(from: sender).isEmpty
        else { return [] }
        onDragEntered?()
        return .copy
    }

    override func draggingUpdated(_ sender: any NSDraggingInfo) -> NSDragOperation {
        guard sender.draggingSource as AnyObject? !== fileDragSource else { return [] }
        return Self.fileURLs(from: sender).isEmpty ? [] : .copy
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

/// Lets Finder move or copy a flashed file, as a drag that started in Finder would.
@MainActor
private final class NotchFileDragSource: NSObject, NSDraggingSource {
    func draggingSession(
        _ session: NSDraggingSession, sourceOperationMaskFor context: NSDraggingContext
    ) -> NSDragOperation {
        context == .outsideApplication ? [.copy, .move, .generic] : .copy
    }
}
