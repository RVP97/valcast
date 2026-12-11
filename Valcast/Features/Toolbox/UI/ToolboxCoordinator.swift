import AppKit
import Observation

/// Owns the native offline Toolbox window, Presentation Mode toggle, and Dead Pixel Test.
@MainActor
@Observable
final class ToolboxCoordinator {
    private struct PersistedPresentationMode: Codable {
        var activatedKeepAwake: Bool
    }

    private static let presentationModeKey = "toolbox.presentationMode"

    var selectedTool: ToolboxTool = .jsonFormatter
    var presentationModeActive = false
    var speedHistory: [ToolboxDevEngine.NetworkSpeedResult] = []

    @ObservationIgnored private unowned let core: AppCore
    @ObservationIgnored private var windowController: ToolboxWindowController?
    @ObservationIgnored private let deadPixelController = DeadPixelTestController()
    @ObservationIgnored private var presentationActivatedKeepAwake = false

    static var hasPersistedPresentationMode: Bool {
        UserDefaults.standard.data(forKey: presentationModeKey) != nil
    }

    init(core: AppCore) {
        self.core = core
    }

    func start() {
        guard let data = UserDefaults.standard.data(forKey: Self.presentationModeKey),
            let saved = try? JSONDecoder().decode(PersistedPresentationMode.self, from: data)
        else { return }
        presentationModeActive = true
        presentationActivatedKeepAwake = saved.activatedKeepAwake
    }

    func open(tool: ToolboxTool? = nil) {
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        if let tool { selectedTool = tool }
        if let existing = windowController {
            existing.show()
            return
        }
        let ctrl = ToolboxWindowController(
            coordinator: self,
            metrics: .standard,
            onClose: { [weak self] in self?.windowController = nil })
        windowController = ctrl
        ctrl.show()
    }

    func startDeadPixelTest() {
        core.paletteCoordinator.hidePalette(restoreFocus: false)
        deadPixelController.start()
        core.showMessage(String(localized: "Click or press arrows to cycle colors · Esc to exit"))
    }

    func togglePresentationMode() {
        presentationModeActive.toggle()
        let active = presentationModeActive
        Task {
            await ScreenCaptureRunner.setDesktopIconsHidden(active)
        }
        if active {
            if core.settings.keepAwakeEnabled && !core.keepAwakeCoordinator.session.isActive {
                core.keepAwakeCoordinator.toggle()
                presentationActivatedKeepAwake = true
            }
            persistPresentationMode()
            core.showMessage(String(localized: "Presentation Mode On — Desktop icons hidden"))
        } else {
            if presentationActivatedKeepAwake && core.keepAwakeCoordinator.session.isActive {
                core.keepAwakeCoordinator.toggle()
            }
            presentationActivatedKeepAwake = false
            clearPersistedPresentationMode()
            core.showMessage(String(localized: "Presentation Mode Off — Desktop icons restored"))
        }
    }

    func ejectAllExternalDisks() {
        let count = ToolboxNativeServices.ejectAllExternalDisks()
        if count > 0 {
            core.showMessage(String(localized: "Ejected \(count) external disk(s)"))
        } else {
            core.showMessage(String(localized: "No ejectable external disks found"), tone: .neutral)
        }
    }

    func copyToClipboard(_ text: String, label: String? = nil) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        core.showMessage(label ?? String(localized: "Copied to clipboard"))
    }

    func copyImageToClipboard(_ cgImage: CGImage) {
        let nsImage = NSImage(cgImage: cgImage, size: NSSize(width: cgImage.width, height: cgImage.height))
        NSPasteboard.general.clearContents()
        NSPasteboard.general.writeObjects([nsImage])
        core.showMessage(String(localized: "Copied image to clipboard"))
    }

    func stopForTermination(isRelaunch: Bool = false) async {
        guard presentationModeActive, !isRelaunch else { return }
        let shouldStopKeepAwake = presentationActivatedKeepAwake
        presentationModeActive = false
        presentationActivatedKeepAwake = false
        clearPersistedPresentationMode()
        if shouldStopKeepAwake {
            core.keepAwakeCoordinator.endSessionSilently()
        }
        _ = await ScreenCaptureRunner.setDesktopIconsHidden(false)
    }

    func prepareForTermination() {
        deadPixelController.stop()
        windowController?.window.close()
        windowController = nil
    }

    private func persistPresentationMode() {
        let state = PersistedPresentationMode(activatedKeepAwake: presentationActivatedKeepAwake)
        if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Self.presentationModeKey)
        }
    }

    private func clearPersistedPresentationMode() {
        UserDefaults.standard.removeObject(forKey: Self.presentationModeKey)
    }
}
