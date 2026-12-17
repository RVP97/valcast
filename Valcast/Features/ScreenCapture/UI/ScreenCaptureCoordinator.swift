import AppKit

/// Owns all Screen Capture workflows: area/window/fullscreen/previous/scrolling capture,
/// OCR, AI screen queries, MP4/GIF recording, built-in Annotate, and Pinned floating captures.
@MainActor
@Observable
final class ScreenCaptureCoordinator {
    enum Kind {
        case text
        case screenshot
        case fullscreen
        case previousArea
        case scrolling
        case record
        case askAI
        case allInOne

        var command: CommandID {
            switch self {
            case .text: .captureText
            case .screenshot: .captureScreenshot
            case .fullscreen: .captureFullscreen
            case .previousArea: .capturePreviousArea
            case .scrolling: .captureScrolling
            case .record: .recordScreen
            case .askAI: .askAIAboutScreen
            case .allInOne: .captureAllInOne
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
    @ObservationIgnored private let recordingHUD = ScreenCaptureRecordingHUDController()
    @ObservationIgnored private let scrollHUD = ScreenCaptureScrollHUDController()
    @ObservationIgnored private let countdownHUD = ScreenCaptureCountdownHUDController()
    @ObservationIgnored private var capture: Task<Void, Never>?
    @ObservationIgnored private var annotateWindows: [AnnotateWindowController] = []
    @ObservationIgnored private var pinnedWindows: [ScreenCapturePinnedWindowController] = []
    @ObservationIgnored private var lastCapturedRegion: CGRect?
    @ObservationIgnored private var activeRecorder: ScreenCaptureRecorder?
    /// What the running recording was started with, read again by Restart and when it finishes.
    @ObservationIgnored private var activeRecordingSetup: RecordingSetup?
    @ObservationIgnored private var activeScrollSession: ScreenCaptureScrollSession?
    /// All-in-One's Return key repeats whatever it last did, for this run of the app.
    @ObservationIgnored private var lastAllInOneAction = ScreenCaptureAllInOneAction.screenshot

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
        quickAccess.onSaved = { [unowned core] in core.notchCoordinator.noteScreenshotSaved($0) }
        quickAccess.folder = { [weak self] in
            self?.screenshotFolder
                ?? FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0]
        }
        quickAccess.recognizeText = { [weak self] png in
            guard let self else { return }
            Task { try? await self.recognize(png) }
        }
        quickAccess.onAnnotate = { [weak self] png, baseName, savedURL in
            self?.openAnnotate(png: png, baseName: baseName, savedURL: savedURL)
        }
        quickAccess.onPinWindow = { [weak self] png, baseName, savedURL in
            self?.openPinned(png: png, baseName: baseName, savedURL: savedURL)
        }
    }

    func applyEnabled() {
        appIndex.setCommandsVisible(
            [.captureText, .captureScreenshot, .captureFullscreen,
             .capturePreviousArea, .captureScrolling, .recordScreen, .captureAllInOne],
            settings.screenCaptureEnabled)
        appIndex.setCommandsVisible(
            [.askAIAboutScreen], settings.screenCaptureEnabled && settings.aiEnabled)
        guard !settings.screenCaptureEnabled else { return }
        capture?.cancel()
        overlay.cancel()
        quickAccess.dismissAll()
        countdownHUD.dismiss()
        scrollHUD.dismiss()
        activeScrollSession?.stop()
        activeScrollSession = nil
        if let recorder = activeRecorder {
            activeRecorder = nil
            activeRecordingSetup = nil
            recordingHUD.dismiss()
            Task { _ = try? await recorder.stop(discard: true) }
        }
        annotateWindows.forEach { $0.window.close() }
        annotateWindows.removeAll()
        pinnedWindows.forEach { $0.panel.close() }
        pinnedWindows.removeAll()
    }

    func captureText() { start(.text) }
    func captureScreenshot() { start(.screenshot) }
    func captureFullscreen() { start(.fullscreen) }
    func capturePreviousArea() { start(.previousArea) }
    func captureScrolling() { start(.scrolling) }

    /// While a recording runs, the same shortcut stops it, as Record Screen's does.
    func captureAllInOne() {
        if countdownHUD.isRunning { return countdownHUD.cancel() }
        if activeRecorder != nil {
            finishRecording(discard: false)
            return
        }
        start(.allInOne)
    }
    func recordScreen() {
        if countdownHUD.isRunning { return countdownHUD.cancel() }
        if activeRecorder != nil {
            finishRecording(discard: false)
            return
        }
        start(.record)
    }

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

    // MARK: - Capture Orchestration

    private func start(_ kind: Kind) {
        guard settings.screenCaptureEnabled, !overlay.isPresenting else { return }
        paletteCoordinator.hidePalette(restoreFocus: true)
        capture?.cancel()
        capture = Task { await run(kind) }
    }

