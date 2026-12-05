import AppKit
import SwiftUI
import Foundation

/// Owns all floating shelves, their monitors, menu bar item, Quick Look panel and item actions.
@MainActor
@Observable
final class ShelfCoordinator {
    static let commands: Set<CommandID> = [
        .newShelf,
        .newShelfFromClipboard,
        .newShelfFromFinder,
        .showShelves,
        .closeAllShelves
    ]

    let store: ShelfStore
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore

    @ObservationIgnored let quickLookController = ShelfQuickLookController()
    @ObservationIgnored private var controllers: [UUID: ShelfWindowController] = [:]
    @ObservationIgnored private var frontmostShelfID: UUID?
    @ObservationIgnored private var menuBarController: ShelfMenuBarController?
    @ObservationIgnored private var shakeMonitor: ShelfShakeMonitor?
    @ObservationIgnored private var activeTasks: [UUID: Task<Void, Never>] = [:]
    /// A shelf summoned mid-drag closes automatically if the drag finishes without a drop.
    @ObservationIgnored private var transientSummonedShelfID: UUID?
    @ObservationIgnored private var transientDragWatchdog: Task<Void, Never>?

    init(
        store: ShelfStore,
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.store = store
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    var enabledInstantActions: [ShelfInstantActionID] {
        ShelfInstantActionID.decode(from: settings.shelfInstantActions)
    }

    // MARK: - Lifecycle & enablement

    func applyEnabled() {
        appIndex.setCommandsVisible(Self.commands, settings.shelfEnabled)
        applyMenuBarItem()
        applyShakeMonitor()

        guard settings.shelfEnabled else {
            teardownAll()
            return
        }

        store.loadIfNeeded()
        for shelf in store.openShelves where controllers[shelf.id] == nil {
            openWindow(for: shelf, near: shelf.origin.map { CGPoint(x: $0.x, y: $0.y) })
        }
    }

    func applyMenuBarItem() {
        let shouldShow = settings.shelfEnabled && settings.shelfShowsInMenuBar
        if shouldShow, menuBarController == nil {
            menuBarController = ShelfMenuBarController(coordinator: self)
        } else if !shouldShow, let existing = menuBarController {
            existing.remove()
            menuBarController = nil
        }
    }

    func applyShakeMonitor() {
        let shouldRun = settings.shelfEnabled && settings.shelfShakeToSummon
        if shouldRun {
            if shakeMonitor == nil {
                let monitor = ShelfShakeMonitor { [weak self] location in
                    self?.handleShakeDetected(at: location)
                }
                monitor.onDragEnded = { [weak self] in
                    self?.scheduleTransientDismissIfEmpty()
                }
                shakeMonitor = monitor
            }
            shakeMonitor?.update(
                enabled: true,
                sensitivity: settings.shelfShakeSensitivity,
                requiredModifier: settings.shelfShakeModifier
            )
        } else {
            shakeMonitor?.stop()
            shakeMonitor = nil
        }
    }

    /// Full zero-overhead teardown whenever Shelf is toggled off.
    private func teardownAll() {
        transientDragWatchdog?.cancel()
        transientDragWatchdog = nil
        transientSummonedShelfID = nil
        for task in activeTasks.values { task.cancel() }
        activeTasks.removeAll()
        quickLookController.dismiss()
        for controller in controllers.values { controller.close() }
        controllers.removeAll()
        frontmostShelfID = nil
        ShelfThumbnailCache.purgePreviews()
        if core.palette.mode == .shelves {
            core.palette.prepare(mode: .launcher)
        }
        store.unload()
    }

    // MARK: - Public cross-feature API (used by Notch and launcher commands)

    @discardableResult
    func newShelf(with items: [ShelfItem] = [], at point: CGPoint? = nil) -> UUID {
        guard settings.shelfEnabled else {
            core.showMessage(String(localized: "Enable Shelf in Settings first"), tone: .neutral)
            return UUID()
        }
        store.loadIfNeeded()
        let shelf = store.createShelf(items: items, layoutMode: settings.shelfDefaultLayout)
        openWindow(for: shelf, near: point ?? NSEvent.mouseLocation)
        frontmostShelfID = shelf.id
        return shelf.id
    }

    @discardableResult
    func newShelf(withURLs urls: [URL], at point: CGPoint? = nil) -> UUID {
        let items = urls.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
        return newShelf(with: items, at: point)
    }

    func addToFrontmostShelf(_ items: [ShelfItem]) {
        guard settings.shelfEnabled, !items.isEmpty else { return }
        store.loadIfNeeded()
        if let targetID = resolvedFrontmostShelfID() {
            store.appendItems(items, to: targetID)
            controllers[targetID]?.show()
        } else {
            newShelf(with: items)
        }
    }

    func addToFrontmostShelf(urls: [URL]) {
        let items = urls.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
        addToFrontmostShelf(items)
    }

    // MARK: - Summoning & Commands

    func newShelfFromPalette() {
        dismissPaletteIfVisible()
        newShelf()
    }

    func newShelfFromClipboard() {
        guard settings.shelfEnabled else { return }
        dismissPaletteIfVisible()
        store.loadIfNeeded()
        let items = ShelfDropIngestor.items(
            from: .general, stagingDirectory: store.stagingDirectory)
        guard !items.isEmpty else {
            core.showMessage(String(localized: "Clipboard is empty"), tone: .neutral)
            return
        }
        newShelf(with: items)
    }

    func newShelfFromFinderSelection() {
        guard settings.shelfEnabled else { return }
        dismissPaletteIfVisible()
        store.loadIfNeeded()
        Task { [weak self] in
            let urls = await ShelfFinderReader.selectedURLs()
            guard let self, self.settings.shelfEnabled else { return }
            let items = urls.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
            guard !items.isEmpty else {
                self.core.showMessage(String(localized: "No Finder selection found"), tone: .neutral)
                return
            }
            self.newShelf(with: items)
        }
    }

    func showShelvesScreen() {
        guard settings.shelfEnabled else { return }
        store.loadIfNeeded()
        if paletteCoordinator.isVisible {
            core.palette.push(mode: .shelves)
        } else {
            paletteCoordinator.showPalette(mode: .shelves)
        }
    }

    func closeAllShelves() {
        let ids = store.openShelves.map(\.id)
        for id in ids {
            closeShelf(id: id, force: true)
        }
    }

    func focusShelf(id: UUID) {
        controllers[id]?.focus()
    }

    func focusFromPalette(id: UUID) {
        dismissPaletteIfVisible()
        focusShelf(id: id)
    }

    func reopenShelf(id: UUID) {
        guard settings.shelfEnabled else { return }
        store.loadIfNeeded()
        guard let shelf = store.reopenRecentShelf(id: id) else { return }
        openWindow(for: shelf, near: shelf.origin.map { CGPoint(x: $0.x, y: $0.y) })
        controllers[shelf.id]?.focus()
    }

    func reopenFromPalette(id: UUID) {
        dismissPaletteIfVisible()
        reopenShelf(id: id)
    }

    func forgetRecentShelf(id: UUID) {
        store.removeRecentClosed(id: id)
    }

    func openSettings() {
        core.settingsCoordinator.showSettings(tab: .shelf)
    }

    func noteShelfFocused(_ shelfID: UUID) {
        frontmostShelfID = shelfID
    }

    func recordShelfOrigin(_ origin: NSPoint, for shelfID: UUID) {
        clearTransientSummoned(ifMatches: shelfID)
        store.updateShelf(id: shelfID) { shelf in
            shelf.origin = ShelfPoint(x: Double(origin.x), y: Double(origin.y))
        }
    }

    // MARK: - Shelf state mutations

    func toggleExpanded(shelfID: UUID) {
        let morph = ShelfChrome.morph(
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        withAnimation(morph) {
            store.updateShelf(id: shelfID) { $0.isExpanded.toggle() }
        }
        syncWindowSize(for: shelfID)
    }

    func toggleLayout(shelfID: UUID) {
        let morph = ShelfChrome.morph(
            reduceMotion: NSWorkspace.shared.accessibilityDisplayShouldReduceMotion)
        withAnimation(morph) {
            store.updateShelf(id: shelfID) { shelf in
                shelf.layoutMode = shelf.layoutMode == .list ? .grid : .list
            }
        }
        syncWindowSize(for: shelfID)
    }

    func syncWindowSize(for shelfID: UUID, animated: Bool = true) {
        guard let shelf = store.shelf(id: shelfID), let controller = controllers[shelfID] else { return }
        let actionCount = enabledInstantActions.count
        let showsTray = controller.state.isDragHovering && controller.state.isInstantActionsExpanded && actionCount > 0
        let showsTrigger = controller.state.isDragHovering && !showsTray && actionCount > 0
        controller.updateSize(
            for: shelf,
            showsInstantTrigger: showsTrigger,
            showsInstantTray: showsTray,
            instantActionCount: actionCount,
            animated: animated
        )
    }

    func togglePinned(shelfID: UUID) {
        clearTransientSummoned(ifMatches: shelfID)
        store.updateShelf(id: shelfID) { $0.isPinned.toggle() }
    }

    func setColorTag(_ tag: ShelfColorTag, for shelfID: UUID) {
        store.updateShelf(id: shelfID) { $0.colorTag = tag }
    }

    func addClipboardItems(to shelfID: UUID) {
        let items = ShelfDropIngestor.items(from: .general, stagingDirectory: store.stagingDirectory)
        guard !items.isEmpty else {
            core.showMessage(String(localized: "Clipboard is empty"), tone: .neutral)
            return
        }
        store.appendItems(items, to: shelfID)
    }

    func addFinderSelection(to shelfID: UUID) {
        Task { [weak self] in
            let urls = await ShelfFinderReader.selectedURLs()
            guard let self, self.settings.shelfEnabled else { return }
            let items = urls.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
            guard !items.isEmpty else {
                self.core.showMessage(String(localized: "No Finder selection found"), tone: .neutral)
                return
            }
            self.store.appendItems(items, to: shelfID)
        }
    }

    func removeItems(ids: Set<UUID>, from shelfID: UUID) {
        store.removeItems(ids: ids, from: shelfID)
    }

    func removeSelectedItems(shelfID: UUID, selectedIDs: Set<UUID>) {
        guard !selectedIDs.isEmpty else { return }
        store.removeItems(ids: selectedIDs, from: shelfID)
    }

    func clearShelf(id: UUID) {
        store.clearShelf(id: id)
    }

    func undo() {
        guard let undone = store.popUndo() else { return }
        if case .closedShelf(let shelf) = undone, controllers[shelf.id] == nil {
            openWindow(for: shelf, near: shelf.origin.map { CGPoint(x: $0.x, y: $0.y) })
        }
    }

    func requestCloseShelf(id: UUID) {
        guard let shelf = store.shelf(id: id) else { return }
        if ShelfClosePolicy.needsConfirmation(for: shelf) {
            Task { [weak self] in
                guard let self else { return }
                let confirmed = await self.core.confirm(
                    title: String(localized: "Close Shelf?"),
                    message: String(
                        localized: "This shelf still holds items that haven’t been dragged out. You can reopen it anytime from Recently Closed."),
                    symbol: "tray.2.fill",
                    confirmTitle: String(localized: "Close Shelf"),
                    tone: .neutral,
                    confirmRole: .standard
                )
                guard confirmed else { return }
                self.closeShelf(id: id, force: true)
            }
            return
        }
        closeShelf(id: id, force: true)
    }

    func closeShelf(id: UUID, force: Bool = false) {
        guard force || store.shelf(id: id).map({ !ShelfClosePolicy.needsConfirmation(for: $0) }) == true else {
            requestCloseShelf(id: id)
            return
        }
        clearTransientSummoned(ifMatches: id)
        activeTasks[id]?.cancel()
        activeTasks.removeValue(forKey: id)
        controllers[id]?.close()
        controllers.removeValue(forKey: id)
        if frontmostShelfID == id {
            frontmostShelfID = controllers.keys.first
        }
        store.closeShelf(id: id)
        if controllers.isEmpty {
            ShelfThumbnailCache.purgePreviews()
        }
    }

    // MARK: - Drag in & drag out

    func handleMenuBarDrop(_ info: NSDraggingInfo) -> Bool {
        guard settings.shelfEnabled else { return false }
        let dropPoint = NSEvent.mouseLocation
        ShelfDropIngestor.ingest(draggingInfo: info, stagingDirectory: store.stagingDirectory) {
            [weak self] items in
            guard let self, !items.isEmpty else { return }
            self.newShelf(with: items, at: dropPoint)
        }
        return true
    }

    func handleDrop(
        _ info: NSDraggingInfo,
        into shelfID: UUID,
        instantAction: ShelfInstantActionID?
    ) -> Bool {
        clearTransientSummoned(ifMatches: shelfID)
        ShelfDropIngestor.ingest(draggingInfo: info, stagingDirectory: store.stagingDirectory) {
            [weak self] items in
            guard let self, !items.isEmpty else { return }
            if let instantAction {
                self.performInstantAction(instantAction, on: items, in: shelfID)
            } else {
                self.store.appendItems(items, to: shelfID)
            }
        }
        return true
    }

    func handleDragOutEnded(
        itemIDs: Set<UUID>,
        from shelfID: UUID,
        operation: NSDragOperation
    ) {
        guard !operation.isEmpty else { return }
        store.markItemsDraggedOut(ids: itemIDs, in: shelfID)
        if operation.contains(.move) || settings.shelfAutoCloseWhenEmpty {
            // Remove dragged items only when the destination moved them or when every item is now out.
            if operation.contains(.move) {
                store.removeItems(ids: itemIDs, from: shelfID, recordUndo: false)
            }
            if let shelf = store.shelf(id: shelfID),
                settings.shelfAutoCloseWhenEmpty,
                !shelf.isPinned,
                (shelf.isEmpty || !shelf.hasUndraggedItems)
            {
                closeShelf(id: shelfID, force: true)
            }
        }
    }

    // MARK: - Instant Actions

    func performInstantAction(
        _ action: ShelfInstantActionID,
        on items: [ShelfItem],
        in shelfID: UUID
    ) {
        switch action {
        case .airDrop:
            airDrop(items, from: shelfID)
        case .compressZip:
            compressToZip(items, in: shelfID)
        case .copyToFolder:
            copyOrMoveToChosenFolder(items, move: false, in: shelfID)
        case .moveToFolder:
            copyOrMoveToChosenFolder(items, move: true, in: shelfID)
        case .resizeImages:
            resizeImages(
                items, preset: settings.shelfDefaultResizePreset,
                customWidth: nil, customHeight: nil, preserveAspectRatio: true, in: shelfID)
        case .convertToPNG:
            convertImages(items, to: .png, in: shelfID)
        case .convertToJPEG:
            convertImages(items, to: .jpeg, in: shelfID)
        case .removeBackground:
            removeBackground(items, in: shelfID)
        case .copyTextOCR:
            extractTextOCR(items, in: shelfID)
        case .combineToPDF:
            combineToPDF(items, in: shelfID)
        case .copyToiCloudDrive:
            copyToICloudDrive(items, in: shelfID)
        case .moveToTrash:
            moveToTrash(items, in: shelfID)
        }
    }

    // MARK: - Item Actions

    func quickLook(shelfID: UUID, selectedIDs: Set<UUID>) {
        guard let shelf = store.shelf(id: shelfID) else { return }
        let previewable = shelf.items.filter(\.canQuickLook)
        guard !previewable.isEmpty else { return }
        let startIndex = previewable.firstIndex { selectedIDs.contains($0.id) } ?? 0
        if settings.filePreviewEnabled && settings.filePreviewReplacesShelfQuickLook {
            let urls = previewable.compactMap(\.url)
            if !urls.isEmpty {
                core.filePreviewCoordinator.preview(urls: urls, initialIndex: min(startIndex, urls.count - 1))
                return
            }
        }
        quickLookController.toggle(items: previewable, initialIndex: startIndex)
    }

    func quickLook(items: [ShelfItem]) {
        if settings.filePreviewEnabled && settings.filePreviewReplacesShelfQuickLook {
            let urls = items.compactMap(\.url)
            if !urls.isEmpty {
                core.filePreviewCoordinator.preview(urls: urls, initialIndex: 0)
                return
            }
        }
        quickLookController.toggle(items: items, initialIndex: 0)
    }

    func openItems(shelfID: UUID, selectedIDs: Set<UUID>) {
        guard let shelf = store.shelf(id: shelfID) else { return }
        let targets = selectedIDs.isEmpty
            ? Array(shelf.items.prefix(1))
            : shelf.items.filter { selectedIDs.contains($0.id) }
        openItems(targets)
    }

    func openItems(_ items: [ShelfItem]) {
        for item in items {
            if let url = item.url {
                NSWorkspace.shared.open(url)
            }
        }
    }

    func openWithApps(for fileURL: URL) -> [URL] {
        NSWorkspace.shared.urlsForApplications(toOpen: fileURL)
            .sorted {
                $0.deletingPathExtension().lastPathComponent
                    .localizedCaseInsensitiveCompare($1.deletingPathExtension().lastPathComponent)
                    == .orderedAscending
            }
    }

    func open(_ fileURL: URL, withApplication appURL: URL) {
        let config = NSWorkspace.OpenConfiguration()
        NSWorkspace.shared.open([fileURL], withApplicationAt: appURL, configuration: config)
    }

    func revealInFinder(_ items: [ShelfItem]) {
        let urls = items.compactMap { $0.isFileBacked ? $0.url : nil }
        guard !urls.isEmpty else { return }
        NSWorkspace.shared.activateFileViewerSelecting(urls)
    }

    func copyItems(shelfID: UUID, selectedIDs: Set<UUID>) {
        guard let shelf = store.shelf(id: shelfID) else { return }
        let targets = selectedIDs.isEmpty
            ? shelf.items
            : shelf.items.filter { selectedIDs.contains($0.id) }
        copyItems(targets)
    }

    func copyItems(_ items: [ShelfItem]) {
        guard !items.isEmpty else { return }
        ShelfDropIngestor.writeToPasteboard(items)
        core.showMessage(String(localized: "Copied to Clipboard"))
    }

    func copyPaths(_ items: [ShelfItem]) {
        let paths = items.compactMap { $0.isFileBacked ? $0.url?.path : nil }
        guard !paths.isEmpty else { return }
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(paths.joined(separator: "\n"), forType: .string)
        core.showMessage(String(localized: "Copied Path"))
    }

    func share(_ items: [ShelfItem], from shelfID: UUID) {
        let shareables = shareObjects(for: items)
        guard !shareables.isEmpty, let view = controllers[shelfID]?.containerView else { return }
        let picker = NSSharingServicePicker(items: shareables)
        let anchor = NSRect(x: view.bounds.midX - 1, y: 36, width: 2, height: 2)
        picker.show(relativeTo: anchor, of: view, preferredEdge: .minY)
    }

    func airDrop(_ items: [ShelfItem], from shelfID: UUID) {
        let shareables = shareObjects(for: items)
        guard !shareables.isEmpty else { return }
        guard let service = NSSharingService(named: .sendViaAirDrop),
            service.canPerform(withItems: shareables)
        else {
            core.showMessage(String(localized: "AirDrop is unavailable for these items"), tone: .danger)
            return
        }
        service.perform(withItems: shareables)
    }

    func copyOrMoveToChosenFolder(_ items: [ShelfItem], move: Bool, in shelfID: UUID) {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.canCreateDirectories = true
        panel.prompt = move ? String(localized: "Move Here") : String(localized: "Copy Here")
        guard panel.runModal() == .OK, let folder = panel.url else { return }
        copyOrMove(items, to: folder, move: move, in: shelfID)
    }

    func copyOrMove(_ items: [ShelfItem], to folder: URL, move: Bool, in shelfID: UUID) {
        store.recordRecentFolder(folder)
        let title = move ? String(localized: "Moving items…") : String(localized: "Copying items…")
        runShelfOperation(shelfID: shelfID, title: title, total: items.count) {
            [weak self] reportProgress in
            let results = try await ShelfItemActions.copyOrMove(
                items: items, to: folder, move: move, onProgress: reportProgress)
            await MainActor.run {
                guard let self else { return }
                if move {
                    for (oldItem, newURL) in zip(items.filter(\.isFileBacked), results) {
                        if let updated = ShelfDropIngestor.item(fromFileURL: newURL) {
                            let preserved = ShelfItem(
                                id: oldItem.id, kind: updated.kind, title: updated.title,
                                url: updated.url, bookmarkData: updated.bookmarkData,
                                isManagedFile: false, fileSize: updated.fileSize,
                                addedAt: oldItem.addedAt, wasDraggedOut: true)
                            self.store.replaceItem(preserved, in: shelfID)
                        }
                    }
                    self.core.showMessage(String(localized: "Moved to \(folder.lastPathComponent)"))
                } else {
                    self.core.showMessage(String(localized: "Copied to \(folder.lastPathComponent)"))
                }
            }
        }
    }

    func copyToICloudDrive(_ items: [ShelfItem], in shelfID: UUID) {
        runShelfOperation(
            shelfID: shelfID,
            title: String(localized: "Copying to iCloud Drive…"),
            total: items.count
        ) { [weak self] reportProgress in
            let results = try await ShelfItemActions.copyToICloudDrive(
                items: items, onProgress: reportProgress)
            await MainActor.run {
                self?.core.showMessage(
                    String(localized: "Copied \(results.count) items to iCloud Drive"))
            }
        }
    }

    func saveItem(_ item: ShelfItem) {
        let panel = NSSavePanel()
        if let url = item.url, item.isFileBacked {
            panel.nameFieldStringValue = url.lastPathComponent
        } else {
            let ext = item.kind == .richText ? "rtf" : "txt"
            panel.nameFieldStringValue = "\(ShelfFileNaming.sanitizedFilename(item.title, fallback: "Item")).\(ext)"
        }
        guard panel.runModal() == .OK, let destination = panel.url else { return }
        do {
            if let source = item.url, item.isFileBacked {
                if FileManager.default.fileExists(atPath: destination.path) {
                    try FileManager.default.removeItem(at: destination)
                }
                try FileManager.default.copyItem(at: source, to: destination)
            } else if let text = item.textContent {
                try text.write(to: destination, atomically: true, encoding: .utf8)
            }
            core.showMessage(String(localized: "Saved \(destination.lastPathComponent)"))
        } catch {
            core.showMessage(error.localizedDescription, tone: .danger)
        }
    }

    func renameItem(_ item: ShelfItem, to newName: String, in shelfID: UUID) {
        var updated = item
        if item.isFileBacked, let oldURL = item.url {
            do {
                let renamedURL = try ShelfItemActions.renameFile(at: oldURL, to: newName)
                updated.url = renamedURL
                updated.title = renamedURL.lastPathComponent
                updated.bookmarkData = try? renamedURL.bookmarkData(
                    options: [], includingResourceValuesForKeys: nil, relativeTo: nil)
                store.replaceItem(updated, in: shelfID)
            } catch {
                core.showMessage(error.localizedDescription, tone: .danger)
            }
        } else {
            updated.title = newName
            store.replaceItem(updated, in: shelfID)
        }
    }

    func duplicateItems(_ items: [ShelfItem], in shelfID: UUID) {
        let staging = store.stagingDirectory
        runShelfOperation(
            shelfID: shelfID, title: String(localized: "Duplicating…"), total: items.count
        ) { [weak self] _ in
            let created = try await ShelfItemActions.duplicate(items: items, stagingDirectory: staging)
            await MainActor.run {
                guard let self else { return }
                let newItems = created.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
                self.store.appendItems(newItems, to: shelfID)
            }
        }
    }

    func compressToZip(_ items: [ShelfItem], in shelfID: UUID) {
        let staging = store.stagingDirectory
        runShelfOperation(
            shelfID: shelfID, title: String(localized: "Compressing to ZIP…"), total: 1
        ) { [weak self] _ in
            let zipURL = try await ShelfItemActions.compressToZip(
                items: items, stagingDirectory: staging)
            await MainActor.run {
                guard let self else { return }
                if let zipItem = ShelfDropIngestor.item(fromFileURL: zipURL) {
                    self.store.appendItems([zipItem], to: shelfID)
                    self.core.showMessage(String(localized: "Created \(zipURL.lastPathComponent)"))
                }
            }
        }
    }

    func extractArchive(_ item: ShelfItem, in shelfID: UUID) {
        let staging = store.stagingDirectory
        runShelfOperation(
            shelfID: shelfID, title: String(localized: "Extracting archive…"), total: 1
        ) { [weak self] _ in
            let folderURL = try await ShelfItemActions.extractArchive(
                item: item, stagingDirectory: staging)
            await MainActor.run {
                guard let self else { return }
                if let folderItem = ShelfDropIngestor.item(fromFileURL: folderURL) {
                    self.store.appendItems([folderItem], to: shelfID)
                    self.core.showMessage(String(localized: "Extracted \(folderURL.lastPathComponent)"))
                }
            }
        }
    }

    func resizeImages(
        _ items: [ShelfItem],
        preset: ShelfImageResizePreset?,
        customWidth: Int?,
        customHeight: Int?,
        preserveAspectRatio: Bool,
        in shelfID: UUID
    ) {
        let staging = store.stagingDirectory
        runShelfOperation(
            shelfID: shelfID, title: String(localized: "Resizing images…"), total: items.count
        ) { [weak self] reportProgress in
            let outputs = try await ShelfItemActions.resizeImages(
                items: items,
                preset: preset,
                customWidth: customWidth,
                customHeight: customHeight,
                preserveAspectRatio: preserveAspectRatio,
                stagingDirectory: staging,
                onProgress: reportProgress
            )
            await MainActor.run {
                guard let self else { return }
                let newItems = outputs.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
                self.store.appendItems(newItems, to: shelfID)
                self.core.showMessage(String(localized: "Resized \(newItems.count) images"))
            }
        }
    }

    func convertImages(_ items: [ShelfItem], to format: ShelfImageFormat, in shelfID: UUID) {
        let staging = store.stagingDirectory
        runShelfOperation(
            shelfID: shelfID, title: String(localized: "Converting to \(format.title)…"), total: items.count
        ) { [weak self] reportProgress in
            let outputs = try await ShelfItemActions.convertImages(
                items: items, to: format, stagingDirectory: staging, onProgress: reportProgress)
            await MainActor.run {
                guard let self else { return }
                let newItems = outputs.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
                self.store.appendItems(newItems, to: shelfID)
                self.core.showMessage(String(localized: "Converted \(newItems.count) images to \(format.title)"))
            }
        }
    }

    func removeBackground(_ items: [ShelfItem], in shelfID: UUID) {
        let staging = store.stagingDirectory
        runShelfOperation(
            shelfID: shelfID, title: String(localized: "Removing background…"), total: items.count
        ) { [weak self] reportProgress in
            let outputs = try await ShelfItemActions.removeBackground(
                items: items, stagingDirectory: staging, onProgress: reportProgress)
            await MainActor.run {
                guard let self else { return }
                let newItems = outputs.compactMap { ShelfDropIngestor.item(fromFileURL: $0) }
                self.store.appendItems(newItems, to: shelfID)
                self.core.showMessage(String(localized: "Removed background"))
            }
        }
    }

    func extractTextOCR(_ items: [ShelfItem], in shelfID: UUID) {
        runShelfOperation(
            shelfID: shelfID, title: String(localized: "Recognizing text…"), total: items.count
        ) { [weak self] reportProgress in
            let text = try await ShelfItemActions.extractTextOCR(
                items: items, onProgress: reportProgress)
            await MainActor.run {
                guard let self else { return }
                guard !text.isEmpty else {
                    self.core.showMessage(String(localized: "No text found"), tone: .neutral)
                    return
                }
                let pb = NSPasteboard.general
                pb.clearContents()
                pb.setString(text, forType: .string)
                self.core.showMessage(String(localized: "Copied text to Clipboard"))
            }
        }
    }

    func combineToPDF(_ items: [ShelfItem], in shelfID: UUID) {
        let staging = store.stagingDirectory
        runShelfOperation(
            shelfID: shelfID, title: String(localized: "Combining into PDF…"), total: items.count
        ) { [weak self] reportProgress in
            let pdfURL = try await ShelfItemActions.combineToPDF(
                items: items, stagingDirectory: staging, onProgress: reportProgress)
            await MainActor.run {
                guard let self else { return }
                if let pdfItem = ShelfDropIngestor.item(fromFileURL: pdfURL) {
                    self.store.appendItems([pdfItem], to: shelfID)
                    self.core.showMessage(String(localized: "Created \(pdfURL.lastPathComponent)"))
                }
            }
        }
    }

    func moveToTrash(shelfID: UUID, selectedIDs: Set<UUID>) {
        guard let shelf = store.shelf(id: shelfID), !selectedIDs.isEmpty else { return }
        let targets = shelf.items.filter { selectedIDs.contains($0.id) }
        moveToTrash(targets, in: shelfID)
    }

    func moveToTrash(_ items: [ShelfItem], in shelfID: UUID) {
        let ids = Set(items.map(\.id))
        var trashedCount = 0
        for item in items where item.isFileBacked {
            guard let url = item.url else { continue }
            do {
                if item.isManagedFile {
                    try FileManager.default.removeItem(at: url)
                } else {
                    try FileManager.default.trashItem(at: url, resultingItemURL: nil)
                }
                trashedCount += 1
            } catch {
                core.showMessage(error.localizedDescription, tone: .danger)
            }
        }
        store.removeItems(ids: ids, from: shelfID, recordUndo: false)
        if trashedCount > 0 {
            core.showMessage(String(localized: "Moved \(trashedCount) items to Trash"))
        }
    }

    func cancelOperation(for shelfID: UUID) {
        activeTasks[shelfID]?.cancel()
        activeTasks.removeValue(forKey: shelfID)
        store.setOperation(nil, for: shelfID)
    }

    // MARK: - Helpers

    private func handleShakeDetected(at location: CGPoint) {
        guard settings.shelfEnabled, settings.shelfShakeToSummon else { return }
        if let emptyShelf = store.openShelves.first(where: { $0.isEmpty && !$0.isPinned }),
            let controller = controllers[emptyShelf.id]
        {
            let screen = NSScreen.screens.first { $0.frame.contains(location) } ?? NSScreen.main
            let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
            let frame = controller.panel.frame
            let placed = ShelfEdgeSnap.placementNearCursor(
                cursor: ShelfPoint(x: Double(location.x), y: Double(location.y)),
                size: (width: Double(frame.width), height: Double(frame.height)),
                visibleFrame: ShelfRect(
                    x: Double(visible.minX), y: Double(visible.minY),
                    width: Double(visible.width), height: Double(visible.height)),
                existingOrigins: []
            )
            controller.panel.setFrameOrigin(NSPoint(x: placed.x, y: placed.y))
            controller.show()
            frontmostShelfID = emptyShelf.id
            beginTransientDragWatch(for: emptyShelf.id)
            return
        }
        let id = newShelf(at: location)
        beginTransientDragWatch(for: id)
    }

    private func beginTransientDragWatch(for shelfID: UUID) {
        transientSummonedShelfID = shelfID
        transientDragWatchdog?.cancel()
        transientDragWatchdog = Task { [weak self] in
            // CoreDrag can swallow global mouseUp, so poll pressedMouseButtons only while a summoned shelf is empty.
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(120))
                guard !Task.isCancelled, let self, self.transientSummonedShelfID == shelfID else { return }
                if (NSEvent.pressedMouseButtons & 1) == 0 {
                    self.scheduleTransientDismissIfEmpty()
                    return
                }
            }
        }
    }

