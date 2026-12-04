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
    let quickLookController = FileQuickLookController()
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
        guard settings.fileSearchEnabled else { return [] }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let home = FileManager.default.homeDirectoryForCurrentUser

        // When summoned over Finder with files selected and an empty bar, surface those immediately.
        if trimmed.isEmpty {
            return palette.finderSelectedFiles
        }

        // Smart paste: an existing pasted file path surfaces directly even if outside FileIndex scopes.
        if let direct = Self.resolveDirectPath(trimmed, homeDirectory: home) {
            return [direct]
        }

        let matchingFinder = palette.finderSelectedFiles.filter {
            $0.name.localizedCaseInsensitiveContains(trimmed)
        }
        let results = showsFilesInLauncher && FileSearchQuery.answersLauncher(query) ? session.results : []
        let indexed = FileSearchQuery.launcherResults(query, favorites: favoriteFiles, indexed: results)
        guard !matchingFinder.isEmpty else { return indexed }
        var seen = Set(matchingFinder.map(\.id))
        var merged = matchingFinder
        for item in indexed where seen.insert(item.id).inserted {
            merged.append(item)
            if merged.count >= FileSearchQuery.launcherLimit { break }
        }
        return merged
    }

    private static func resolveDirectPath(_ text: String, homeDirectory: URL) -> FileSearchResult? {
        let candidate: String
        if text.hasPrefix("file://"), let url = URL(string: text), url.isFileURL {
            candidate = url.path
        } else if text == "~" {
            candidate = homeDirectory.path
        } else if text.hasPrefix("~/") {
            candidate = homeDirectory.path + String(text.dropFirst(1))
        } else if text.hasPrefix("/") {
            candidate = text
        } else {
            return nil
        }
        let cleaned = candidate.trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
        var isDir: ObjCBool = false
        guard FileManager.default.fileExists(atPath: cleaned, isDirectory: &isDir) else { return nil }
        return FileSearchResult(
            url: URL(fileURLWithPath: cleaned), isDirectory: isDir.boolValue, homeDirectory: homeDirectory)
    }

    func applyLauncherFiles() {
        guard palette.mode == .launcher else { return }
        searchFromLauncher(palette.query)
    }

    func rebuildIndex() {
        applyEnabled()
        applyPolicy()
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
        clearMultiSelection()
        session.search(palette.query, filter: palette.fileSearchFilter, scopedFolder: nil)
    }

    func clearMultiSelection() {
        if !palette.fileSearchSelectedIDs.isEmpty {
            palette.fileSearchSelectedIDs.removeAll()
        }
        palette.fileSearchSelectionAnchor = nil
    }

    func toggleMultiSelection(for result: FileSearchResult) {
        let rows = session.results
        if palette.fileSearchSelectedIDs.isEmpty, rows.indices.contains(palette.selection) {
            palette.fileSearchSelectedIDs.insert(rows[palette.selection].id)
        }
        if palette.fileSearchSelectedIDs.contains(result.id) {
            palette.fileSearchSelectedIDs.remove(result.id)
        } else {
            palette.fileSearchSelectedIDs.insert(result.id)
        }
        if let index = rows.firstIndex(of: result) {
            palette.selection = index
            palette.fileSearchSelectionAnchor = index
        }
    }

    func extendMultiSelection(by delta: Int) -> Bool {
        let rows = session.results
        guard !rows.isEmpty else { return false }
        let current = min(max(palette.selection, 0), rows.count - 1)
        let anchor = palette.fileSearchSelectionAnchor ?? current
        let next = min(max(current + delta, 0), rows.count - 1)
        palette.fileSearchSelectionAnchor = anchor
        palette.selection = next
        let lower = min(anchor, next)
        let upper = max(anchor, next)
        palette.fileSearchSelectedIDs = Set(rows[lower...upper].map(\.id))
        palette.followToken = UUID()
        return true
    }

    func selectedResults(fallback: FileSearchResult?) -> [FileSearchResult] {
        guard palette.fileSearchSelectedIDs.count > 1 else {
            return fallback.map { [$0] } ?? []
        }
        return session.results.filter { palette.fileSearchSelectedIDs.contains($0.id) }
    }

    func refreshFinderSelection(previousApp: NSRunningApplication?) {
        guard settings.fileSearchEnabled,
              previousApp?.bundleIdentifier == "com.apple.finder"
        else {
            if !palette.finderSelectedFiles.isEmpty {
                palette.finderSelectedFiles = []
            }
            return
        }
        Task { [weak self] in
            let files = await FinderSelection.currentFiles()
            guard let self, self.palette.isVisible else { return }
            self.palette.finderSelectedFiles = files
        }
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

        if settings.filePreviewEnabled && settings.filePreviewReplacesFileSearchQuickLook {
            let urls: [URL]
            let startIndex: Int
            if inFileSearch && !session.results.isEmpty {
                urls = session.results.map(\.url)
                startIndex = session.results.firstIndex(where: { $0.url == result.url }) ?? 0
            } else {
                urls = [result.url]
                startIndex = 0
            }
            core.filePreviewCoordinator.preview(urls: urls, initialIndex: startIndex) { [weak self] in
                self?.windowController.restoreKeyFocusIfVisible()
            }
            return
        }

        let callbacks = FileQuickLookController.Callbacks(
            onOpen: { [weak self] item in self?.open(item) },
            onShowInFinder: { [weak self] item in self?.showInFinder(item) },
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

    func copyRelativePath(_ result: FileSearchResult) {
        let base: String
        if let scoped = palette.fileSearchFolderScope {
            base = scoped.path
        } else {
            base = FileManager.default.homeDirectoryForCurrentUser.path
        }
        let prefix = base.hasSuffix("/") ? base : base + "/"
        let relative = result.id.hasPrefix(prefix)
            ? String(result.id.dropFirst(prefix.count))
            : result.id
        Paster.copyPlainText(relative)
        core.showMessage(String(localized: "Copied relative path"))
    }

    func openInTerminal(_ result: FileSearchResult) {
        let directory = result.isDirectory ? result.url : result.url.deletingLastPathComponent()
        paletteCoordinator.hidePalette(restoreFocus: false)
        let preferredTerminals = [
            "com.mitchellh.ghostty",
            "com.googlecode.iterm2",
            "dev.warp.Warp-Stable",
            "com.apple.Terminal"
        ]
        let terminalURL = preferredTerminals
            .compactMap { NSWorkspace.shared.urlForApplication(withBundleIdentifier: $0) }
            .first
        Task {
            do {
                if let terminalURL {
                    _ = try await NSWorkspace.shared.open(
                        [directory],
                        withApplicationAt: terminalURL,
                        configuration: NSWorkspace.OpenConfiguration())
                } else {
                    _ = try await NSWorkspace.shared.open(
                        directory, configuration: NSWorkspace.OpenConfiguration())
                }
            } catch {
                await core.showNotice(
                    title: String(localized: "Couldn’t Open Terminal"),
                    message: error.localizedDescription,
                    symbol: "terminal", tone: .danger)
            }
        }
    }

    func openMany(_ results: [FileSearchResult]) {
        guard !results.isEmpty else { return }
        clearMultiSelection()
        paletteCoordinator.hidePalette(restoreFocus: false)
        Task {
            for item in results {
                _ = try? await NSWorkspace.shared.open(
                    item.url, configuration: NSWorkspace.OpenConfiguration())
            }
        }
    }

    func copyFiles(_ results: [FileSearchResult]) {
        guard !results.isEmpty else { return }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.writeObjects(results.map { $0.url as NSURL })
        clearMultiSelection()
        core.showMessage(String(localized: "Copied \(results.count) files"))
    }

    func copyPaths(_ results: [FileSearchResult]) {
        guard !results.isEmpty else { return }
        Paster.copyPlainText(results.map(\.id).joined(separator: "\n"))
        clearMultiSelection()
        core.showMessage(String(localized: "Copied \(results.count) paths"))
    }

    func shareMany(_ results: [FileSearchResult]) {
        guard !results.isEmpty, let anchor = paletteCoordinator.anchorView else { return }
        let providers = results.compactMap { NSItemProvider(contentsOf: $0.url) }
        guard !providers.isEmpty else { return }
        let picker = NSSharingServicePicker(items: providers)
        sharePicker = picker
        picker.show(
            relativeTo: CGRect(
                x: anchor.bounds.maxX, y: anchor.bounds.midY, width: 0, height: 0),
            of: anchor, preferredEdge: .maxX)
    }

    func compress(_ results: [FileSearchResult]) {
        guard let first = results.first else { return }
        let parentDir = first.url.deletingLastPathComponent()
        let baseName = results.count == 1 ? first.name : "Archive"
        var destination = parentDir.appendingPathComponent("\(baseName).zip")
        var suffix = 2
        while FileManager.default.fileExists(atPath: destination.path) {
            destination = parentDir.appendingPathComponent("\(baseName) \(suffix).zip")
            suffix += 1
        }
        let sourcePaths = results.map(\.url.path)
        let destPath = destination.path
        clearMultiSelection()
        core.showMessage(String(localized: "Compressing \(results.count) items…"))
        Task {
            let success = await Task.detached(priority: .userInitiated) {
                let proc = Process()
                proc.executableURL = URL(fileURLWithPath: "/usr/bin/zip")
                proc.currentDirectoryURL = parentDir
                let relativeInputs = sourcePaths.map { URL(fileURLWithPath: $0).lastPathComponent }
                proc.arguments = ["-r", "-q", destPath] + relativeInputs
                do {
                    try proc.run()
                    proc.waitUntilExit()
                    return proc.terminationStatus == 0
                } catch {
                    return false
                }
            }.value
            if success {
                core.showMessage(String(localized: "Created \(destination.lastPathComponent)"))
                AppLauncher.showInFinder(destination)
            } else {
                await core.showNotice(
                    title: String(localized: "Couldn’t Compress Files"),
                    message: String(localized: "Creating the zip archive failed."),
                    symbol: "archivebox", tone: .danger)
            }
        }
    }

    func trashMany(_ results: [FileSearchResult]) {
        guard !results.isEmpty else { return }
        clearMultiSelection()
        Task {
            var trashed: [FileSearchResult] = []
            for item in results {
                let ok = await Task.detached(priority: .userInitiated) {
                    (try? FileManager.default.trashItem(at: item.url, resultingItemURL: nil)) != nil
                }.value
                if ok { trashed.append(item) }
            }
            for item in trashed {
                session.remove(item)
            }
            if !trashed.isEmpty {
                core.showMessage(String(localized: "Moved \(trashed.count) items to Trash"))
            }
        }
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
