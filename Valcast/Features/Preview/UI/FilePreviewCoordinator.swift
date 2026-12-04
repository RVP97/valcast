import AppKit
import SwiftUI

/// Owns the Universal File Preview window, off-main document loading, and zero-cost teardown.
@MainActor
@Observable
final class FilePreviewCoordinator {
    static let commands: Set<CommandID> = [
        .previewSelectedFile, .previewFile
    ]

    private let settings: AppSettings
    private let appIndex: AppIndex
    private unowned let core: AppCore

    let session = FilePreviewSession()
    @ObservationIgnored private var windowController: FilePreviewWindowController?
    @ObservationIgnored private var finderSpaceMonitor: FilePreviewFinderSpaceMonitor?
    @ObservationIgnored private var loadTask: Task<Void, Never>?
    @ObservationIgnored private var hexTask: Task<Void, Never>?
    @ObservationIgnored private var sqliteTask: Task<Void, Never>?
    @ObservationIgnored private var hashTask: Task<Void, Never>?
    @ObservationIgnored private var loadGeneration: Int = 0
    @ObservationIgnored private var onDismissCallback: (() -> Void)?

    init(settings: AppSettings, appIndex: AppIndex, core: AppCore) {
        self.settings = settings
        self.appIndex = appIndex
        self.core = core
    }

    var isVisible: Bool { windowController?.isVisible == true }

    func applyEnabled() {
        appIndex.setCommandsVisible(Self.commands, settings.filePreviewEnabled)
        guard settings.filePreviewEnabled else {
            teardown()
            return
        }
        applyFinderSpace()
    }

    func applyFinderSpace() {
        let shouldRun = settings.filePreviewEnabled && settings.filePreviewReplacesFinderSpace
        guard shouldRun else {
            finderSpaceMonitor?.stop()
            finderSpaceMonitor = nil
            return
        }
        if finderSpaceMonitor == nil {
            let monitor = FilePreviewFinderSpaceMonitor()
            monitor.onFinderSpacePressed = { [weak self] axURLs in
                self?.handleFinderSpace(axURLs: axURLs)
            }
            finderSpaceMonitor = monitor
        }
        finderSpaceMonitor?.start()
    }

    func prepareForTermination() {
        teardown()
    }

    func closeWindowIfKey() -> Bool {
        windowController?.closeIfKey() ?? false
    }

    func dismiss() {
        windowController?.close()
    }

    // MARK: - Entry Points

    func previewSelectedFinderFile() {
        guard settings.filePreviewEnabled else { return }
        Task { @MainActor [weak self] in
            guard let self else { return }
            let finderURLs = await FilePreviewFinderReader.selectedFinderURLs()
            let targets = finderURLs.isEmpty ? FilePreviewFinderReader.clipboardFileURLs() : finderURLs
            guard !targets.isEmpty else {
                self.core.showMessage(
                    String(localized: "Select a file in Finder or copy one to preview"),
                    tone: .neutral)
                return
            }
            self.preview(urls: targets, initialIndex: 0)
        }
    }

    func previewChosenFile() {
        guard settings.filePreviewEnabled else { return }
        let chosen = FilePreviewFinderReader.chooseFiles()
        guard !chosen.isEmpty else { return }
        preview(urls: chosen, initialIndex: 0)
    }

    func preview(
        urls: [URL],
        initialIndex: Int = 0,
        onDismiss: (() -> Void)? = nil
    ) {
        guard settings.filePreviewEnabled, !urls.isEmpty else { return }

        // Toggle closed if re-invoked for the exact single URL currently visible.
        if isVisible, urls.count == 1, session.urls == urls, session.currentIndex == 0 {
            windowController?.close()
            return
        }

        let clampedIndex = min(max(initialIndex, 0), urls.count - 1)
        onDismissCallback = onDismiss
        applyPreferencesToSession()
        session.urls = urls
        session.currentIndex = clampedIndex

        presentWindow(title: urls[clampedIndex].lastPathComponent)
        loadCurrentFile()
    }

    // MARK: - Navigation & Actions

    func stepFile(by delta: Int) {
        let next = session.currentIndex + delta
        guard next >= 0, next < session.urls.count else { return }
        session.currentIndex = next
        if let url = session.currentURL {
            windowController?.updateTitle(url.lastPathComponent)
        }
        loadCurrentFile()
    }

    func openCurrentInDefaultApp() {
        guard let url = session.currentURL else { return }
        NSWorkspace.shared.open(url)
    }

    func revealCurrentInFinder() {
        guard let url = session.currentURL else { return }
        NSWorkspace.shared.activateFileViewerSelecting([url])
    }

    func copyCurrentPath() {
        guard let url = session.currentURL else { return }
        copyText(url.path, hudMessage: String(localized: "Copied path"))
    }

    func copyText(_ text: String, hudMessage: String) {
        let pasteboard = NSPasteboard.general
        pasteboard.clearContents()
        pasteboard.setString(text, forType: .string)
        core.showMessage(hudMessage, tone: .success)
    }

    func ensureHexPageLoaded(pageIndex: Int) {
        if let existing = session.hexSlice, existing.pageIndex == pageIndex { return }
        loadHexPage(pageIndex: pageIndex)
    }

    func loadHexPage(pageIndex: Int) {
        guard let url = session.currentURL else { return }
        hexTask?.cancel()
        session.hexPage = max(0, pageIndex)
        session.isLoadingHex = true
        let generation = loadGeneration
        let totalBytes = session.document?.metadata.byteCount
        hexTask = Task { @MainActor [weak self] in
            let slice = await Task.detached(priority: .userInitiated) {
                FilePreviewLoader.readHexPage(
                    url: url, pageIndex: max(0, pageIndex), totalBytes: totalBytes)
            }.value
            guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
            self.session.hexSlice = slice
            self.session.isLoadingHex = false
        }
    }