    private func run(_ kind: Kind) async {
        guard Permissions.hasScreenRecording() else { return await explainPermission(for: kind) }

        if kind == .previousArea {
            guard let region = lastCapturedRegion else {
                core.showMessage(String(localized: "No previous capture area yet"), tone: .neutral)
                return
            }
            await captureAndDeliver(.region(region), kind: .screenshot)
            return
        }

        if kind == .allInOne {
            return await runAllInOne()
        }

        if kind == .fullscreen {
            let delay = settings.screenCaptureTimerDelay.rawValue
            if delay > 0 {
                let completed = await countdownHUD.run(seconds: delay)
                guard completed else { return }
            }
            await captureActiveDisplay()
            return
        }

        let target = await overlay.select(
            allowsWindows: kind != .text && kind != .scrolling,
            freezeScreen: kind == .screenshot && settings.screenCaptureFreezeScreen,
            metrics: settings.interfaceSize.metrics)
        guard let target else { return }

        if case .region(let rect) = target {
            lastCapturedRegion = rect
        }

        if kind == .scrolling {
            if case .region(let rect) = target {
                try? await Task.sleep(for: Self.overlayClearance)
                beginScrollingCapture(region: rect)
            }
            return
        }

        if kind == .record {
            try? await Task.sleep(for: Self.overlayClearance)
            await beginRecording(target: target, format: settings.screenCaptureRecordingFormat)
            return
        }

        let delay = kind == .screenshot ? settings.screenCaptureTimerDelay.rawValue : 0
        if delay > 0 {
            let completed = await countdownHUD.run(seconds: delay)
            guard completed else { return }
        }

        await captureAndDeliver(target, kind: kind)
    }

    private func captureActiveDisplay() async {
        let pointer = NSEvent.mouseLocation
        let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
        guard let screen,
            let num = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
        else { return }
        let displayID = CGDirectDisplayID(num.uint32Value)
        let width = Int((screen.frame.width * screen.backingScaleFactor).rounded())
        let height = Int((screen.frame.height * screen.backingScaleFactor).rounded())
        let hideIcons = settings.screenCaptureHideDesktopIcons
        do {
            try await Task.sleep(for: Self.overlayClearance)
            let image = try await ScreenCaptureRunner.captureDisplay(
                displayID, width: width, height: height, hideDesktopIcons: hideIcons)
            ScreenCaptureSounds.play(.screenshot)
            let png = try await ScreenCaptureRunner.png(image)
            try Task.checkCancellation()
            await deliver(png)
        } catch is CancellationError {
        } catch {
            core.showMessage(String(localized: "Couldn’t capture the screen"), tone: .danger)
        }
    }

    private func captureAndDeliver(_ target: ScreenCaptureTarget, kind: Kind) async {
        let hideIcons = kind != .text && settings.screenCaptureHideDesktopIcons
        do {
            try await Task.sleep(for: Self.overlayClearance)
            let image = try await ScreenCaptureRunner.capture(target, hideDesktopIcons: hideIcons)
            if kind != .text { ScreenCaptureSounds.play(.screenshot) }
            let png = try await ScreenCaptureRunner.png(image)
            try Task.checkCancellation()
            switch kind {
            case .text: try await recognize(png)
            case .screenshot, .fullscreen, .previousArea, .scrolling, .record, .allInOne:
                await deliver(png)
            case .askAI: core.aiChatCoordinator.askAbout(screenshot: png)
            }
        } catch is CancellationError {
        } catch {
            core.showMessage(String(localized: "Couldn’t capture the screen"), tone: .danger)
        }
    }

    // MARK: - All-in-One

    private func runAllInOne() async {
        let choice = await overlay.selectAllInOne(
            highlighting: lastAllInOneAction, metrics: settings.interfaceSize.metrics)
        guard let choice else { return }
        lastAllInOneAction = choice.action
        if case .region(let rect) = choice.target {
            lastCapturedRegion = rect
        }
        switch choice.action {
        case .screenshot:
            let delay = settings.screenCaptureTimerDelay.rawValue
            if delay > 0 {
                guard await countdownHUD.run(seconds: delay) else { return }
            }
            await captureAndDeliver(choice.target, kind: .screenshot)
        case .text:
            await captureAndDeliver(choice.target, kind: .text)
        case .scrolling:
            guard case .region(let rect) = choice.target else { return }
            try? await Task.sleep(for: Self.overlayClearance)
            beginScrollingCapture(region: rect)
        case .recordVideo, .recordGIF:
            try? await Task.sleep(for: Self.overlayClearance)
            await beginRecording(
                target: choice.target, format: choice.action == .recordGIF ? .gif : .mp4)
        }
    }

    // MARK: - Scrolling Capture

