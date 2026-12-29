import AppKit
import UniformTypeIdentifiers

@MainActor
final class AutoOptimizeCoordinator {
    private struct UndoBackup {
        let items: [(type: NSPasteboard.PasteboardType, data: Data)]
        let changeCountAfterWrite: Int
    }

    private let settings: AppSettings
    private let clipboardManager: ClipboardManager
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    private var optimizeTask: Task<Void, Never>?
    private var undoExpiryTask: Task<Void, Never>?
    private var lastUndo: UndoBackup?

    var isAutoOptimizeEnabled: Bool { settings.autoOptimizeClipboardEnabled }

    init(
        settings: AppSettings, clipboardManager: ClipboardManager,
        paletteCoordinator: PaletteCoordinator, core: AppCore
    ) {
        self.settings = settings
        self.clipboardManager = clipboardManager
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    func start() {
        clipboardManager.onImageCaptured = { [weak self] data, changeCount in
            self?.handleCapturedImage(data, changeCount: changeCount)
        }
    }

    func toggleAutoOptimize() {
        settings.autoOptimizeClipboardEnabled.toggle()
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(
            settings.autoOptimizeClipboardEnabled
                ? String(localized: "Auto-Optimize Clipboard Enabled")
                : String(localized: "Auto-Optimize Clipboard Disabled"),
            tone: settings.autoOptimizeClipboardEnabled ? .success : .neutral)
    }

    func optimizeClipboardNow() {
        let pb = NSPasteboard.general
        if let types = pb.types, !Set(types).isDisjoint(with: ClipboardManager.sensitiveTypes) {
            paletteCoordinator.hidePalette(restoreFocus: true)
            core.showMessage(String(localized: "Skipped sensitive clipboard content"), tone: .neutral)
            return
        }
        guard let type = pb.availableType(from: [.png, .tiff]),
            let data = pb.data(forType: type)
        else {
            paletteCoordinator.hidePalette(restoreFocus: true)
            core.showMessage(String(localized: "No image on the clipboard to optimize"), tone: .neutral)
            return
        }
        let changeCount = pb.changeCount
        paletteCoordinator.hidePalette(restoreFocus: true)
        runOptimization(data: data, expectedChangeCount: changeCount, manual: true)
    }

    private func handleCapturedImage(_ data: Data, changeCount: Int) {
        guard settings.autoOptimizeClipboardEnabled,
            MediaOptimizationPolicy.shouldAttempt(byteCount: data.count)
        else { return }
        runOptimization(data: data, expectedChangeCount: changeCount, manual: false)
    }

    private func runOptimization(data: Data, expectedChangeCount: Int, manual: Bool) {
        optimizeTask?.cancel()
        optimizeTask = Task { [weak self] in
            let result = await MediaOptimizerService.optimizeImageData(data)
            guard !Task.isCancelled, let self else { return }
            let pb = NSPasteboard.general
            guard pb.changeCount == expectedChangeCount else { return }
            guard let result else {
                if manual {
                    self.core.showMessage(
                        String(localized: "Clipboard image is already compact"), tone: .neutral)
                }
                return
            }
            let snapshot = Self.snapshotPasteboard(pb)
            let auxiliary = snapshot.filter {
                $0.type != .png && $0.type != .tiff
                    && $0.type != NSPasteboard.PasteboardType(UTType.jpeg.identifier)
                    && $0.type != ClipboardManager.internalType
            }
            let afterWrite = self.writeToPasteboard(
                primary: (NSPasteboard.PasteboardType(result.utTypeIdentifier), result.data),
                auxiliary: auxiliary)
            self.storeUndo(UndoBackup(items: snapshot, changeCountAfterWrite: afterWrite))
            self.core.showMessage(
                result.outcome.hudSummary(),
                tone: .success,
                actionTitle: String(localized: "Undo")
            ) { [weak self] in
                self?.undoLastOptimization()
            }
        }
    }

    func undoLastOptimization() {
        guard let backup = lastUndo else { return }
        clearUndo()
        let pb = NSPasteboard.general
        guard pb.changeCount == backup.changeCountAfterWrite else {
            core.showMessage(String(localized: "Clipboard changed since optimization"), tone: .neutral)
            return
        }
        pb.clearContents()
        for entry in backup.items where entry.type != ClipboardManager.internalType {
            pb.setData(entry.data, forType: entry.type)
        }
        pb.setData(Data(), forType: ClipboardManager.internalType)
        clipboardManager.synchronizeAfterValcastPasteboardMutation(changeCount: pb.changeCount)
        core.showMessage(String(localized: "Restored Original Image"), tone: .neutral)
    }

    private func storeUndo(_ backup: UndoBackup) {
        undoExpiryTask?.cancel()
        lastUndo = backup
        undoExpiryTask = Task { [weak self] in
            try? await Task.sleep(for: .seconds(Theme.Duration.actionableHUD + 2))
            guard !Task.isCancelled else { return }
            self?.clearUndo()
        }
    }

    private func clearUndo() {
        undoExpiryTask?.cancel()
        undoExpiryTask = nil
        lastUndo = nil
    }

    private static func snapshotPasteboard(
        _ pb: NSPasteboard
    ) -> [(type: NSPasteboard.PasteboardType, data: Data)] {
        (pb.types ?? []).compactMap { type in
            pb.data(forType: type).map { (type, $0) }
        }
    }

    @discardableResult
    private func writeToPasteboard(
        primary: (type: NSPasteboard.PasteboardType, data: Data),
        auxiliary: [(type: NSPasteboard.PasteboardType, data: Data)]
    ) -> Int {
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setData(primary.data, forType: primary.type)
        for entry in auxiliary {
            pb.setData(entry.data, forType: entry.type)
        }
        pb.setData(Data(), forType: ClipboardManager.internalType)
        clipboardManager.synchronizeAfterValcastPasteboardMutation(changeCount: pb.changeCount)
        return pb.changeCount
    }
}
