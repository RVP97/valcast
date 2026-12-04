import AppKit
import CoreServices
import Observation

/// Owns Script Commands: the folders' scripts as launcher rows, the one run funnel, inline output.
@MainActor
@Observable
final class ScriptCommandCoordinator {
    private(set) var scripts: [ScriptCommand] = []
    private(set) var issues: [ScriptCommandIssue] = []
    private(set) var entries: [AppEntry] = []
    /// The line each inline script last printed, keyed by path; it becomes the row's subtitle.
    private(set) var inlineOutput: [String: String] = [:]

    private let settings: AppSettings
    private let appIndex: AppIndex
    private let hotKeys: HotKeyManager
    private let favorites: FavoritesStore
    private let visibility: VisibilityStore
    private let ranking: LauncherRankingStore
    private let aliases: AliasStore
    private let paletteCoordinator: PaletteCoordinator
    private let settingsCoordinator: SettingsCoordinator
    private let customCommandCoordinator: CustomCommandCoordinator
    /// Dialog and message-HUD presentation only — never for state this type owns.
    private unowned let core: AppCore
    @ObservationIgnored private var watcher: FileSystemWatcher?
    @ObservationIgnored private var watchedFolders: [String] = []
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var scanGeneration = 0
    @ObservationIgnored private var refreshTask: Task<Void, Never>?
    @ObservationIgnored private var lastInlineRun: [String: ContinuousClock.Instant] = [:]
    @ObservationIgnored private var inlineRunning: Set<String> = []

    private static var homeDirectory: String { NSHomeDirectory() }

    init(
        settings: AppSettings, appIndex: AppIndex, hotKeys: HotKeyManager,
        favorites: FavoritesStore, visibility: VisibilityStore, ranking: LauncherRankingStore,
        aliases: AliasStore, paletteCoordinator: PaletteCoordinator,
        settingsCoordinator: SettingsCoordinator, customCommandCoordinator: CustomCommandCoordinator,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.hotKeys = hotKeys
        self.favorites = favorites
        self.visibility = visibility
        self.ranking = ranking
        self.aliases = aliases
        self.paletteCoordinator = paletteCoordinator
        self.settingsCoordinator = settingsCoordinator
        self.customCommandCoordinator = customCommandCoordinator
        self.core = core
    }

    func script(entryID: String) -> ScriptCommand? {
        scripts.first { $0.entryID == entryID }
    }

    func entry(id entryID: String) -> AppEntry? {
        entries.first { $0.id == entryID }
    }

    // MARK: - Feature presence

    /// Off forgets the scripts and stops watching, but frees nothing a later read could restore.
    func applyPresence() {
        appIndex.setCommandsVisible(
            Set(SettingsTab.scriptCommands.ownedCommands), settings.scriptCommandsEnabled)
        guard settings.scriptCommandsEnabled else {
            watcher = nil
            watchedFolders = []
            scanTask?.cancel()
            scanTask = nil
            scanGeneration &+= 1
            refreshTask?.cancel()
            refreshTask = nil
            scripts = []
            issues = []
            entries = []
            inlineOutput = [:]
            lastInlineRun = [:]
            appIndex.setScriptCommands([])
            return
        }
        watchFolders()
        rescan()
    }