    private func beginScrollingCapture(region: CGRect) {
        activeScrollSession?.stop()
        let session = ScreenCaptureScrollSession(region: region)
        activeScrollSession = session
        scrollHUD.show(
            session: session,
            onDone: { [weak self] in self?.finishScrollingCapture(discard: false) },
            onCancel: { [weak self] in self?.finishScrollingCapture(discard: true) })
        session.start()
    }

    private func finishScrollingCapture(discard: Bool) {
        scrollHUD.dismiss()
        guard let session = activeScrollSession else { return }
        session.stop()
        activeScrollSession = nil
        guard !discard, let stitched = session.buildStitchedImage() else { return }
        Task {
            guard let png = try? await ScreenCaptureRunner.png(stitched) else {
                core.showMessage(String(localized: "Couldn’t capture the screen"), tone: .danger)
                return
            }
            await deliver(png)
        }
    }

    // MARK: - Screen & GIF Recording

    private struct RecordingSetup {
        let target: ScreenCaptureTarget
        let format: ScreenCaptureRecordingFormat
        /// Read at the start, so flipping the setting mid-recording can't strand the file.
        let saves: Bool
    }

    private func beginRecording(target: ScreenCaptureTarget, format: ScreenCaptureRecordingFormat) async {
        let microphone = format == .mp4 ? await recordingMicrophone() : .off
        let delay = settings.screenCaptureRecordingCountdown.rawValue
        if delay > 0 {
            guard await countdownHUD.run(seconds: delay) else { return }
        }
        guard !Task.isCancelled, activeRecorder == nil else { return }

        let setup = RecordingSetup(target: target, format: format, saves: settings.screenCaptureSavesRecordings)
        let folder = setup.saves ? screenshotFolder : Self.unsavedRecordingFolder()
        let stamp = ScreenCaptureFileName.stamp(for: .now, calendar: .current)
        let base = String(localized: "Recording \(stamp.day) at \(stamp.time)")
        try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
        let filename = ScreenCaptureRecordingFormatters.uniqueFilename(
            base: base, ext: format.fileExtension, existing: existing)
        let outputURL = folder.appending(path: filename, directoryHint: .notDirectory)

        let recorder = ScreenCaptureRecorder(
            format: format, outputURL: outputURL,
            includeAudio: settings.screenCaptureRecordingAudio, microphone: microphone)
        do {
            try await recorder.start(target: target)
            ScreenCaptureSounds.play(.recordStart)
            activeRecorder = recorder
            activeRecordingSetup = setup
            recordingHUD.show(
                format: format,
                hasMicrophone: microphone != .off,
                onTogglePause: { [weak recorder] paused in recorder?.setPaused(paused) },
                onRestart: { [weak self] in self?.restartRecording() },
                onStop: { [weak self] in self?.finishRecording(discard: false) },
                onCancel: { [weak self] in self?.finishRecording(discard: true) })
        } catch {
            core.showMessage(String(localized: "Couldn’t start screen recording"), tone: .danger)
        }
    }

    /// Asked before the countdown, so the system prompt never lands in the first seconds of a take.
    private func recordingMicrophone() async -> ScreenCaptureMicrophone {
        let choice = settings.screenCaptureMicrophone
        guard choice != .off else { return .off }
        switch Permissions.microphoneAccess() {
        case .authorized: return choice
        case .notDetermined: if await Permissions.requestMicrophoneAccess() { return choice }
        default: break
        }
        core.showMessage(
            String(localized: "Recording without the microphone. Allow Valcast in Privacy & Security."),
            tone: .neutral)
        return .off
    }

    private func restartRecording() {
        guard let recorder = activeRecorder, let setup = activeRecordingSetup else { return }
        recordingHUD.dismiss()
        activeRecorder = nil
        activeRecordingSetup = nil
        capture?.cancel()
        capture = Task {
            _ = try? await recorder.stop(discard: true)
            await beginRecording(target: setup.target, format: setup.format)
        }
    }

    /// In a folder of its own, so the copied file keeps the recording's real name when pasted.
    private static func unsavedRecordingFolder() -> URL {
        let root = AppPaths.applicationSupport().appending(path: "Recordings", directoryHint: .isDirectory)
        removeExpiredRecordings(in: root)
        return root.appending(path: UUID().uuidString, directoryHint: .isDirectory)
    }

    private static func removeExpiredRecordings(in root: URL) {
        let fileManager = FileManager.default
        let folders =
            (try? fileManager.contentsOfDirectory(
                at: root, includingPropertiesForKeys: [.creationDateKey], options: .skipsHiddenFiles)) ?? []
        let dated = folders.compactMap { url in
            (try? url.resourceValues(forKeys: [.creationDateKey]).creationDate).map { (url: url, created: $0) }
        }
        for url in ScreenCaptureUnsavedRecordings.expired(dated, now: .now) {
            try? fileManager.removeItem(at: url)
        }
    }

