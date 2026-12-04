import AppKit

/// Capture Text from Screen and Capture Screenshot to Clipboard: select, capture, copy, report.
@MainActor
@Observable
final class ScreenCaptureCoordinator {
    enum Kind {
        case text
        case screenshot
        case askAI

        var command: CommandID {
            switch self {
            case .text: .captureText
            case .screenshot: .captureScreenshot
            case .askAI: .askAIAboutScreen
            }
        }
    }

    /// Long enough for the window server to composite a frame without the overlay in it.
    private static let overlayClearance: Duration = .milliseconds(60)
    private static let thumbnailPixels = Int(Theme.Size.screenCaptureThumbnail * 4)

    private let settings: AppSettings
    private let appIndex: AppIndex
    private let paletteCoordinator: PaletteCoordinator
    private let hud: ScreenCaptureHUDController
    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private let overlay = ScreenCaptureOverlayController()
    @ObservationIgnored private let quickAccess: ScreenCaptureQuickAccessController
    @ObservationIgnored private var capture: Task<Void, Never>?

    init(
        settings: AppSettings, appIndex: AppIndex, paletteCoordinator: PaletteCoordinator,
        hud: ScreenCaptureHUDController, core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.hud = hud
        self.core = core
        quickAccess = ScreenCaptureQuickAccessController { [unowned core] in core.showMessage($0, tone: $1) }
        quickAccess.folder = { [weak self] in
            self?.screenshotFolder
                ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        }
        quickAccess.recognizeText = { [weak self] png in
            guard let self else { return }
            Task { try? await self.recognize(png) }
        }
    }

    func applyEnabled() {
        appIndex.setCommandsVisible([.captureText, .captureScreenshot], settings.screenCaptureEnabled)
        appIndex.setCommandsVisible(
            [.askAIAboutScreen], settings.screenCaptureEnabled && settings.aiEnabled)
        guard !settings.screenCaptureEnabled else { return }
        capture?.cancel()
        overlay.cancel()
        quickAccess.dismissAll()
    }

    func captureText() { start(.text) }

    func captureScreenshot() { start(.screenshot) }

    /// Needs both switches: the screen is read by this feature and the picture is sent by AI's.
    func askAIAboutScreen() {
        guard settings.aiEnabled else { return }
        start(.askAI)
    }

    /// The folder screenshots are saved in: the chosen one, else the Desktop.
    var screenshotFolder: URL {
        guard let chosen = settings.screenCaptureFolder, AppPaths.isFolderPath(chosen) else {
            return FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        }
        return URL(filePath: (chosen as NSString).expandingTildeInPath, directoryHint: .isDirectory)
    }

    func chooseScreenshotFolder() {
        guard
            let url = FolderPicker.choose(
                message: String(localized: "Choose the folder screenshots are saved in."),
                startingAt: screenshotFolder)
        else { return }
        let desktop = FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        let chosen = url.standardizedFileURL.resolvingSymlinksInPath()
        settings.screenCaptureFolder =
            chosen.path == desktop.resolvingSymlinksInPath().path
            ? nil : (chosen.path as NSString).abbreviatingWithTildeInPath
    }

    func resetScreenshotFolder() {
        settings.screenCaptureFolder = nil
    }

    private func start(_ kind: Kind) {
        guard settings.screenCaptureEnabled, !overlay.isPresenting else { return }
        paletteCoordinator.hidePalette(restoreFocus: true)
        capture?.cancel()
        capture = Task { await run(kind) }
    }

    private func run(_ kind: Kind) async {
        guard Permissions.hasScreenRecording() else { return await explainPermission(for: kind) }
        let target = await overlay.select(
            allowsWindows: kind != .text, metrics: settings.interfaceSize.metrics)
        guard let target else { return }
        do {
            try await Task.sleep(for: Self.overlayClearance)
            let image = try await ScreenCaptureRunner.capture(target)
            let png = try await ScreenCaptureRunner.png(image)
            try Task.checkCancellation()
            switch kind {
            case .text: try await recognize(png)
            case .screenshot: await deliver(png)
            case .askAI: core.aiChatCoordinator.askAbout(screenshot: png)
            }
        } catch is CancellationError {
        } catch {
            core.showMessage(String(localized: "Couldn’t capture the screen"), tone: .danger)
        }
    }

    /// Vision runs in the clipboard's text helper, so its memory never stays in the app.
    private func recognize(_ png: Data) async throws {
        core.showProgress(String(localized: "Reading text…"))
        do {
            try await read(png)
        } catch is CancellationError {
            core.hideProgress()
            throw CancellationError()
        }
    }

