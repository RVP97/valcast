import AppKit

@MainActor
final class ClipboardCoordinator {
    private let clipboardStore: ClipboardStore
    private let clipboardManager: ClipboardManager
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let palette: PaletteState
    private let windowController: PaletteWindowController
    private let paletteCoordinator: PaletteCoordinator
    /// Dialogs, for the one action here that can't be undone.
    private unowned let core: AppCore
    /// One Copy Text at a time: a newer trigger cancels the helper an older one is waiting on.
    private var textTask: Task<Void, Never>?
    private var pasteSequence: PasteSequence?
    let pasteDeck = PasteDeckSession()

    init(
        clipboardStore: ClipboardStore,
        clipboardManager: ClipboardManager,
        settings: AppSettings,
        appIndex: AppIndex,
        palette: PaletteState,
        windowController: PaletteWindowController,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.clipboardStore = clipboardStore
        self.clipboardManager = clipboardManager
        self.settings = settings
        self.appIndex = appIndex
        self.palette = palette
        self.windowController = windowController
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    /// Off means the poller stops, the database closes and nothing new is ever recorded.
    func applyEnabled() {
        appIndex.setCommandsVisible([.clipboardHistory, .pasteSequentially], settings.clipboardEnabled)
        guard settings.clipboardEnabled else {
            core.applyClipboardTextSearch()
            clipboardManager.stop()
            if palette.mode == .clipboard { palette.prepare(mode: .launcher) }
            clipboardStore.close()
            return
        }
        clipboardStore.open()
        clipboardStore.maxAge = settings.clipboardRetention.maxAge
        clipboardManager.start()
        core.applyClipboardTextSearch()
        // Deferred off the launch path: the palette fills in behind the SQLite read and prune.
        Task { clipboardStore.load() }
    }

    func followSearchResults(query: String, previous: [ClipboardItem], current: [ClipboardItem]) {
        // Keep row 0 on the top match when async OCR results land ahead of ordinary hits.
        guard palette.isVisible, palette.mode == .clipboard,
            palette.query.trimmingCharacters(in: .whitespaces) == query,
            palette.selection > 0
        else { return }
        let sourceID = palette.clipboardSourceBundleID
        let prev = sourceID.map { id in previous.filter { $0.sourceBundleID == id } } ?? previous
        let next = sourceID.map { id in current.filter { $0.sourceBundleID == id } } ?? current
        guard prev.indices.contains(palette.selection) else { return }
        let selectedID = prev[palette.selection].id
        if let index = next.firstIndex(where: { $0.id == selectedID }) {
            palette.selection = index
        }
    }

    func applyRetention(_ retention: ClipboardRetention) {
        clipboardStore.maxAge = retention.maxAge
        clipboardStore.enforceLimits()
    }

    /// ↵ runs the configured default and the other chords follow it; false when `chord` has none.
    @discardableResult
    func activate(_ item: ClipboardItem, chord: ClipboardChord = .return) -> Bool {
        guard let action = settings.clipboardDefaultAction.action(for: chord, on: item) else {
            return false
        }
        perform(action, on: item)
        return true
    }

    func perform(_ action: ClipboardDefaultAction, on item: ClipboardItem) {
        switch action {
        case .paste: paste(item)
        case .copy: copyToClipboard(item)
        case .pastePlainText: pasteAsPlainText(item)
        }
    }

    func paste(_ item: ClipboardItem) {
        let previous = windowController.previousApp
        paletteCoordinator.hidePalette(restoreFocus: false)
        // A paste promotes the item, so follow it and keep the moved row highlighted.
        if Paster.paste(item, store: clipboardStore, previousApp: previous) {
            selectClip(item)
        } else {
            reportUnavailable(item)
        }
    }

    func quickLook(_ item: ClipboardItem) -> Bool {
        let path: String?
        switch item.kind {
        case .image: path = item.imagePath
        case .file: path = item.filePath
        case .text: path = nil
        }
        guard let path, FileManager.default.fileExists(atPath: path) else { return false }
        var isDir: ObjCBool = false
        FileManager.default.fileExists(atPath: path, isDirectory: &isDir)
        let fileResult = FileSearchResult(
            url: URL(fileURLWithPath: path),
            isDirectory: isDir.boolValue,
            homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
        let callbacks = FileQuickLookController.Callbacks(
            onOpen: { [weak self] _ in self?.openClip(item) },
            onShowInFinder: { [weak self] _ in self?.revealClip(item) },
            onStep: nil,
            onDismiss: { [weak self] in self?.windowController.restoreKeyFocusIfVisible() }
        )
        core.fileSearchCoordinator.quickLookController.toggle(
            fileResult,
            anchorFrame: windowController.visibleFrame,
            callbacks: callbacks)
        return true
    }

    func quickLookCurrentSelection() -> Bool {
        guard palette.mode == .clipboard else { return false }
        var list = clipboardStore.search(palette.query, filter: palette.clipboardFilter)
        if let sourceID = palette.clipboardSourceBundleID {
            list = list.filter { $0.sourceBundleID == sourceID }
        }
        guard !list.isEmpty else { return false }
        let index = min(max(palette.selection, 0), list.count - 1)
        return quickLook(list[index])
    }

    func applyTransform(_ transformed: String, label: String) {
        let previous = windowController.previousApp
        if settings.clipboardDefaultAction == .copy {
            Paster.copyPlainText(transformed)
            paletteCoordinator.hidePalette(restoreFocus: true)
            core.showMessage(String(localized: "Copied (\(label))"))
        } else {
            paletteCoordinator.hidePalette(restoreFocus: false)
            Paster.pasteString(transformed, previousApp: previous)
        }
    }

    func sourceApps() -> [(bundleID: String, name: String, path: String?)] {
        var seen = Set<String>()
        var apps: [(bundleID: String, name: String, path: String?)] = []
        for item in clipboardStore.items {
            guard let bundleID = item.sourceBundleID, !bundleID.isEmpty,
                  seen.insert(bundleID).inserted
            else { continue }
            let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)
            let name = url.map {
                FileManager.default.displayName(atPath: $0.path)
                    .replacingOccurrences(of: ".app", with: "")
            } ?? bundleID.split(separator: ".").last.map(String.init) ?? bundleID
            apps.append((bundleID, name, url?.path))
            if apps.count >= 12 { break }
        }
        return apps
    }

    func sourceAppName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) {
            return FileManager.default.displayName(atPath: url.path)
                .replacingOccurrences(of: ".app", with: "")
        }
        return bundleID.split(separator: ".").last.map(String.init) ?? bundleID
    }

    /// A file's path stays valid text after the file goes, so this never reports it missing.
    func pasteAsPlainText(_ item: ClipboardItem) {
        let previous = windowController.previousApp
        paletteCoordinator.hidePalette(restoreFocus: false)
        if Paster.pastePlainText(item, store: clipboardStore, previousApp: previous) {
            selectClip(item)
        }
    }

    /// The palette stays up and covers the target, so the HUD is what says the paste landed.
    func pasteKeepingWindowOpen(_ item: ClipboardItem) {
        if windowController.pasteKeepingWindowOpen(item, store: clipboardStore) {
            core.showMessage(String(localized: "Pasted"))
        } else {
            reportUnavailable(item)
        }
    }

    func togglePasteDeck(_ item: ClipboardItem) {
        guard let text = item.plainText, !text.isEmpty else {
            core.showMessage(
                String(localized: "Only text and file entries can join Paste Deck"), tone: .neutral)
            return
        }
        pasteDeck.toggle(item.id)
    }

    func pasteDeckToFrontmost() {
        guard let text = pasteDeck.renderedText(from: clipboardStore.items) else { return }
        let previous = windowController.previousApp
        pasteDeck.clear()
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.pasteString(text, previousApp: previous)
    }

    func copyPasteDeck() {
        guard let text = pasteDeck.renderedText(from: clipboardStore.items) else { return }
        guard Paster.copyPlainText(text) else { return }
        pasteDeck.clear()
        paletteCoordinator.hidePalette(restoreFocus: true)
        core.showMessage(String(localized: "Copied Paste Deck"))
    }

    func clearPasteDeck() {
        pasteDeck.clear()
    }

    /// Each press pastes the next older entry into the app in front, never promoting it.
    func pasteNextInSequence() {
        let now = Date()
        // Dropped rather than queued, so a held shortcut cannot paste a burst of entries.
        if let pasteSequence, pasteSequence.isSettling(at: now) { return }
        guard let target = paletteCoordinator.targetApp else { return }
        // A copy made just before the press must reach history, or the walk starts one entry late.
        clipboardManager.prepareForValcastPasteboardMutation()
        var sequence = continuingPasteSequence(at: now)
        while let item = sequence.next(in: clipboardStore.items) {
            if paletteCoordinator.isVisible { paletteCoordinator.hidePalette() }
            // An image or file gone from disk writes nothing, so the press moves on to the next.
            guard Paster.pasteInPlace(item, store: clipboardStore, into: target) else { continue }
            sequence.recordPaste(changeCount: NSPasteboard.general.changeCount, at: now)
            pasteSequence = sequence
            return
        }
        core.showMessage(String(localized: "Nothing left to paste"), tone: .neutral)
    }

    /// For fields that block pasting; running it again while it types stops it.
    func pasteAsTyping() {
        if core.keystrokeTyper.isTyping {
            core.keystrokeTyper.cancel()
            return
        }
        guard let text = NSPasteboard.general.string(forType: .string), !text.isEmpty else {
            core.showMessage(String(localized: "The clipboard has no text to type"), tone: .neutral)
            return
        }
        guard let target = paletteCoordinator.targetApp else { return }
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette() }
        core.keystrokeTyper.type(text, into: target)
    }

    /// Types the entry's plain text, so a file arrives as its path, like Paste as Plain Text.
    func pasteAsTyping(_ item: ClipboardItem) {
        guard let text = item.plainText, let target = windowController.previousApp else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        clipboardStore.promote(item)
        selectClip(item)
        core.keystrokeTyper.type(text, into: target)
    }

    /// A copy since the last press, or a long pause, starts the walk over from the newest entry.
    private func continuingPasteSequence(at now: Date) -> PasteSequence {
        let changeCount = NSPasteboard.general.changeCount
        if let pasteSequence, pasteSequence.continues(changeCount: changeCount, at: now) {
            return pasteSequence
        }
        return PasteSequence(history: clipboardStore.items, changeCount: changeCount, now: now)
    }

    /// A write only fails on a vanished file, and a palette that just closes explains nothing.
    private func reportUnavailable(_ item: ClipboardItem) {
        guard item.kind == .file else { return }
        core.showMessage(String(localized: "That file has moved or been deleted."), tone: .danger)
    }

    /// Both the ⌃⇧X chord and the menu row land here, so neither can skip the confirmation.
    func deleteAllClips() async {
        let message =
            core.cloudSyncCoordinator.syncsClipboard
            ? String(
                localized: """
                    Are you sure you want to delete all clipboard history entries on every Mac?
                    """)
            : String(
                localized: """
                    Are you sure you want to proceed with deleting all clipboard history entries?
                    """)
        guard
            await core.confirm(
                title: String(localized: "Delete All Entries"), message: message,
                symbol: PaletteMode.clipboard.systemImage, confirmTitle: String(localized: "Delete All"))
        else { return }
        clearHistory()
    }

    /// Reachable with the feature off, so what was kept before can still be erased afterwards.
    func clearHistory() {
        pasteDeck.clear()
        clipboardStore.open()
        clipboardStore.clearAll()
        core.linkPreviews.clear()
        if !settings.clipboardEnabled { clipboardStore.close() }
    }

    func copyToClipboard(_ item: ClipboardItem) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        if Paster.copy(item, store: clipboardStore) {
            selectClip(item)
            core.showMessage(String(localized: "Copied to Clipboard"))
        } else {
            reportUnavailable(item)
        }
    }

    /// Unmarked, so a converted colour enters history itself — it is one you meant to keep.
    func copyColor(_ color: ColorValue, as format: ColorFormat) {
        let text = format.string(for: color)
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(text)
        core.showMessage(String(localized: "Copied \(text)"))
    }

    func revealClip(_ item: ClipboardItem) {
        guard let url = clipURL(for: item) else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(url)
    }

    /// Nil only for a vanished file, which the HUD reports rather than hand over a dead path.
    func dragPayload(for item: ClipboardItem) -> ClipDragPayload? {
        let payload = item.dragPayload
        guard case .file = payload else { return payload }
        return clipURL(for: item).map(ClipDragPayload.file)
    }

    func openClip(_ item: ClipboardItem) {
        guard let url = clipURL(for: item) else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.open(url)
    }

    /// Unmarked, so the path enters history like any other copy the reader meant to make.
    func copyClipPath(_ item: ClipboardItem) {
        guard let path = item.filePath else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.copyPlainText(path)
        core.showMessage(String(localized: "Copied path"))
    }

    func copyImageText(_ item: ClipboardItem) {
        guard let path = item.imagePath ?? item.filePath else { return }
        paletteCoordinator.hidePalette(restoreFocus: false)
        core.showProgress(String(localized: "Reading text…"))
        let changeCount = NSPasteboard.general.changeCount
        textTask?.cancel()
        textTask = Task {
            do {
                // A stat on an unmounted or network volume can stall, so it stays off-main.
                let exists = await Task.detached { FileManager.default.fileExists(atPath: path) }.value
                try Task.checkCancellation()
                guard exists else {
                    return item.kind == .file
                        ? reportUnavailable(item)
                        : core.showMessage(
                            String(localized: "That image is no longer available."), tone: .danger)
                }
                let text = try await ClipboardTextWorker.extract(item)
                guard !text.isEmpty else {
                    return core.showMessage(String(localized: "No text found"), tone: .neutral)
                }
                guard NSPasteboard.general.changeCount == changeCount else {
                    return core.showMessage(
                        String(localized: "Clipboard changed, text not copied"), tone: .neutral)
                }
                Paster.copyPlainText(text)
                core.showMessage(String(localized: "Copied text"))
            } catch is CancellationError {
            } catch {
                core.showMessage(String(localized: "Couldn’t read the text"), tone: .danger)
            }
        }
    }

    /// Nil once the file is gone, so every action reports rather than silently no-opping.
    private func clipURL(for item: ClipboardItem) -> URL? {
        let url = clipboardStore.imageURL(for: item) ?? clipboardStore.fileURL(for: item)
        guard let url, FileManager.default.fileExists(atPath: url.path) else {
            reportUnavailable(item)
            return nil
        }
        return url
    }

    func editClip(_ item: ClipboardItem) async {
        guard item.kind == .text else { return }
        guard let text = await core.editClipboardText(item.text ?? ""), !text.isEmpty else { return }
        do {
            guard let edited = try clipboardStore.updateText(text, of: item) else {
                Paster.copyPlainText(text)
                return
            }
            Paster.copy(edited, store: clipboardStore)
            guard palette.mode == .clipboard else { return }
            if !palette.clipboardFilter.matches(edited) { palette.clipboardFilter = .all }
            if clipboardStore.rowIndex(of: edited, in: palette.query, filter: palette.clipboardFilter) == nil
            {
                palette.query = ""
            }
            selectClip(edited)
            palette.preserveSelection()
            palette.followToken = UUID()
        } catch .tooLong {
            let limit = ClipboardStore.maxTextLength.formatted()
            core.showMessage(
                String(localized: "Too long to save. Keep it under \(limit) characters."), tone: .danger)
        } catch {
            core.showMessage(String(localized: "Couldn’t save the clipboard entry"), tone: .danger)
        }
    }

    /// Pin or unpin an entry; the selection and scroll follow the row as it moves.
    func togglePinnedClip(_ item: ClipboardItem) {
        clipboardStore.togglePinned(item)
        core.showMessage(item.isPinned ? String(localized: "Unpinned") : String(localized: "Pinned"))
        selectClip(item)
        palette.followToken = UUID()
    }

    /// Select `item`'s row as currently filtered; a moved row isn't always index 0.
    private func selectClip(_ item: ClipboardItem) {
        palette.selection =
            clipboardStore.rowIndex(
                of: item, in: palette.query, filter: palette.clipboardFilter) ?? 0
    }
}
