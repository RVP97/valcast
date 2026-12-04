import AppKit
import CoreImage
import SwiftUI

/// Live state for one Annotate window; persists per-tool defaults across sessions.
@MainActor
@Observable
final class AnnotateSession {
    private static let defaultsKey = "screenCaptureAnnotateToolDefaults"

    var source: CGImage
    let baseName: String
    var savedURL: URL?

    var history = AnnotateHistory()
    var activeTool: AnnotateTool = .arrow
    var toolDefaults: AnnotateToolDefaults {
        didSet { persistDefaults() }
    }
    var selectedItemID: UUID?
    var draftItem: AnnotateItem?
    /// When dragging or resizing an existing item, hide its committed copy to avoid ghosting.
    var replacingItemID: UUID?
    var draftCropRect: CGRect?
    var cropAspectRatio: AnnotateAspectRatio = .auto
    var showsBackgroundBar = false
    var pendingTextOrigin: CGPoint?
    var pendingTextEditingID: UUID?
    var pendingText = ""
    var zoomMode: AnnotateZoomMode = .fit
    private(set) var renderToken = 0

    /// Cached rendered image updated whenever annotations, draft, crop or background change.
    private(set) var rendered: CGImage
    @ObservationIgnored private let ciContext = CIContext(options: [.useSoftwareRenderer: false])

    init(source: CGImage, baseName: String, savedURL: URL?) {
        self.source = source
        self.baseName = baseName
        self.savedURL = savedURL
        if let data = UserDefaults.standard.data(forKey: Self.defaultsKey),
            let decoded = try? JSONDecoder().decode(AnnotateToolDefaults.self, from: data)
        {
            toolDefaults = decoded
        } else {
            toolDefaults = AnnotateToolDefaults()
        }
        rendered = source
        rerender()
    }

    var state: AnnotateState { history.current }

    var selectedItem: AnnotateItem? {
        guard let selectedItemID else { return nil }
        return state.items.first(where: { $0.id == selectedItemID })
    }

    /// The tool whose inspector controls should show: follows the selected item when in Select mode.
    var inspectorTool: AnnotateTool {
        if let selectedItem { return selectedItem.associatedTool }
        return activeTool
    }

    var activeStyle: AnnotateToolStyle {
        get {
            if let selectedItem {
                return selectedItem.extractStyle(into: toolDefaults[selectedItem.associatedTool])
            }
            return toolDefaults[activeTool]
        }
        set {
            let tool = inspectorTool
            toolDefaults[tool] = newValue
            if let selID = selectedItemID {
                history.commit { state in
                    guard let index = state.items.firstIndex(where: { $0.id == selID }) else { return }
                    state.items[index] = state.items[index].applyingStyle(newValue)
                }
                rerender()
            }
        }
    }

    func rerender() {
        rendered = AnnotateRenderer.render(
            source: source,
            state: history.current,
            extraItem: draftItem,
            replacingItemID: replacingItemID,
            ciContext: ciContext)
            ?? source
        renderToken &+= 1
    }

    func selectItem(_ id: UUID?) {
        selectedItemID = id
        if let item = selectedItem {
            toolDefaults[item.associatedTool] = item.extractStyle(into: toolDefaults[item.associatedTool])
        }
    }

    func commitItem(_ item: AnnotateItem, incrementCounter: Bool = false) {
        draftItem = nil
        replacingItemID = nil
        history.commit { state in
            state.items.append(item)
            if incrementCounter { state.nextCounter += 1 }
        }
        selectedItemID = item.id
        rerender()
    }

    func commitReplacedItem(id: UUID, updated: AnnotateItem) {
        draftItem = nil
        replacingItemID = nil
        history.commit { state in
            guard let index = state.items.firstIndex(where: { $0.id == id }) else { return }
            state.items[index] = updated
        }
        selectedItemID = id
        rerender()
    }

    func duplicateSelected() {
        guard let item = selectedItem else { return }
        let shifted = item.translated(by: CGSize(width: 24, height: 24))
        let copy = AnnotateItem(
            kind: shifted.kind, arrowStyle: item.arrowStyle, textStyle: item.textStyle)
        commitItem(copy)
    }