    private func read(_ png: Data) async throws {
        let changeCount = NSPasteboard.general.changeCount
        let scratch = try await ScreenCaptureRunner.writeScratch(png)
        let mode: ScreenCaptureReading.Mode = settings.screenCaptureDetectsCodes ? .codes : .text
        let output: String
        do {
            output = try await ClipboardTextWorker.run(
                [ScreenCaptureReading.helperCommand, scratch.path, mode.rawValue])
            await ScreenCaptureRunner.remove(scratch)
        } catch {
            await ScreenCaptureRunner.remove(scratch)
            guard !(error is CancellationError) else { throw error }
            return core.showMessage(String(localized: "Couldn’t read the text"), tone: .danger)
        }
        try Task.checkCancellation()
        guard let reading = ScreenCaptureReading(decoding: output) else {
            return core.showMessage(String(localized: "Couldn’t read the text"), tone: .danger)
        }
        guard NSPasteboard.general.changeCount == changeCount else {
            return core.showMessage(
                String(localized: "Clipboard changed, text not copied"), tone: .neutral)
        }
        switch reading {
        case .code(let payload):
            Paster.copyPlainText(payload)
            hud.show(.code(payload: payload))
        case .text(let raw):
            let text = ScreenCaptureReading.cleaned(raw)
            guard !text.isEmpty else {
                return core.showMessage(String(localized: "No text found"), tone: .neutral)
            }
            Paster.copyPlainText(text)
            hud.show(.text(preview: text))
        }
    }

    /// Unmarked, so the screenshot enters Clipboard History like any other copied image.
    private func deliver(_ png: Data) async {
        let board = NSPasteboard.general
        board.clearContents()
        board.setData(png, forType: .png)
        let baseName = fileBaseName()
        var saved: URL?
        var savedIn: String?
        if settings.screenCaptureSavesScreenshots {
            let folder = screenshotFolder
            do {
                saved = try await ScreenCaptureRunner.save(png, in: folder, baseName: baseName)
                savedIn = FileManager.default.displayName(atPath: folder.path)
            } catch {
                return core.showMessage(
                    String(localized: "Copied, but couldn’t save the screenshot"), tone: .danger)
            }
        }
        if settings.screenCaptureQuickAccess, await showQuickAccess(png, saved: saved, baseName: baseName) {
            return
        }
        let thumbnail = await ScreenCaptureRunner.thumbnail(of: png, maximumPixels: Self.thumbnailPixels)
        hud.show(.screenshot(thumbnail: thumbnail, savedIn: savedIn))
    }

    /// The card stands in for the pill, so it shows whether or not the capture was saved.
    private func showQuickAccess(_ png: Data, saved: URL?, baseName: String) async -> Bool {
        let file: URL
        if let saved {
            file = saved
        } else {
            guard let scratch = try? await ScreenCaptureRunner.writeQuickAccessFile(png, baseName: baseName)
            else { return false }
            file = scratch
        }
        let thumbnail = await ScreenCaptureRunner.thumbnail(
            of: png, maximumPixels: ScreenCaptureQuickAccessController.thumbnailPixels)
        guard let thumbnail, !Task.isCancelled, settings.screenCaptureEnabled else {
            if saved == nil { await ScreenCaptureRunner.remove(file.deletingLastPathComponent()) }
            return thumbnail != nil
        }
        quickAccess.show(
            thumbnail: thumbnail, file: file, isScratch: saved == nil, baseName: baseName,
            corner: settings.screenCaptureQuickAccessCorner, metrics: settings.interfaceSize.metrics)
        return true
    }

    private func fileBaseName() -> String {
        let stamp = ScreenCaptureFileName.stamp(for: .now, calendar: .current)
        return String(localized: "Screenshot \(stamp.day) at \(stamp.time)")
    }

    private func explainPermission(for kind: Kind) async {
        let opens = await core.confirm(
            title: String(localized: "Allow Screen Recording"),
            message: String(
                localized: """
                    Screen Capture reads the screen only when you ask it to. Turn on Valcast under \
                    Privacy & Security › Screen & System Audio Recording, then try again.
                    """),
            symbol: kind.command.sfSymbol, confirmTitle: String(localized: "Open System Settings"),
            tone: .neutral, confirmRole: .standard, dismissTitle: String(localized: "Not Now"))
        guard opens else { return }
        Permissions.requestScreenRecording()
        Permissions.openScreenRecordingSettings()
    }
}