    /// FSEvents reports a whole burst of saves after its one-second latency, so one rescan follows.
    private func watchFolders() {
        let folders = settings.scriptCommandDirectories.map {
            ScriptCommandScanner.expanded($0, home: Self.homeDirectory)
        }
        guard folders != watchedFolders else { return }
        watchedFolders = folders
        let existing = folders.filter { FileManager.default.fileExists(atPath: $0) }
        watcher =
            existing.isEmpty
            ? nil
            : FileSystemWatcher(
                paths: existing, since: FSEventStreamEventId(kFSEventStreamEventIdSinceNow),
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.rescan() }
            }
    }

    /// Off the main actor; a read overtaken by a newer one, or by a switch-off, is dropped.
    func rescan() {
        guard settings.scriptCommandsEnabled else { return }
        scanGeneration &+= 1
        let generation = scanGeneration
        let directories = settings.scriptCommandDirectories
        scanTask?.cancel()
        scanTask = Task {
            let result = await ScriptCommandScanner.scan(
                directories: directories, homeDirectory: Self.homeDirectory)
            guard !Task.isCancelled, generation == scanGeneration, settings.scriptCommandsEnabled,
                directories == settings.scriptCommandDirectories
            else { return }
            scanTask = nil
            apply(result, directories: directories)
        }
    }

    private func apply(_ result: ScriptCommandScanner.Result, directories: [String]) {
        if result.commands != scripts { scripts = result.commands }
        if result.issues != issues { issues = result.issues }
        let live = Set(scripts.map(\.path))
        inlineOutput = inlineOutput.filter { live.contains($0.key) }
        lastInlineRun = lastInlineRun.filter { live.contains($0.key) }
        publishEntries()
        // The main app owns cross-store references; Settings only reads them.
        guard core.mainApp == nil else { return }
        removeReferences(toScriptsMissingFrom: result, directories: directories)
    }

    /// A script can name a separate dark-mode icon.
    func appearanceChanged() {
        guard settings.scriptCommandsEnabled, !scripts.isEmpty else { return }
        publishEntries()
    }

    private func publishEntries() {
        let isDark = NSApp.effectiveAppearance.isDark
        let built = scripts.map { entry(for: $0, isDark: isDark) }
        guard built != entries else { return }
        entries = built
        appIndex.setScriptCommands(built)
    }

    private func entry(for script: ScriptCommand, isDark: Bool) -> AppEntry {
        var entry = AppEntry(
            id: script.entryID, name: script.title, url: URL(fileURLWithPath: script.path),
            bundleID: nil, kind: .scriptCommand)
        entry.ownerName = script.packageName
        entry.subtitle = inlineOutput[script.path]
        entry.iconOverride = script.icon(isDark: isDark).flatMap(Self.entryIcon)
        return entry
    }

    /// A remote icon is never fetched, so it keeps the default tile rather than a blank square.
    private static func entryIcon(_ icon: ScriptCommand.Icon) -> EntryIcon? {
        switch icon {
        case .emoji(let text): return .emoji(text)
        case .file(let path):
            guard FileManager.default.fileExists(atPath: path) else { return nil }
            return .artwork(path: path, extent: IconCache.appIconExtent)
        case .remote: return nil
        }
    }

    /// A script that only failed to parse keeps its references: a half-saved header is not a delete.
    private func removeReferences(
        toScriptsMissingFrom result: ScriptCommandScanner.Result, directories: [String]
    ) {
        let keys =
            Array(aliases.aliases.keys) + favorites.keys + visibility.hiddenItemKeys
            + ranking.visits.keys + hotKeys.boundScriptCommandEntryIDs
        let live = Set(
            result.commands.map(\.entryID)
                + result.issues.map { ScriptCommand.entryIDPrefix + $0.path })
        let configured = Set(
            directories.map { ScriptCommandScanner.expanded($0, home: Self.homeDirectory) })
        let stale = ScriptCommand.staleEntryIDs(
            referencedBy: keys, live: live, readableDirectories: result.readableDirectories,
            configuredDirectories: configured)
        guard !stale.isEmpty else { return }
        let bound = Set(hotKeys.boundScriptCommandEntryIDs)
        for entryID in stale.intersection(bound) {
            let action = HotKeyAction.scriptCommand(entryID: entryID)
            if hotKeys.recordingAction == action { hotKeys.recordingAction = nil }
            hotKeys.setBinding(nil, for: action)
        }
        favorites.remove(keys: stale)
        visibility.removeItemKeys(stale)
        aliases.removeKeys(stale)
        for entryID in stale {
            ranking.reset(itemKey: entryID)
        }
    }

    // MARK: - Folders

    func chooseDirectory() {
        let panel = NSOpenPanel()
        panel.canChooseDirectories = true
        panel.canChooseFiles = false
        panel.allowsMultipleSelection = false
        panel.prompt = String(localized: "Add")
        panel.message = String(localized: "Choose a folder of script commands.")
        NSApp.activate()
        guard panel.runModal() == .OK, let url = panel.url else { return }
        let path = (url.path as NSString).abbreviatingWithTildeInPath
        let home = Self.homeDirectory
        let expanded = ScriptCommandScanner.expanded(path, home: home)
        guard
            !settings.scriptCommandDirectories.contains(where: {
                ScriptCommandScanner.expanded($0, home: home) == expanded
            })
        else { return }
        settings.scriptCommandDirectories.append(path)
        applyPresence()
    }

    func removeDirectory(_ directory: String) {
        settings.scriptCommandDirectories.removeAll { $0 == directory }
        applyPresence()
    }

    func revealDirectory(_ directory: String) {
        let path = ScriptCommandScanner.expanded(directory, home: Self.homeDirectory)
        NSWorkspace.shared.activateFileViewerSelecting([URL(fileURLWithPath: path)])
    }

    // MARK: - Creating

    /// The launcher's **Create Script Command**: writes the template and shows it in Finder.
    func createScriptCommand() async {
        guard settings.scriptCommandsEnabled else { return }
        if paletteCoordinator.isVisible { paletteCoordinator.hidePalette(restoreFocus: false) }
        guard !settings.scriptCommandDirectories.isEmpty else {
            await core.showNotice(
                title: String(localized: "No Script Folder"),
                message: String(localized: "Add a script folder in Settings first."),
                symbol: ScriptCommand.sfSymbol, tone: .neutral)
            settingsCoordinator.showSettings(tab: .scriptCommands)
            return
        }
        do {
            let url = try writeTemplate()
            core.showMessage(String(localized: "Script created"))
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            await core.showNotice(
                title: String(localized: "Couldn’t Create Script"),
                message: error.localizedDescription, symbol: ScriptCommand.sfSymbol, tone: .danger)
        }
    }

    /// Executable from the start, so the new file is a command as soon as the folder is read.
    @discardableResult
    func writeTemplate() throws -> URL {
        guard let first = settings.scriptCommandDirectories.first else {
            throw CocoaError(.fileNoSuchFile)
        }
        let folder = ScriptCommandScanner.expanded(first, home: Self.homeDirectory)
        let existing = Set((try? FileManager.default.contentsOfDirectory(atPath: folder)) ?? [])
        let url = URL(fileURLWithPath: folder)
            .appendingPathComponent(ScriptCommandTemplate.fileName(avoiding: existing))
        try Data(ScriptCommandTemplate.source.utf8).write(to: url, options: .withoutOverwriting)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: url.path)
        rescan()
        return url
    }

    // MARK: - Running

    /// The one funnel for a launcher row and a global shortcut, so no gate can be skipped.
    func run(entryID: String, values: [String: String] = [:]) {
        guard settings.scriptCommandsEnabled, let script = script(entryID: entryID) else { return }
        guard let arguments = script.positionalValues(from: values) else {
            if let entry = entry(id: entryID) {
                paletteCoordinator.showArguments(of: entry, values: values)
            }
            return
        }
        perform(script, arguments: arguments)
    }

    private func perform(_ script: ScriptCommand, arguments: [String]) {
        let mode = script.effectiveMode
        // Focus goes back first: a script usually acts on whatever the user was in.
        if paletteCoordinator.isVisible {
            paletteCoordinator.hidePalette(restoreFocus: mode != .fullOutput)
        }
        Task {
            if script.needsConfirmation {
                guard
                    await core.confirm(
                        title: script.title,
                        message: String(
                            localized: "Are you sure you want to run this script?\n\n\(script.path)"),
                        symbol: ScriptCommand.sfSymbol, confirmTitle: String(localized: "Run"),
                        tone: .neutral, confirmRole: .standard)
                else { return }
            }
            guard settings.scriptCommandsEnabled else { return }
            guard mode != .fullOutput else {
                return streamOutput(of: script, arguments: arguments)
            }
            let result = await ShellCommandRunner.run(
                script.shellCommand, arguments: arguments, workingDirectory: script.workingDirectory)
            if mode == .inline { recordInline(script, result: result) }
            report(script, mode: mode, result: result)
        }
    }

    private func streamOutput(of script: ScriptCommand, arguments: [String]) {
        let command = CustomCommand(
            name: script.title, command: script.shellCommand, showsOutput: true,
            workingDirectory: script.workingDirectory, iconSymbol: ScriptCommand.sfSymbol)
        customCommandCoordinator.streamScriptOutput(
            of: command, arguments: arguments, shownText: script.path,
            rerun: { [weak self] in self?.perform(script, arguments: arguments) })
    }

    private func report(_ script: ScriptCommand, mode: ScriptCommand.Mode, result: ShellCommandResult) {
        switch ScriptCommandOutputPolicy.report(
            mode: mode, succeeded: result.succeeded, standardOutput: result.standardOutput,
            standardError: result.standardError)
        {
        case .nothing:
            break
        case .message(let line):
            core.showMessage(line ?? String(localized: "Ran \(script.title)"))
        case .failure(let line):
            core.showMessage(line ?? failureSummary(script, result: result), tone: .danger)
        }
    }

    private func failureSummary(_ script: ScriptCommand, result: ShellCommandResult) -> String {
        switch result.termination {
        case .launchFailed(let detail): return detail
        case .exited(let status): return String(localized: "\(script.title) exited with status \(status).")
        case .stopped: return String(localized: "Stopped")
        }
    }

    // MARK: - Inline output

    /// Each launcher open refreshes what is due, then keeps refreshing while the launcher stays up.
    func launcherShown() {
        guard settings.scriptCommandsEnabled else { return }
        refreshTask?.cancel()
        refreshTask = Task { [weak self] in
            while !Task.isCancelled {
                guard let wait = self?.refreshDueInlineScripts() else { return }
                try? await Task.sleep(for: wait)
            }
        }
    }

    /// Runs what is due and answers how long until the next one; nil once nothing is left to do.
    private func refreshDueInlineScripts() -> Duration? {
        guard settings.scriptCommandsEnabled, paletteCoordinator.isVisible else { return nil }
        // A required value has no one to ask while the row merely sits in the list.
        let refreshed = scripts.filter {
            $0.effectiveMode == .inline && !$0.needsConfirmation
                && $0.arguments.allSatisfy(\.isOptional)
        }
        .prefix(ScriptCommand.refreshedInlineLimit)
        guard !refreshed.isEmpty else { return nil }
        let now = ContinuousClock.now
        var nextDue: Duration = .seconds(Int.max / 2)
        for script in refreshed {
            let interval = Duration.seconds(script.refreshSeconds ?? ScriptCommand.minimumRefreshSeconds)
            let due = lastInlineRun[script.path].map { $0 + interval } ?? now
            if due <= now {
                runInline(script)
                nextDue = min(nextDue, interval)
            } else {
                nextDue = min(nextDue, due - now)
            }
        }
        return max(nextDue, .seconds(1))
    }

    private func runInline(_ script: ScriptCommand) {
        guard inlineRunning.insert(script.path).inserted else { return }
        lastInlineRun[script.path] = .now
        Task {
            let result = await ShellCommandRunner.run(
                script.shellCommand, arguments: script.arguments.map { _ in "" },
                workingDirectory: script.workingDirectory)
            inlineRunning.remove(script.path)
            recordInline(script, result: result)
        }
    }

    /// Dropped when the script went away or the feature switched off while it ran.
    private func recordInline(_ script: ScriptCommand, result: ShellCommandResult) {
        guard settings.scriptCommandsEnabled, scripts.contains(where: { $0.path == script.path })
        else { return }
        let line = ScriptCommandOutputPolicy.inlineLine(
            succeeded: result.succeeded, standardOutput: result.standardOutput,
            standardError: result.standardError)
        guard inlineOutput[script.path] != line else { return }
        inlineOutput[script.path] = line
        publishEntries()
    }
}