    func selectSQLiteTable(_ summary: SQLiteTableSummary) {
        guard let url = session.currentURL else { return }
        session.selectedSQLiteTable = summary.name
        loadSQLitePage(url: url, table: summary.name, totalRows: summary.rowCount, offset: 0)
    }

    func stepSQLitePage(delta: Int) {
        guard let url = session.currentURL,
              let page = session.sqliteTablePage
        else { return }
        let nextOffset = max(0, page.offset + delta * page.limit)
        guard nextOffset < page.totalRowCount else { return }
        loadSQLitePage(url: url, table: page.tableName, totalRows: page.totalRowCount, offset: nextOffset)
    }

    func computeSHA256() {
        guard let url = session.currentURL, !session.isComputingSHA256 else { return }
        hashTask?.cancel()
        session.isComputingSHA256 = true
        let generation = loadGeneration
        hashTask = Task { @MainActor [weak self] in
            let digest = await FilePreviewLoader.computeSHA256(url: url)
            guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
            self.session.computedSHA256 = digest
            self.session.isComputingSHA256 = false
        }
    }

    // MARK: - Private

    private func presentWindow(title: String) {
        let controller = windowController ?? makeWindowController()
        windowController = controller
        controller.show(title: title) {
            FilePreviewRootView(coordinator: self)
        }
    }

    private func makeWindowController() -> FilePreviewWindowController {
        let controller = FilePreviewWindowController(activation: core.activationPolicy) { [weak self] in
            self?.handleWindowClosed()
        }
        controller.onEscapePress = { [weak self] in
            guard let self, self.session.showFindBar else { return false }
            self.session.showFindBar = false
            return true
        }
        controller.onStepFile = { [weak self] delta in
            self?.stepFile(by: delta)
        }
        controller.onFindCommand = { [weak self] in
            self?.session.showFindBar = true
        }
        controller.onToggleInspector = { [weak self] in
            self?.session.showInspector.toggle()
        }
        return controller
    }

    private func applyPreferencesToSession() {
        session.wordWrap = settings.filePreviewWordWrap
        session.codeFontSize = settings.filePreviewCodeFontSize
        session.imageBackdrop = settings.filePreviewImageBackdrop
        if !isVisible {
            session.showInspector = settings.filePreviewShowInspector
        }
    }

    private func loadCurrentFile() {
        guard let url = session.currentURL else { return }
        cancelAllTasks()
        loadGeneration += 1
        let generation = loadGeneration
        session.resetForNewFile()
        session.isLoading = true

        loadTask = Task(priority: .userInitiated) { @MainActor [weak self] in
            do {
                let doc = try await FilePreviewLoader.load(url: url)
                guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
                self.session.document = doc
                self.session.isLoading = false
                if case .sqlite(let db) = doc.payload {
                    self.session.selectedSQLiteTable = db.initialPage?.tableName ?? db.tables.first?.name
                    self.session.sqliteTablePage = db.initialPage
                } else if case .hexBinary(let slice) = doc.payload {
                    self.session.hexSlice = slice
                }
            } catch is CancellationError {
                return
            } catch {
                guard let self, self.loadGeneration == generation else { return }
                self.session.isLoading = false
                self.session.errorMessage = error.localizedDescription
            }
        }
    }

    private func loadSQLitePage(url: URL, table: String, totalRows: Int, offset: Int) {
        sqliteTask?.cancel()
        session.isLoadingSQLitePage = true
        let generation = loadGeneration
        sqliteTask = Task(priority: .userInitiated) { @MainActor [weak self] in
            let page = await SQLitePreviewModel.readPageAsync(
                databaseURL: url, table: table, totalRowCount: totalRows, offset: offset)
            guard let self, !Task.isCancelled, self.loadGeneration == generation else { return }
            self.session.sqliteTablePage = page
            self.session.isLoadingSQLitePage = false
        }
    }

    private func cancelAllTasks() {
        loadTask?.cancel()
        loadTask = nil
        hexTask?.cancel()
        hexTask = nil
        sqliteTask?.cancel()
        sqliteTask = nil
        hashTask?.cancel()
        hashTask = nil
    }

    private func handleWindowClosed() {
        cancelAllTasks()
        loadGeneration += 1
        session.releaseAllMemory()
        windowController = nil
        let callback = onDismissCallback
        onDismissCallback = nil
        callback?()
    }

    private func handleFinderSpace(axURLs: [URL]) {
        guard settings.filePreviewEnabled, settings.filePreviewReplacesFinderSpace else { return }
        if !axURLs.isEmpty {
            preview(urls: axURLs, initialIndex: 0)
            return
        }
        Task { @MainActor [weak self] in
            guard let self, self.settings.filePreviewEnabled,
                self.settings.filePreviewReplacesFinderSpace
            else { return }
            let urls = await FilePreviewFinderReader.selectedFinderURLs()
            guard !urls.isEmpty else { return }
            self.preview(urls: urls, initialIndex: 0)
        }
    }

    private func teardown() {
        finderSpaceMonitor?.stop()
        finderSpaceMonitor = nil
        cancelAllTasks()
        loadGeneration += 1
        onDismissCallback = nil
        windowController?.close()
        windowController = nil
        session.releaseAllMemory()
    }
}