    private func scheduleTransientDismissIfEmpty() {
        guard let shelfID = transientSummonedShelfID else { return }
        transientDragWatchdog?.cancel()
        transientDragWatchdog = Task { [weak self] in
            // Wait briefly so an in-flight performDragOperation on the shelf clears the transient flag first.
            try? await Task.sleep(for: .milliseconds(260))
            guard !Task.isCancelled, let self, self.transientSummonedShelfID == shelfID else { return }
            self.transientSummonedShelfID = nil
            self.transientDragWatchdog = nil
            guard let shelf = self.store.shelf(id: shelfID),
                shelf.isEmpty, !shelf.isPinned,
                self.controllers[shelfID]?.state.isDragHovering != true
            else { return }
            self.closeShelf(id: shelfID, force: true)
        }
    }

    private func clearTransientSummoned(ifMatches shelfID: UUID) {
        guard transientSummonedShelfID == shelfID else { return }
        transientSummonedShelfID = nil
        transientDragWatchdog?.cancel()
        transientDragWatchdog = nil
    }

    private func resolvedFrontmostShelfID() -> UUID? {
        if let frontmostShelfID, store.shelf(id: frontmostShelfID) != nil {
            return frontmostShelfID
        }
        return store.openShelves.last?.id
    }

    private func openWindow(for shelf: ShelfRecord, near cursorPoint: CGPoint?) {
        if let existing = controllers[shelf.id] {
            existing.show()
            return
        }
        let cursor = cursorPoint ?? NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(cursor) } ?? NSScreen.main
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1440, height: 900)
        let preferred = ShelfWindowController.preferredSize(for: shelf)
        let size = (width: Double(preferred.width), height: Double(preferred.height))
        let origin: NSPoint
        if let saved = shelf.origin {
            let snapped = ShelfEdgeSnap.snappedOrigin(
                for: saved, size: size,
                visibleFrame: ShelfRect(
                    x: Double(visible.minX), y: Double(visible.minY),
                    width: Double(visible.width), height: Double(visible.height)),
                threshold: 0
            )
            origin = NSPoint(x: snapped.x, y: snapped.y)
        } else {
            let existingOrigins = controllers.values.map {
                ShelfPoint(x: Double($0.panel.frame.origin.x), y: Double($0.panel.frame.origin.y))
            }
            let placed = ShelfEdgeSnap.placementNearCursor(
                cursor: ShelfPoint(x: Double(cursor.x), y: Double(cursor.y)),
                size: size,
                visibleFrame: ShelfRect(
                    x: Double(visible.minX), y: Double(visible.minY),
                    width: Double(visible.width), height: Double(visible.height)),
                existingOrigins: existingOrigins
            )
            origin = NSPoint(x: placed.x, y: placed.y)
        }
        let controller = ShelfWindowController(
            shelfID: shelf.id,
            initialOrigin: origin,
            initialSize: preferred,
            coordinator: self,
            core: core
        )
        controllers[shelf.id] = controller
        controller.show()
    }

    private func shareObjects(for items: [ShelfItem]) -> [Any] {
        items.compactMap { item -> Any? in
            if let url = item.url { return url }
            if let text = item.textContent { return text }
            return nil
        }
    }

    private func dismissPaletteIfVisible() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
    }

    private func runShelfOperation(
        shelfID: UUID,
        title: String,
        total: Int,
        work: @escaping (@Sendable @escaping (Int, Int) -> Void) async throws -> Void
    ) {
        activeTasks[shelfID]?.cancel()
        let opID = UUID()
        store.setOperation(ShelfOperationProgress(id: opID, title: title, completed: 0, total: total), for: shelfID)
        let task = Task { [weak self] in
            defer {
                Task { @MainActor [weak self] in
                    guard let self else { return }
                    if self.store.activeOperations[shelfID]?.id == opID {
                        self.store.setOperation(nil, for: shelfID)
                        self.activeTasks.removeValue(forKey: shelfID)
                    }
                }
            }
            do {
                try await work { [weak self] completed, total in
                    Task { @MainActor [weak self] in
                        guard let self, self.store.activeOperations[shelfID]?.id == opID else { return }
                        self.store.setOperation(
                            ShelfOperationProgress(id: opID, title: title, completed: completed, total: total),
                            for: shelfID
                        )
                    }
                }
            } catch is CancellationError {
                return
            } catch {
                await MainActor.run {
                    self?.core.showMessage(error.localizedDescription, tone: .danger)
                }
            }
        }
        activeTasks[shelfID] = task
    }
}