    func deleteSelected() {
        guard let selectedItemID else { return }
        history.commit { state in
            state.items.removeAll { $0.id == selectedItemID }
        }
        self.selectedItemID = nil
        rerender()
    }

    func translateSelected(by delta: CGSize) {
        guard let selectedItemID, abs(delta.width) > 0.2 || abs(delta.height) > 0.2 else { return }
        history.commit { state in
            guard let index = state.items.firstIndex(where: { $0.id == selectedItemID }) else { return }
            state.items[index] = state.items[index].translated(by: delta)
        }
        rerender()
    }

    func beginCropMode() {
        commitPendingText()
        selectedItemID = nil
        activeTool = .crop
        draftCropRect = state.cropRect ?? CGRect(x: 0, y: 0, width: source.width, height: source.height)
    }

    func cancelCrop() {
        draftCropRect = nil
        activeTool = .select
        rerender()
    }

    func applyCrop() {
        guard let crop = draftCropRect?.standardized, crop.width >= 12, crop.height >= 12 else {
            cancelCrop()
            return
        }
        let full = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        let isFull = abs(crop.minX) < 1 && abs(crop.minY) < 1
            && abs(crop.width - full.width) < 1 && abs(crop.height - full.height) < 1
        history.commit { $0.cropRect = isFull ? nil : crop }
        draftCropRect = nil
        activeTool = .select
        rerender()
    }

    func resetCrop() {
        draftCropRect = CGRect(x: 0, y: 0, width: source.width, height: source.height)
        cropAspectRatio = .auto
        history.commit { $0.cropRect = nil }
        rerender()
    }

    func rotateImageClockwise() {
        guard let rotated = AnnotateRenderer.rotatedClockwise(source) else { return }
        source = rotated
        history = AnnotateHistory()
        selectedItemID = nil
        draftCropRect = activeTool == .crop
            ? CGRect(x: 0, y: 0, width: rotated.width, height: rotated.height) : nil
        rerender()
    }

    func flipImageHorizontal() {
        guard let flipped = AnnotateRenderer.flippedHorizontal(source) else { return }
        source = flipped
        history = AnnotateHistory()
        selectedItemID = nil
        draftCropRect = activeTool == .crop
            ? CGRect(x: 0, y: 0, width: flipped.width, height: flipped.height) : nil
        rerender()
    }

    func updateBackground(_ mutate: (inout AnnotateBackgroundStyle) -> Void) {
        history.commit { mutate(&$0.background) }
        rerender()
    }

    func undo() {
        guard history.undo() else { return }
        selectedItemID = nil
        draftItem = nil
        replacingItemID = nil
        rerender()
    }

    func redo() {
        guard history.redo() else { return }
        selectedItemID = nil
        draftItem = nil
        replacingItemID = nil
        rerender()
    }

    func beginTextEdit(at origin: CGPoint, editingID: UUID?, initialText: String) {
        pendingTextOrigin = origin
        pendingTextEditingID = editingID
        pendingText = initialText
    }

    func commitPendingText() {
        let origin = pendingTextOrigin
        let editingID = pendingTextEditingID
        let raw = pendingText
        pendingTextOrigin = nil
        pendingTextEditingID = nil
        pendingText = ""
        guard let origin else { return }
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            if let editingID {
                history.commit { state in state.items.removeAll { $0.id == editingID } }
                selectedItemID = nil
                rerender()
            }
            return
        }
        let style = toolDefaults[.text]
        let hasBG = style.textStyle == .pill || style.textStyle == .box
        if let editingID, let existing = state.items.first(where: { $0.id == editingID }) {
            let updated = AnnotateItem(
                id: editingID,
                kind: .text(
                    origin: origin, text: trimmed, fontSize: style.fontSize,
                    color: style.color, hasBackground: hasBG),
                arrowStyle: existing.arrowStyle,
                textStyle: style.textStyle)
            commitReplacedItem(id: editingID, updated: updated)
        } else {
            commitItem(AnnotateItem(
                kind: .text(
                    origin: origin, text: trimmed, fontSize: style.fontSize,
                    color: style.color, hasBackground: hasBG),
                textStyle: style.textStyle))
        }
    }

    func flattenPNG() -> Data? {
        guard let image = AnnotateRenderer.render(
            source: source, state: history.current, ciContext: ciContext)
        else { return nil }
        return AnnotateRenderer.pngData(for: image)
    }

    private func persistDefaults() {
        guard let data = try? JSONEncoder().encode(toolDefaults) else { return }
        UserDefaults.standard.set(data, forKey: Self.defaultsKey)
    }
}

