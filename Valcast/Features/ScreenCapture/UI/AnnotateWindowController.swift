import AppKit
import CoreImage
import SwiftUI

/// Live state for one Annotate window; persists per-tool defaults across sessions.
@MainActor
@Observable
final class AnnotateSession {
    private static let defaultsKey = "screenCaptureAnnotateToolDefaults"

    let source: CGImage
    let baseName: String
    var savedURL: URL?

    var history = AnnotateHistory()
    var activeTool: AnnotateTool = .arrow
    var toolDefaults: AnnotateToolDefaults {
        didSet { persistDefaults() }
    }
    var selectedItemID: UUID?
    var draftItem: AnnotateItem?
    var draftCropRect: CGRect?
    var showsBackgroundBar = false
    var pendingTextOrigin: CGPoint?
    var pendingText = ""
    var zoomMode: AnnotateZoomMode = .fit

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

    var activeStyle: AnnotateToolStyle {
        get { toolDefaults[activeTool] }
        set { toolDefaults[activeTool] = newValue }
    }

    func rerender() {
        rendered = AnnotateRenderer.render(
            source: source, state: history.current, extraItem: draftItem, ciContext: ciContext)
            ?? source
    }

    func commitItem(_ item: AnnotateItem, incrementCounter: Bool = false) {
        draftItem = nil
        history.commit { state in
            state.items.append(item)
            if incrementCounter { state.nextCounter += 1 }
        }
        selectedItemID = item.id
        rerender()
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

    func applyCrop() {
        guard let crop = draftCropRect?.standardized, crop.width >= 12, crop.height >= 12 else { return }
        history.commit { $0.cropRect = crop }
        draftCropRect = nil
        activeTool = .select
        rerender()
    }

    func resetCrop() {
        draftCropRect = nil
        history.commit { $0.cropRect = nil }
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
        rerender()
    }

    func redo() {
        guard history.redo() else { return }
        selectedItemID = nil
        draftItem = nil
        rerender()
    }

    func commitPendingText() {
        defer {
            pendingTextOrigin = nil
            pendingText = ""
        }
        guard let origin = pendingTextOrigin else { return }
        let trimmed = pendingText.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        let style = toolDefaults[.text]
        commitItem(AnnotateItem(kind: .text(
            origin: origin, text: trimmed, fontSize: style.fontSize,
            color: style.color, hasBackground: style.textBackground)))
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
        let width = min(max(imagePts.width + 120, 880), screen.width - 80)
        let height = min(max(imagePts.height + 160, 560), screen.height - 80)
        let origin = CGPoint(
            x: screen.midX - width / 2,
            y: screen.midY - height / 2)

        window = NSWindow(
            contentRect: NSRect(origin: origin, size: CGSize(width: width, height: height)),
            styleMask: [.titled, .closable, .miniaturizable, .resizable, .fullSizeContentView],
            backing: .buffered, defer: false)
        window.title = baseName
        window.titleVisibility = .visible
        window.titlebarAppearsTransparent = true
        window.titlebarSeparatorStyle = .none
        window.isMovableByWindowBackground = false
        window.backgroundColor = NSColor(white: 0.21, alpha: 1)
        window.minSize = NSSize(width: 780, height: 460)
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

    /// Window-scoped key monitor so single-key tool shortcuts work immediately without focus friction.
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
                session.pendingText = ""
                window.makeFirstResponder(nil)
                return true
            }
            return false
        }

        let mods = event.modifierFlags.intersection([.command, .option, .control, .shift])
        let chars = event.charactersIgnoringModifiers?.lowercased() ?? ""

        if event.keyCode == 53 {
            if session.draftCropRect != nil {
                session.draftCropRect = nil
                return true
            }
            if session.selectedItemID != nil {
                session.selectedItemID = nil
                return true
            }
            return false
        }

        if mods == .command {
            switch chars {
            case "z": session.undo(); return true
            case "c": copyFlattened(closeAfter: false); return true
            case "s": saveFlattened(); return true
            case "p": pinFlattened(); return true
            default: return false
            }
        }
        if mods == [.command, .shift], chars == "z" {
            session.redo()
            return true
        }
        if mods.isEmpty {
            if event.keyCode == 51 || event.keyCode == 117 {
                if session.selectedItemID != nil {
                    session.deleteSelected()
                    return true
                }
            }
            if let tool = AnnotateTool.allCases.first(where: { $0.shortcutKey == chars }) {
                session.activeTool = tool
                if tool != .select { session.selectedItemID = nil }
                return true
            }
        }
        return false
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
