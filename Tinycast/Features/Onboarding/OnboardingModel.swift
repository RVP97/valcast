import AppKit
import Foundation
import Observation

@MainActor
@Observable
final class OnboardingModel {
    enum Step: Int, CaseIterable {
        case welcome, layout, permissions, importData, ready
    }

    /// The launcher a switcher is leaving; the import step is offered only when one is found.
    enum ImportSource: CaseIterable, Hashable {
        case raycast, alfred
    }

    enum ImportStatus {
        case success(String)
        case failure(String)
    }

    var step: Step = .welcome {
        didSet { movesForward = step.rawValue > oldValue.rawValue }
    }

    @ObservationIgnored private(set) var movesForward = true
    let shortcut: OnboardingShortcutSession
    private(set) var file: URL?
    var passphrase = ""
    private(set) var importing = false
    private(set) var status: ImportStatus?
    var selection: RaycastImportOptions = .all
    private(set) var isRaycastExport = false

    private(set) var sources: [ImportSource] = []
    var source: ImportSource = .raycast {
        didSet { if source != oldValue { status = nil } }
    }
    /// Bundles a local Raycast has installed and Valcast hasn't; they copy without a passphrase.
    private(set) var raycastExtensions: [InstalledExtension] = []
    var importsExtensions = true
    private(set) var alfredBundle: URL?
    var alfredSelection: AlfredImportOptions = .all

    init(shortcut: OnboardingShortcutSession) {
        self.shortcut = shortcut
    }

    var steps: [Step] {
        Step.allCases.filter { $0 != .importData || !sources.isEmpty }
    }

    var nextStep: Step? { steps.first { $0.rawValue > step.rawValue } }
    var previousStep: Step? { steps.last { $0.rawValue < step.rawValue } }

    /// Fast checks only (paths and bundle ids); the extension manifests are read afterwards.
    func detectSources(extensions: ExtensionManager) {
        var found: [ImportSource] = []
        let raycastExport = OnboardingImportDiscovery.newestRaycastExport()
        if raycastExport != nil || OnboardingImportDiscovery.raycastInstalled { found.append(.raycast) }
        alfredBundle = AlfredImportReader.locate()
        if alfredBundle != nil || OnboardingImportDiscovery.alfredInstalled { found.append(.alfred) }
        sources = found
        if !found.contains(source) { source = found.first ?? .raycast }
        if file == nil, let raycastExport { selectFile(raycastExport) }
        guard found.contains(.raycast) else { return }
        Task {
            raycastExtensions = await extensions.raycastImportCandidates()
                .filter { !$0.isInstalled }.map(\.installed)
        }
    }

    var canImport: Bool {
        guard !importing else { return false }
        switch source {
        case .raycast: return file != nil ? raycastSettingsReady : raycastExtensionsReady
        case .alfred: return alfredBundle != nil && !alfredSelection.isEmpty
        }
    }

    /// The primary button imports once there is something to import; Skip covers the rest.
    var offersImportAction: Bool {
        switch source {
        case .raycast: isRaycastExport || raycastExtensionsReady
        case .alfred: alfredBundle != nil
        }
    }

    private var raycastSettingsReady: Bool {
        isRaycastExport && !passphrase.isEmpty && !selection.isEmpty
    }

    private var raycastExtensionsReady: Bool {
        importsExtensions && !raycastExtensions.isEmpty
    }

    var didImport: Bool {
        if case .success = status { return true }
        return false
    }

    func chooseFile() {
        guard let url = BackupActions.pickRaycastFile() else { return }
        selectFile(url)
    }

    func selectFile(_ url: URL?) {
        guard !importing, url?.isFileURL ?? true else { return }
        if file != url { passphrase = "" }
        file = url
        isRaycastExport = url.map(BackupActions.isRaycastExport) ?? false
        if url == nil { selection = .all }
        status = nil
    }

    func chooseAlfredPreferences() {
        guard !importing, let url = BackupActions.pickAlfredPreferences() else { return }
        alfredBundle = AlfredImportReader.isPreferences(url) ? url : nil
        status = alfredBundle == nil
            ? .failure(String(localized: "That folder isn’t an Alfred.alfredpreferences bundle.")) : nil
    }

    func run(core: AppCore) {
        guard canImport else { return }
        importing = true
        status = nil
        Task {
            defer { importing = false }
            switch source {
            case .raycast: await runRaycast(core: core)
            case .alfred: await runAlfred(core: core)
            }
        }
    }

    private func runRaycast(core: AppCore) async {
        var messages: [String] = []
        if let file, raycastSettingsReady {
            do {
                let outcome = try await BackupActions.importRaycast(
                    core: core, file: file, passphrase: passphrase, options: selection)
                messages.append(BackupActions.raycastText(outcome))
                passphrase = ""
            } catch {
                status = .failure(error.localizedDescription)
                return
            }
        }
        if raycastExtensionsReady, let text = await importExtensions(core: core) {
            messages.append(text)
        }
        status = messages.isEmpty ? nil : .success(messages.joined(separator: " "))
    }

    /// Copying bundles is also consent to run them, so the usual question comes first.
    private func importExtensions(core: AppCore) async -> String? {
        guard await core.extensionCoordinator.confirmEnablingExtensions() else { return nil }
        let candidates = raycastExtensions
        let failed = await core.extensions.importAllFromRaycast(candidates)
        raycastExtensions = []
        let imported = candidates.count - failed.count
        var text = String(localized: "Imported \(imported) extensions.")
        if !failed.isEmpty {
            text += " " + String(localized: "Couldn’t import \(failed.formatted(.list(type: .and))).")
        }
        return text
    }

    private func runAlfred(core: AppCore) async {
        guard let alfredBundle else { return }
        let outcome = await BackupActions.importAlfred(
            core: core, bundle: alfredBundle, options: alfredSelection)
        status = .success(BackupActions.alfredText(outcome))
    }
}

/// Where a switcher's old launcher leaves traces; every check is a path or a bundle-id lookup.
enum OnboardingImportDiscovery {
    static var raycastInstalled: Bool {
        appInstalled("com.raycast.macos") || ExtensionCatalog.raycastExtensionsDirectory() != nil
    }

    static var alfredInstalled: Bool {
        appInstalled("com.runningwithcrayons.Alfred")
    }

    /// Raycast's Export command saves to Downloads by default; Desktop and Documents are next.
    static func newestRaycastExport() -> URL? {
        // Without Full Disk Access, listing Downloads raises a privacy prompt nobody asked for.
        guard Permissions.hasFullDiskAccess() else { return nil }
        let home = FileManager.default.homeDirectoryForCurrentUser
        let folders = ["Downloads", "Desktop", "Documents"].map { home.appending(path: $0) }
        let keys: Set<URLResourceKey> = [.contentModificationDateKey]
        let exports = folders.flatMap { folder in
            ((try? FileManager.default.contentsOfDirectory(
                at: folder, includingPropertiesForKeys: Array(keys), options: .skipsHiddenFiles)) ?? [])
                .filter { $0.pathExtension == "rayconfig" }
        }
        let dated = exports.map { url in
            (url, (try? url.resourceValues(forKeys: keys))?.contentModificationDate ?? .distantPast)
        }
        return dated.max { $0.1 < $1.1 }?.0
    }

    private static func appInstalled(_ bundleID: String) -> Bool {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID) != nil
    }
}
