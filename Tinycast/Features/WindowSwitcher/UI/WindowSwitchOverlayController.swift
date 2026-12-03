import AppKit
import SwiftUI

/// The held-chord switcher: a grid of windows that fills in with live thumbnails as they land.
@MainActor
final class WindowSwitchOverlayController {
    private typealias Metrics = WindowSwitchOverlayMetrics

    /// Its own session, so a palette mode change can never reset the rows the overlay shows.
    let session = WindowSwitchSession()
    private let model = WindowSwitchOverlayModel()
    private let settings: AppSettings
    private var panel: HUDPanel?
    private var thumbnailTask: Task<Void, Never>?
    private var release: Task<Void, Never>?
    private var appear: Task<Void, Never>?
    /// Bumped per show, so a capture that outlives its show never paints into the next one.
    private var generation = 0
    /// Last pictures per window, so a quick second switch opens on them rather than on icons.
    private var thumbnailCache: [CGWindowID: CGImage] = [:]
    private var requestedIDs: [Int: CGWindowID] = [:]
    private var pointer = WindowSwitchPointerGate(cursor: .zero)

    var onActivate: (Int) -> Void = { _ in }
    var onAllowPreviews: () -> Void = {}

    private(set) var isShowing = false

    /// Long enough to cover a run of switches, short enough that idle memory returns to baseline.
    private static let linger = Duration.seconds(10)
    private static let tapGrace = Duration.milliseconds(100)

    init(settings: AppSettings) {
        self.settings = settings
    }

    var selectedEntry: WindowSwitchEntry? {
        let entries = session.snapshot
        return entries.indices.contains(model.selection) ? entries[model.selection] : nil
    }

    func present(_ snapshot: WindowSwitchSweep.Snapshot, backwards: Bool) {
        generation += 1
        release?.cancel()
        thumbnailTask?.cancel()
        session.present(snapshot)
        let count = session.snapshot.count
        model.selection = WindowSwitchOverlayKey.initialSelection(count: count, backwards: backwards)
        model.reveal += 1
        pointer = WindowSwitchPointerGate(cursor: NSEvent.mouseLocation)
        model.showsPermissionHint = !Permissions.hasScreenRecording()
        requestedIDs = windowIDs()
        model.thumbnails = requestedIDs.compactMapValues { thumbnailCache[$0] }

        let screen = Self.screenUnderCursor()
        layOut(on: screen, count: count)
        isShowing = true
        guard let panel else { return }
        if panel.isVisible { panel.cancelFade() } else { orderFrontAfterTapGrace(panel) }
        if !model.showsPermissionHint { loadThumbnails(scale: screen?.backingScaleFactor ?? 2) }
    }

    func move(_ move: WindowSwitchGrid.Move) {
        let grid = WindowSwitchGrid(count: session.snapshot.count, columns: model.columns)
        model.selection = grid.index(from: model.selection, moving: move)
        model.reveal += 1
    }

    /// Never scrolls: revealing a tile under a still pointer would hand it the next hover.
    func hover(_ index: Int) {
        guard isShowing, pointer.allowsHover(at: NSEvent.mouseLocation) else { return }
        select(index)
    }

    func select(_ index: Int) {
        guard session.snapshot.indices.contains(index) else { return }
        model.selection = index
    }

    /// A closed window leaves at once; a quit app's windows leave when it exits.
    func removeWindow(_ handle: Int) {
        session.removeWindow(handle)
        model.thumbnails[handle] = nil
        model.selection = min(model.selection, max(0, session.snapshot.count - 1))
        model.reveal += 1
    }

    func dismiss() {
        guard isShowing else { return }
        isShowing = false
        generation += 1
        appear?.cancel()
        thumbnailTask?.cancel()
        thumbnailTask = nil
        scheduleRelease()
        panel?.fadeOut(duration: Theme.Duration.exit) { [weak self] in
            guard let self, !self.isShowing else { return }
            self.session.reset()
            self.model.thumbnails = [:]
        }
    }

    // MARK: - Thumbnails

    private func windowIDs() -> [Int: CGWindowID] {
        var ids: [Int: CGWindowID] = [:]
        for entry in session.snapshot where !entry.isMinimized {
            guard let element = session.element(for: entry.handle),
                let id = AXWindowAccess.windowID(of: element.window)
            else { continue }
            ids[entry.handle] = id
        }
        return ids
    }

    /// The selection first, then outward from it, so the tile being looked at fills first.
    private func captureOrder() -> [WindowThumbnailCapture.Request] {
        let entries = session.snapshot
        let start = model.selection
        return entries.indices
            .sorted { abs($0 - start) < abs($1 - start) }
            .compactMap { index in
                let handle = entries[index].handle
                return requestedIDs[handle].map { .init(handle: handle, windowID: $0) }
            }
    }