enum AnnotateZoomMode: Equatable, Hashable {
    case fit
    case scale(CGFloat)

    var label: String {
        switch self {
        case .fit: "Fit"
        case .scale(let factor): "\(Int(round(factor * 100)))%"
        }
    }
}

/// Manages open Annotate editor windows; releases image memory as soon as a window closes.
@MainActor
final class AnnotateWindowController: NSObject, NSWindowDelegate {
    struct Actions {
        let onCopy: (Data) -> Void
        let onSave: (Data, String, URL?) async -> URL?
        let onPin: (CGImage, Data, String, URL?) -> Void
        let onCopyText: (Data) -> Void
        let onClose: (AnnotateWindowController) -> Void
    }

    let window: NSWindow
    private let session: AnnotateSession
    private let actions: Actions
    private var keyMonitor: Any?
    private var dragScratchDir: URL?

    init(source: CGImage, baseName: String, savedURL: URL?, metrics: InterfaceMetrics, actions: Actions) {
        self.session = AnnotateSession(source: source, baseName: baseName, savedURL: savedURL)
        self.actions = actions

        let screen = NSScreen.main?.visibleFrame ?? CGRect(x: 0, y: 0, width: 1440, height: 900)
        let imagePts = CGSize(
            width: CGFloat(source.width) / (NSScreen.main?.backingScaleFactor ?? 2),
            height: CGFloat(source.height) / (NSScreen.main?.backingScaleFactor ?? 2))
        let width = min(max(imagePts.width + 160, 960), screen.width - 80)
        let height = min(max(imagePts.height + 160, 600), screen.height - 80)
        let origin = CGPoint(
            x: screen.midX - width / 2,
            y: screen.midY - height / 2)

        window = NSWindow(
            contentRect: NSRect(origin: origin, size: CGSize(width: width, height: height)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = baseName
        window.titleVisibility = .hidden
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = false
        window.backgroundColor = NSColor(white: 0.21, alpha: 1)
        window.minSize = NSSize(width: 820, height: 480)
        window.isReleasedWhenClosed = false
        super.init()
        window.delegate = self

        let root = AnnotateEditorView(
            session: session,
            onCopy: { [weak self] closeAfter in self?.copyFlattened(closeAfter: closeAfter) },
            onSave: { [weak self] in self?.saveFlattened() },
            onPin: { [weak self] in self?.pinFlattened() },
            onCopyText: { [weak self] in self?.copyTextFlattened() },
            onShare: { [weak self] in self?.shareFlattened() },
            makeDragURL: { [weak self] in self?.makeDragURL() }
        )
        .environment(\.metrics, metrics)
        .motionScope()
        let hosting = NSHostingController(rootView: root)
        hosting.sizingOptions = []
        window.contentViewController = hosting
        window.setContentSize(CGSize(width: width, height: height))
        installKeyMonitor()
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        window.makeKeyAndOrderFront(nil)
    }

    func windowWillClose(_ notification: Notification) {
        if let keyMonitor {
            NSEvent.removeMonitor(keyMonitor)
            self.keyMonitor = nil
        }
        if let dir = dragScratchDir {
            try? FileManager.default.removeItem(at: dir)
            dragScratchDir = nil
        }
        actions.onClose(self)
    }

    /// Window-scoped key monitor so single-key tool shortcuts, arrows, and undo work seamlessly.
    private func installKeyMonitor() {
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
            guard let self, self.window.isKeyWindow else { return event }
            return self.handleKeyDown(event) ? nil : event
        }
    }

    private func handleKeyDown(_ event: NSEvent) -> Bool {
        if window.firstResponder is NSTextView {
            if event.keyCode == 53 {
                session.pendingTextOrigin = nil
                session.pendingTextEditingID = nil
                session.pendingText = ""
                window.makeFirstResponder(nil)
                return true
            }
            return false
        }

        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 53 {
            if session.activeTool == .crop {
                session.cancelCrop()
                return true
            }
            if session.selectedItemID != nil {
                session.selectedItemID = nil
                return true
            }
            return false
        }

        if event.keyCode == 36 || event.keyCode == 76 {
            if session.activeTool == .crop {
                session.applyCrop()
                return true
            }
        }

        if mods == .command {
            switch chars {
            case "z": session.undo(); return true
            case "c": copyFlattened(closeAfter: false); return true
            case "s": saveFlattened(); return true
            case "p": pinFlattened(); return true
            case "d": session.duplicateSelected(); return true
            case "0": session.zoomMode = .fit; return true
            case "+", "=": stepZoom(1.25); return true
            case "-": stepZoom(0.8); return true
            default: return false
            }
        }
        if mods == [.command, .shift], chars == "z" {
            session.redo()
            return true
        }

        // Arrow keys nudge the selected annotation by 1px (Shift+Arrow by 10px).
        if session.selectedItemID != nil, mods.isEmpty || mods == .shift {
            let step: CGFloat = mods == .shift ? 10 : 1
            switch event.keyCode {
            case 123: session.translateSelected(by: CGSize(width: -step, height: 0)); return true
            case 124: session.translateSelected(by: CGSize(width: step, height: 0)); return true
            case 125: session.translateSelected(by: CGSize(width: 0, height: step)); return true
            case 126: session.translateSelected(by: CGSize(width: 0, height: -step)); return true
            default: break
            }
        }

        if mods.isEmpty {
            if event.keyCode == 51 || event.keyCode == 117 {
                if session.selectedItemID != nil {
                    session.deleteSelected()
                    return true
                }
            }
            if let tool = AnnotateTool.allCases.first(where: { $0.shortcutKey == chars }) {
                if tool == .crop {
                    session.beginCropMode()
                } else {
                    session.draftCropRect = nil
                    session.activeTool = tool
                    if tool != .select { session.selectedItemID = nil }
                }
                return true
            }
        }
        return false
    }

    private func stepZoom(_ multiplier: CGFloat) {
        let base: CGFloat
        switch session.zoomMode {
        case .fit: base = 1.0
        case .scale(let s): base = s
        }
        session.zoomMode = .scale(min(max(base * multiplier, 0.25), 3.0))
    }

    private func copyFlattened(closeAfter: Bool) {
        session.commitPendingText()
        guard let png = session.flattenPNG() else { return }
        actions.onCopy(png)
        if closeAfter { window.close() }
    }

    private func saveFlattened() {
        session.commitPendingText()
        guard let png = session.flattenPNG() else { return }
        let baseName = session.baseName
        let existing = session.savedURL
        Task { [weak self] in
            let url = await self?.actions.onSave(png, baseName, existing)
            if let url { self?.session.savedURL = url }
        }
    }

    private func pinFlattened() {
        session.commitPendingText()
        guard let png = session.flattenPNG() else { return }
        let image = session.rendered
        actions.onPin(image, png, session.baseName, session.savedURL)
        window.close()
    }

    private func copyTextFlattened() {
        session.commitPendingText()
        guard let png = session.flattenPNG() else { return }
        actions.onCopyText(png)
    }

    private func shareFlattened() {
        guard let url = makeDragURL(), let contentView = window.contentView else { return }
        let picker = NSSharingServicePicker(items: [url])
        let anchor = NSRect(x: contentView.bounds.maxX - 140, y: 44, width: 1, height: 1)
        picker.show(relativeTo: anchor, of: contentView, preferredEdge: .minY)
    }

    private func makeDragURL() -> URL? {
        session.commitPendingText()
        guard let png = session.flattenPNG() else { return nil }
        let dir = dragScratchDir ?? FileManager.default.temporaryDirectory
            .appendingPathComponent("valcast-annotate-\(UUID().uuidString)", isDirectory: true)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        dragScratchDir = dir
        let fileURL = dir.appendingPathComponent("\(session.baseName).png")
        try? png.write(to: fileURL, options: .atomic)
        return fileURL
    }
}
