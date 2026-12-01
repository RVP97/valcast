import AppKit

@MainActor
final class FileSearchCoordinator {
    private let settings: AppSettings
    private let appIndex: AppIndex
    private let session: FileSearchSession
    private let indexer: FileIndexer
    private let palette: PaletteState
    private let paletteCoordinator: PaletteCoordinator
    private let windowController: PaletteWindowController
    private let quickLookController = FileQuickLookController()
    private var sharePicker: NSSharingServicePicker?
    private unowned let core: AppCore

    init(
        settings: AppSettings, appIndex: AppIndex, session: FileSearchSession,
        indexer: FileIndexer, palette: PaletteState, paletteCoordinator: PaletteCoordinator,
        windowController: PaletteWindowController, core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.session = session
        self.indexer = indexer
        self.palette = palette
        self.paletteCoordinator = paletteCoordinator
        self.windowController = windowController
        self.core = core
        indexer.onIndexChanged = { [weak session] in session?.refresh() }
        indexer.onRecentChanged = { [weak session] in session?.refreshRecent() }
    }

    func applyEnabled() {
        appIndex.setCommandsVisible([.searchFiles], settings.fileSearchEnabled)
        indexer.setEnabled(settings.fileSearchEnabled)
        guard !settings.fileSearchEnabled else { return }
        session.cancel()
        if palette.mode == .fileSearch { palette.prepare(mode: .launcher) }
    }

    func applyPolicy() {
        indexer.apply(
            FileSearchPolicy(
                scopes: settings.fileSearchScopes,
                ignorePatterns: settings.fileSearchEffectiveIgnorePatterns,
                includesHiddenFiles: settings.fileSearchIncludesHiddenFiles,
                homeDirectory: FileManager.default.homeDirectoryForCurrentUser))
    }

    var showsFilesInLauncher: Bool {
        settings.fileSearchEnabled && settings.fileSearchShowInLauncher
    }

    var favoriteFiles: [FileSearchResult] {
        guard settings.fileSearchEnabled else { return [] }
        return core.favorites.files(homeDirectory: FileManager.default.homeDirectoryForCurrentUser)
    }

    /// Borrows the screen's session, so Search Files then opens on the request already answered.
    func searchFromLauncher(_ query: String) {
        guard showsFilesInLauncher, FileSearchQuery.answersLauncher(query) else {
            session.cancel()
            return
        }
        session.search(query)
    }

    /// Checks the switch before reading the session, so with it off the launcher observes nothing.
    func launcherFiles(for query: String) -> [FileSearchResult] {
        guard settings.fileSearchEnabled, !query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
        else {
            return []
        }
        let results = showsFilesInLauncher && FileSearchQuery.answersLauncher(query) ? session.results : []
        return FileSearchQuery.launcherResults(query, favorites: favoriteFiles, indexed: results)
    }

    func applyLauncherFiles() {
        guard palette.mode == .launcher else { return }
        searchFromLauncher(palette.query)
    }

    func rebuildIndex() {
        indexer.rebuild()
    }

    func openFullDiskAccessSettings() {
        paletteCoordinator.hidePalette(restoreFocus: false)
        Permissions.openFullDiskAccessSettings()
    }

    /// `query` is the fallback row's: the screen opens already narrowed to what was typed.
    func show(query: String = "") {
        guard settings.fileSearchEnabled else { return }
        indexer.refreshAccess()
        paletteCoordinator.togglePalette(mode: .fileSearch, seeding: query.isEmpty ? nil : query)
    }

    var isQuickLookVisible: Bool { quickLookController.isVisible }

    func paletteDidHide() {
        quickLookController.dismiss(notify: false)
    }

    func enterFolderScope(_ folder: URL) {
        let standardized = folder.standardizedFileURL
        if palette.fileSearchFolderStack.last?.standardizedFileURL != standardized {
            palette.fileSearchFolderStack.append(standardized)
        }
        palette.fileSearchFolderScope = standardized
        palette.query = ""
        palette.selection = 0
        session.search("", filter: palette.fileSearchFilter, scopedFolder: standardized)
    }

    @discardableResult
    func popFolderScope() -> Bool {
        guard palette.fileSearchFolderScope != nil else { return false }
        if !palette.fileSearchFolderStack.isEmpty {
            palette.fileSearchFolderStack.removeLast()
        }
        let parent = palette.fileSearchFolderStack.last
        palette.fileSearchFolderScope = parent
        palette.query = ""
        palette.selection = 0
        session.search("", filter: palette.fileSearchFilter, scopedFolder: parent)
        return true
    }

    func clearFolderScope() {
        guard palette.fileSearchFolderScope != nil else { return }
        palette.fileSearchFolderStack.removeAll()
        palette.fileSearchFolderScope = nil
        palette.selection = 0
        session.search(palette.query, filter: palette.fileSearchFilter, scopedFolder: nil)
    }

    func quickLookCurrentSelection() -> Bool {
        guard palette.mode == .fileSearch else { return false }
        let results = session.results
        guard !results.isEmpty else { return false }
        let index = min(max(palette.selection, 0), results.count - 1)
        quickLook(results[index])
        return true
    }