    private func finishRecording(discard: Bool) {
        recordingHUD.dismiss()
        guard let recorder = activeRecorder else { return }
        activeRecorder = nil
        let saves = activeRecordingSetup?.saves ?? true
        activeRecordingSetup = nil
        Task {
            do {
                if let url = try await recorder.stop(discard: discard) {
                    ScreenCaptureSounds.play(.recordStop)
                    let board = NSPasteboard.general
                    board.clearContents()
                    board.writeObjects([url as NSURL])
                    guard saves else {
                        return core.showMessage(
                            String(localized: "Copied recording to the clipboard"), tone: .success)
                    }
                    NSWorkspace.shared.activateFileViewerSelecting([url])
                    let folderName = FileManager.default.displayName(
                        atPath: url.deletingLastPathComponent().path)
                    core.showMessage(
                        String(localized: "Saved recording to \(folderName)"),
                        tone: .success)
                }
            } catch {
                core.showMessage(String(localized: "Couldn’t finish screen recording"), tone: .danger)
            }
        }
    }

    // MARK: - Built-in Annotate & Pinned Floating Windows

    private func openAnnotate(png: Data, baseName: String, savedURL: URL?) {
        Task {
            guard let image = await ScreenCaptureRunner.decodeImage(from: png) else { return }
            openAnnotate(image: image, baseName: baseName, savedURL: savedURL)
        }
    }

    private func openAnnotate(image: CGImage, baseName: String, savedURL: URL?) {
        let controller = AnnotateWindowController(
            source: image, baseName: baseName, savedURL: savedURL,
            metrics: settings.interfaceSize.metrics,
            actions: .init(
                onCopy: { [weak self] png in self?.copyPNG(png) },
                onSave: { [weak self] png, name, existing in
                    await self?.savePNG(png, baseName: name, existing: existing)
                },
                onPin: { [weak self] img, png, name, existing in
                    self?.openPinned(image: img, png: png, baseName: name, savedURL: existing)
                },
                onCopyText: { [weak self] png in
                    guard let self else { return }
                    Task { try? await self.recognize(png) }
                },
                onClose: { [weak self] closed in
                    self?.annotateWindows.removeAll { $0 === closed }
                }))
        annotateWindows.append(controller)
        controller.show()
    }

    private func openPinned(png: Data, baseName: String, savedURL: URL?) {
        Task {
            guard let image = await ScreenCaptureRunner.decodeImage(from: png) else { return }
            openPinned(image: image, png: png, baseName: baseName, savedURL: savedURL)
        }
    }

    private func openPinned(image: CGImage, png: Data, baseName: String, savedURL: URL?) {
        let controller = ScreenCapturePinnedWindowController(
            image: image, png: png, baseName: baseName, savedURL: savedURL,
            actions: .init(
                onAnnotate: { [weak self] img, name, existing in
                    self?.openAnnotate(image: img, baseName: name, savedURL: existing)
                },
                onCopy: { [weak self] data in self?.copyPNG(data) },
                onSave: { [weak self] data, name, existing in
                    Task { _ = await self?.savePNG(data, baseName: name, existing: existing) }
                },
                onClose: { [weak self] closed in
                    self?.pinnedWindows.removeAll { $0 === closed }
                }))
        pinnedWindows.append(controller)
        controller.show()
    }

    private func copyPNG(_ png: Data) {
        let board = NSPasteboard.general
        board.clearContents()
        board.setData(png, forType: .png)
        core.showMessage(String(localized: "Copied screenshot"), tone: .success)
    }

    private func savePNG(_ png: Data, baseName: String, existing: URL?) async -> URL? {
        let folder = existing?.deletingLastPathComponent() ?? screenshotFolder
        do {
            let url = try await ScreenCaptureRunner.save(png, in: folder, baseName: baseName)
            core.notchCoordinator.noteScreenshotSaved(url)
            core.showMessage(
                String(localized: "Saved to \(FileManager.default.displayName(atPath: folder.path))"),
                tone: .success)
            return url
        } catch {
            core.showMessage(String(localized: "Couldn’t save the screenshot"), tone: .danger)
            return nil
        }
    }

    // MARK: - OCR & Delivery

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
            ScreenCaptureSounds.play(.ocr)
            hud.show(.code(payload: payload, url: ScreenCaptureReading.actionableURL(in: payload)))
        case .text(let raw):
            let text = ScreenCaptureReading.cleaned(raw)
            guard !text.isEmpty else {
                return core.showMessage(String(localized: "No text found"), tone: .neutral)
            }
            Paster.copyPlainText(text)
            ScreenCaptureSounds.play(.ocr)
            hud.show(.text(preview: text, url: ScreenCaptureReading.actionableURL(in: text)))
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
                if let saved { core.notchCoordinator.noteScreenshotSaved(saved) }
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