    private func loadThumbnails(scale: CGFloat) {
        let requests = captureOrder()
        guard !requests.isEmpty else { return }
        let box = CGSize(
            width: Metrics.thumbnail.width * scale, height: Metrics.thumbnail.height * scale)
        let generation = generation
        thumbnailTask = Task { [weak self] in
            let (stream, continuation) = AsyncStream.makeStream(
                of: WindowThumbnailCapture.Thumbnail.self)
            await withTaskGroup(of: Void.self) { group in
                group.addTask {
                    await WindowThumbnailCapture.capture(
                        requests, fittingPixels: box, into: continuation)
                }
                for await thumbnail in stream {
                    guard let self, self.accepts(thumbnail, generation: generation) else { break }
                    self.thumbnailCache[thumbnail.windowID] = thumbnail.image
                    withAnimation(Metrics.thumbnailFade) {
                        self.model.thumbnails[thumbnail.handle] = thumbnail.image
                    }
                }
                group.cancelAll()
            }
        }
    }

    /// A handle names a row only within one sweep, so the window number must still match it.
    private func accepts(_ thumbnail: WindowThumbnailCapture.Thumbnail, generation: Int) -> Bool {
        !Task.isCancelled && isShowing && generation == self.generation
            && requestedIDs[thumbnail.handle] == thumbnail.windowID
    }

    // MARK: - Panel

    private func layOut(on screen: NSScreen?, count: Int) {
        guard let screen else { return }
        let visible = screen.visibleFrame
        let tile = Metrics.tileSize
        let grid = WindowSwitchGrid(
            count: count, availableWidth: visible.width * 0.9 - Metrics.padding * 2,
            tileWidth: tile.width, spacing: Metrics.spacing, maxColumns: Metrics.maxColumns)
        model.columns = grid.columns
        let hint = model.showsPermissionHint ? Metrics.hintHeight : 0
        let roomForRows = visible.height * 0.8 - Metrics.padding * 2 - hint
        let fittingRows = Int((roomForRows + Metrics.spacing) / (tile.height + Metrics.spacing))
        let rows = CGFloat(max(1, min(grid.rows, fittingRows)))
        let columns = CGFloat(grid.columns)
        let size = CGSize(
            width: columns * tile.width + (columns - 1) * Metrics.spacing + Metrics.padding * 2,
            height: rows * tile.height + (rows - 1) * Metrics.spacing + Metrics.padding * 2 + hint)
        let origin = CGPoint(
            x: (visible.midX - size.width / 2).rounded(), y: (visible.midY - size.height / 2).rounded())
        let panel = self.panel ?? makePanel()
        panel.setFrame(CGRect(origin: origin, size: size), display: false)
    }

    private func makePanel() -> HUDPanel {
        let panel = HUDPanel(acceptsMouseEvents: true)
        let view = WindowSwitchOverlayView(
            session: session, model: model,
            onActivate: { [weak self] in self?.onActivate($0) },
            onHover: { [weak self] in self?.hover($0) },
            onAllowPreviews: { [weak self] in self?.onAllowPreviews() }
        )
        .environment(\.metrics, settings.interfaceSize.metrics)
        .motionScope()
        let host = WindowSwitchOverlayHostingView(rootView: view)
        host.sizingOptions = []
        panel.contentView = host
        self.panel = panel
        return panel
    }

    /// A quick tap switches before this ends, so the grid never flashes, as with ⌘Tab.
    private func orderFrontAfterTapGrace(_ panel: HUDPanel) {
        let generation = generation
        appear?.cancel()
        appear = Task { [weak self, weak panel] in
            try? await Task.sleep(for: Self.tapGrace)
            guard !Task.isCancelled, let self, self.isShowing, generation == self.generation
            else { return }
            panel?.alphaValue = 1
            panel?.orderFrontRegardless()
        }
    }

    private func scheduleRelease() {
        release?.cancel()
        release = Task { [weak self] in
            try? await Task.sleep(for: Self.linger)
            guard !Task.isCancelled, let self, !self.isShowing else { return }
            self.panel?.orderOut(nil)
            self.panel = nil
            self.thumbnailCache = [:]
        }
    }

    private static func screenUnderCursor() -> NSScreen? {
        let cursor = NSEvent.mouseLocation
        return NSScreen.screens.first { NSMouseInRect(cursor, $0.frame, false) } ?? NSScreen.main
    }
}

/// The panel is never key, so a tile's first click must land as a click rather than a focus.
private final class WindowSwitchOverlayHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}