    func quickLook(_ result: FileSearchResult) {
        let inFileSearch = palette.mode == .fileSearch
        let results = inFileSearch ? session.results : [result]
        let currentIndex = results.firstIndex(where: { $0.id == result.id }) ?? 0

        let callbacks = FileQuickLookController.Callbacks(
            onOpen: { [weak self] item in self?.open(item) },
            onShowInFinder: { [weak self] item in self?.showInFinder(item) },
            onShowInfo: { [weak self] item in self?.showInfoInFinder(item) },
            onCopyFile: { [weak self] item in self?.copyFile(item) },
            onCopyName: { [weak self] item in self?.copyName(item) },
            onCopyPath: { [weak self] item in self?.copyPath(item) },
            onEnterFolder: inFileSearch ? { [weak self] url in self?.enterFolderScope(url) } : nil,
            onStep: inFileSearch ? { [weak self] delta in
                guard let self else { return nil }
                let list = self.session.results
                guard !list.isEmpty else { return nil }
                let clamped = min(max(self.palette.selection + delta, 0), list.count - 1)
                guard clamped != self.palette.selection else { return nil }
                self.palette.selection = clamped
                self.palette.followToken = UUID()
                return (list[clamped], clamped, list.count)
            } : nil,
            onDismiss: { [weak self] in self?.windowController.restoreKeyFocusIfVisible() }
        )

        quickLookController.toggle(
            result,
            index: currentIndex,
            total: results.count,
            canNavigate: inFileSearch && results.count > 1,
            canDrillIntoFolder: inFileSearch,
            metrics: settings.interfaceSize.metrics,
            anchorFrame: windowController.visibleFrame,
            callbacks: callbacks)
    }

    func open(_ result: FileSearchResult) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        Task {
            do {
                _ = try await NSWorkspace.shared.open(
                    result.url, configuration: NSWorkspace.OpenConfiguration())
            } catch {
                await core.showNotice(
                    title: String(localized: "Couldn’t Open \(result.name)"),
                    message: error.localizedDescription,
                    symbol: result.isDirectory ? "folder" : "doc", tone: .danger)
            }
        }
    }

    func open(_ result: FileSearchResult, withApp appURL: URL) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        Task {
            do {
                _ = try await NSWorkspace.shared.open(
                    [result.url],
                    withApplicationAt: appURL,
                    configuration: NSWorkspace.OpenConfiguration())
            } catch {
                await core.showNotice(
                    title: String(localized: "Couldn’t Open \(result.name)"),
                    message: error.localizedDescription,
                    symbol: result.isDirectory ? "folder" : "doc", tone: .danger)
            }
        }
    }

    func alternateApplications(for result: FileSearchResult) -> [URL] {
        let defaultApp = NSWorkspace.shared.urlForApplication(toOpen: result.url)?.standardizedFileURL
        let candidates = NSWorkspace.shared.urlsForApplications(toOpen: result.url)
        var seen = Set<String>()
        if let defaultApp { seen.insert(defaultApp.path) }
        var resultApps: [URL] = []
        for appURL in candidates {
            let path = appURL.standardizedFileURL.path
            guard seen.insert(path).inserted else { continue }
            resultApps.append(appURL)
            if resultApps.count >= 5 { break }
        }
        return resultApps
    }

    func showInFinder(_ result: FileSearchResult) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        AppLauncher.showInFinder(result.url)
    }

    func showInfoInFinder(_ result: FileSearchResult) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        let escaped = result.url.path
            .replacingOccurrences(of: "\\", with: "\\\\")
            .replacingOccurrences(of: "\"", with: "\\\"")
        let source = """
            tell application "Finder"
                activate
                open information window of (POSIX file "\(escaped)" as alias)
            end tell
            """
        Task.detached(priority: .userInitiated) {
            var error: NSDictionary?
            NSAppleScript(source: source)?.executeAndReturnError(&error)
        }
    }

    /// macOS's own share sheet, anchored to the palette's trailing edge so the row stays beside it.
    func share(_ result: FileSearchResult) {
        guard let provider = NSItemProvider(contentsOf: result.url),
            let anchor = paletteCoordinator.anchorView
        else { return }
        let picker = NSSharingServicePicker(items: [provider])
        sharePicker = picker
        picker.show(
            relativeTo: CGRect(
                x: anchor.bounds.maxX, y: anchor.bounds.midY, width: 0, height: 0),
            of: anchor, preferredEdge: .maxX)
    }

    func copyPath(_ result: FileSearchResult) {
        Paster.copyPlainText(result.id)
        core.showMessage(String(localized: "Copied path"))
    }

    func copyName(_ result: FileSearchResult) {
        Paster.copyPlainText(result.name)
        core.showMessage(String(localized: "Copied name"))
    }

    /// The file itself rather than its path, so Finder and Mail paste a copy of it.
    func copyFile(_ result: FileSearchResult) {
        PasteboardFiles.write(result.url, to: .general)
        core.showMessage(String(localized: "Copied file"))
    }

    /// Into whichever app the palette was summoned over, which is what the row's title names.
    func pasteFile(_ result: FileSearchResult) {
        let previous = windowController.previousApp
        paletteCoordinator.hidePalette(restoreFocus: false)
        Paster.pasteFile(result.url, previousApp: previous)
    }

    func trash(_ result: FileSearchResult) {
        Task {
            do {
                try await Task.detached(priority: .userInitiated) {
                    try FileManager.default.trashItem(at: result.url, resultingItemURL: nil)
                }.value
                session.remove(result)
                core.showMessage(String(localized: "Moved to Trash"))
            } catch {
                await core.showNotice(
                    title: String(localized: "Couldn’t Move \(result.name) to Trash"),
                    message: error.localizedDescription,
                    symbol: "trash", tone: .danger)
            }
        }
    }
}
