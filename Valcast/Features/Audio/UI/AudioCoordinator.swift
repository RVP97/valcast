import AppKit
import CoreAudio
import Foundation

/// Single action surface and lifecycle owner for Audio; zero listeners or UI exist while disabled.
@MainActor
@Observable
final class AudioCoordinator {
    private static let persistedMuteStateKey = "audio.muteState"

    private(set) var snapshot: AudioSnapshot = .empty
    private(set) var isMicMuted = false
    var activeFilter: AudioDeviceFilter = .all
    var showHiddenDevices = false

    @ObservationIgnored private let settings: AppSettings
    @ObservationIgnored private let appIndex: AppIndex
    @ObservationIgnored private let paletteCoordinator: PaletteCoordinator
    @ObservationIgnored private unowned let core: AppCore

    @ObservationIgnored private let monitor = AudioHardwareMonitor()
    @ObservationIgnored private var menuBarController: AudioMenuBarController?
    @ObservationIgnored private var micBadgeController: MicMutedBadgeController?
    @ObservationIgnored private var muteMachine = AudioMuteStateMachine()
    @ObservationIgnored private var activePushSession: (device: AudioDevice, mode: AudioMicMuteMode)?
    @ObservationIgnored private var isApplyingPriorityDecision = false

    init(
        settings: AppSettings,
        appIndex: AppIndex,
        paletteCoordinator: PaletteCoordinator,
        core: AppCore
    ) {
        self.settings = settings
        self.appIndex = appIndex
        self.paletteCoordinator = paletteCoordinator
        self.core = core
        monitor.onSnapshotChange = { [weak self] previous, current in
            self?.handleSnapshotChange(previous: previous, current: current)
        }
    }

    var hiddenDeviceUIDs: Set<String> { Set(settings.audioHiddenDeviceUIDs) }
    var favoriteOutputUIDs: [String] { settings.audioFavoriteOutputUIDs }
    var pinSystemAlertsToBuiltIn: Bool { settings.audioPinSystemAlertsToBuiltIn }
    var preventBluetoothMicHijack: Bool { settings.audioPreventBluetoothMicHijack }

    func isInputMuted(for device: AudioDevice) -> Bool {
        muteMachine.effectiveInputMuted(for: device)
    }

    // MARK: - Lifecycle

    func applyEnabled() {
        appIndex.setCommandsVisible(Set(SettingsTab.audio.ownedCommands), settings.audioEnabled)
        guard settings.audioEnabled else {
            restoreMicStateBeforeTeardown(allowQuitRestore: true)
            clearPersistedMuteState()
            tearDown()
            return
        }
        restorePersistedMuteState()
        let initial = monitor.start()
        snapshot = initial
        syncMicMuteState(from: initial)
        applyPriorityRules(previous: nil, current: initial, notifyHUD: false)
        applySettings()
    }

    func applySettings() {
        guard settings.audioEnabled else { return }
        if let active = activePushSession, active.mode != settings.audioMicMuteMode {
            releaseActivePushSession(showHUD: false)
        }
        let style = settings.audioMenuBarStyle
        if style == .off {
            menuBarController?.removeAll()
            menuBarController = nil
        } else {
            let controller = menuBarController ?? AudioMenuBarController(coordinator: self)
            menuBarController = controller
            controller.update(style: style)
        }
        updateMicBadge()
    }

    func prepareForTermination(isRelaunch: Bool = false) {
        guard settings.audioEnabled else { return }
        restoreMicStateBeforeTeardown(allowQuitRestore: !isRelaunch)
        persistMuteState()
        tearDown()
    }

    private func restoreMicStateBeforeTeardown(allowQuitRestore: Bool) {
        if activePushSession != nil {
            releaseActivePushSession(showHUD: false)
        }
        if allowQuitRestore,
            let restore = muteMachine.planQuitRestore(
                for: snapshot.defaultInput, unmuteOnQuit: settings.audioUnmuteMicOnQuit)
        {
            executeMuteAction(restore, device: snapshot.defaultInput)
        }
    }

    private func tearDown() {
        monitor.stop()
        menuBarController?.removeAll()
        menuBarController = nil
        micBadgeController?.hide(immediate: true)
        micBadgeController = nil
        activePushSession = nil
        muteMachine.reset()
        snapshot = .empty
        isMicMuted = false
        showHiddenDevices = false
        if core.palette.mode == .audioDevices {
            core.palette.prepare(mode: .launcher)
        }
    }

    // MARK: - Palette & Settings navigation

    func showAudioDevices(filter: AudioDeviceFilter = .all) {
        guard settings.audioEnabled else {
            core.showMessage(String(localized: "Turn on Audio in Settings first"), tone: .neutral)
            return
        }
        activeFilter = filter
        showHiddenDevices = false
        monitor.refreshNow()
        paletteCoordinator.showPalette(mode: .audioDevices)
    }

    func openSettings() {
        core.settingsCoordinator.showSettings(tab: .audio)
    }

    private func dismissPalette() {
        guard paletteCoordinator.isVisible else { return }
        paletteCoordinator.hidePalette()
    }

    // MARK: - Device switching & volume

    func setDefaultOutput(
        _ device: AudioDevice, showHUD: Bool = true, dismissPalette: Bool = false
    ) {
        if dismissPalette { self.dismissPalette() }
        guard AudioHardwareService.setDefaultDevice(device.hardwareID, direction: .output) else {
            core.showMessage(String(localized: "Could not switch audio output"), tone: .danger)
            return
        }
        monitor.refreshNow()
        if showHUD {
            core.showMessage(String(localized: "Output: \(device.name)"))
        }
    }

    func setDefaultInput(
        _ device: AudioDevice, showHUD: Bool = true, dismissPalette: Bool = false
    ) {
        if dismissPalette { self.dismissPalette() }
        guard AudioHardwareService.setDefaultDevice(device.hardwareID, direction: .input) else {
            core.showMessage(String(localized: "Could not switch audio input"), tone: .danger)
            return
        }
        monitor.refreshNow()
        if showHUD {
            core.showMessage(String(localized: "Input: \(device.name)"))
        }
    }

    func setSystemAlertOutput(
        _ device: AudioDevice, showHUD: Bool = true, dismissPalette: Bool = false
    ) {
        if dismissPalette { self.dismissPalette() }
        guard AudioHardwareService.setDefaultDevice(device.hardwareID, direction: .systemAlert) else {
            core.showMessage(String(localized: "Could not switch system alert output"), tone: .danger)
            return
        }
        monitor.refreshNow()
        if showHUD {
            core.showMessage(String(localized: "System Alerts: \(device.name)"))
        }
    }

    func setOutputVolume(_ level: Double, for device: AudioDevice? = nil) {
        guard let target = device ?? snapshot.defaultOutput else { return }
        let clamped = VolumeLevel.clamped(level)
        if target.isOutputMuted, clamped > 0.005 {
            AudioHardwareService.setMute(false, for: target.hardwareID, scope: kAudioDevicePropertyScopeOutput)
        }
        AudioHardwareService.setVolume(
            clamped, for: target.hardwareID, scope: kAudioDevicePropertyScopeOutput)
        monitor.refreshNow()
    }

    func setInputVolume(_ level: Double, for device: AudioDevice? = nil) {
        guard let target = device ?? snapshot.defaultInput else { return }
        let clamped = VolumeLevel.clamped(level)
        if target.hasInputMuteControl, target.isInputMuted, clamped > 0.005 {
            AudioHardwareService.setMute(false, for: target.hardwareID, scope: kAudioDevicePropertyScopeInput)
        }
        AudioHardwareService.setVolume(
            clamped, for: target.hardwareID, scope: kAudioDevicePropertyScopeInput)
        monitor.refreshNow()
    }

    func toggleOutputMute(for device: AudioDevice? = nil, showHUD: Bool = true) {
        if showHUD { dismissPalette() }
        guard settings.audioEnabled else {
            core.showMessage(String(localized: "Turn on Audio in Settings first"), tone: .neutral)
            return
        }
        guard let target = device ?? snapshot.defaultOutput else {
            core.showMessage(String(localized: "No audio output device available"), tone: .neutral)
            return
        }
        guard target.hasOutputMuteControl else {
            core.showMessage(
                String(localized: "\(target.name) does not support mute control"), tone: .neutral)
            return
        }
        let nextMuted = !target.isOutputMuted
        guard
            AudioHardwareService.setMute(
                nextMuted, for: target.hardwareID, scope: kAudioDevicePropertyScopeOutput)
        else {
            core.showMessage(String(localized: "Could not change output mute"), tone: .danger)
            return
        }
        monitor.refreshNow()
        if showHUD {
            core.showMessage(
                nextMuted ? String(localized: "Output Muted") : String(localized: "Output Unmuted"),
                tone: nextMuted ? .neutral : .success)
        }
    }

    func cycleFavoriteOutput() {
        dismissPalette()
        guard settings.audioEnabled else {
            core.showMessage(String(localized: "Turn on Audio in Settings first"), tone: .neutral)
            return
        }
        monitor.refreshNow()
        guard
            let next = AudioFavoriteCycler.nextOutput(
                devices: snapshot.devices,
                favoriteUIDs: settings.audioFavoriteOutputUIDs,
                hiddenUIDs: hiddenDeviceUIDs,
                currentUID: snapshot.defaultOutputUID)
        else {
            core.showMessage(String(localized: "No other output device available"), tone: .neutral)
            return
        }
        setDefaultOutput(next, showHUD: true, dismissPalette: false)
    }

    // MARK: - Microphone Mute & Push-to-Talk / Push-to-Mute

    func toggleMicrophoneMute(for device: AudioDevice? = nil, showHUD: Bool = true) {
        if showHUD { dismissPalette() }
        guard settings.audioEnabled else {
            core.showMessage(String(localized: "Turn on Audio in Settings first"), tone: .neutral)
            return
        }
        guard let target = device ?? snapshot.defaultInput else {
            core.showMessage(String(localized: "No audio input device available"), tone: .neutral)
            return
        }
        let action = muteMachine.planToggle(for: target, byApp: true)
        applyMuteAction(action, device: target, showHUD: showHUD)
    }

    func handleMicHotKeyPressed() {
        guard settings.audioEnabled else { return }
        dismissPalette()
        guard let target = snapshot.defaultInput else {
            core.showMessage(String(localized: "No audio input device available"), tone: .neutral)
            return
        }
        let mode = settings.audioMicMuteMode
        guard let action = muteMachine.planPushPress(for: target, mode: mode) else {
            return
        }
        if applyMuteAction(action, device: target, showHUD: true), mode != .toggle {
            activePushSession = (device: target, mode: mode)
        }
    }

    func handleMicHotKeyReleased() {
        guard activePushSession != nil else { return }
        releaseActivePushSession(showHUD: settings.audioEnabled)
    }

    private func releaseActivePushSession(showHUD: Bool) {
        guard let session = activePushSession else { return }
        activePushSession = nil
        let target = snapshot.inputDevices.first(where: { $0.id == session.device.id }) ?? session.device
        guard let action = muteMachine.planPushRelease(for: target, mode: session.mode) else {
            return
        }
        _ = applyMuteAction(action, device: target, showHUD: showHUD)
    }

    // MARK: - User lists & quick toggles

    func toggleFavoriteOutput(_ device: AudioDevice) {
        var list = settings.audioFavoriteOutputUIDs
        if let index = list.firstIndex(of: device.id) {
            list.remove(at: index)
            settings.audioFavoriteOutputUIDs = list
            core.showMessage(String(localized: "Removed \(device.name) from Favorites"), tone: .neutral)
        } else {
            list.append(device.id)
            settings.audioFavoriteOutputUIDs = list
            core.showMessage(String(localized: "Added \(device.name) to Favorites"))
        }
    }

    func toggleHiddenDevice(_ device: AudioDevice) {
        var list = settings.audioHiddenDeviceUIDs
        if let index = list.firstIndex(of: device.id) {
            list.remove(at: index)
            settings.audioHiddenDeviceUIDs = list
            core.showMessage(String(localized: "Restored \(device.name)"))
        } else {
            list.append(device.id)
            settings.audioHiddenDeviceUIDs = list
            core.showMessage(String(localized: "Hid \(device.name)"), tone: .neutral)
        }
    }

    func togglePinSystemAlerts() {
        settings.audioPinSystemAlertsToBuiltIn.toggle()
        if settings.audioPinSystemAlertsToBuiltIn {
            applyPriorityRules(previous: nil, current: snapshot, notifyHUD: true)
        }
    }

    func togglePreventBluetoothMicHijack() {
        settings.audioPreventBluetoothMicHijack.toggle()
    }

    // MARK: - Private helpers

    @discardableResult
    private func applyMuteAction(
        _ action: AudioMuteStateMachine.Action, device: AudioDevice, showHUD: Bool
    ) -> Bool {
        guard action != .unsupported else {
            core.showMessage(
                String(localized: "\(device.name) does not support mute control"), tone: .neutral)
            return false
        }
        guard executeMuteAction(action, device: device) else {
            core.showMessage(String(localized: "Could not change microphone mute"), tone: .danger)
            return false
        }
        let muted: Bool
        switch action {
        case .setHardwareMute(_, let targetMuted): muted = targetMuted
        case .setFallbackGain(_, _, let targetMuted): muted = targetMuted
        case .unsupported: return false
        }
        if device.id == snapshot.defaultInputUID {
            isMicMuted = muted
            menuBarController?.refreshIcons()
            updateMicBadge()
        }
        if settings.audioPlayMuteSound {
            AudioHardwareService.playMuteCue(muted: muted)
        }
        if showHUD {
            core.showMessage(
                muted ? String(localized: "Microphone Muted") : String(localized: "Microphone Live"),
                tone: muted ? .danger : .success)
        }
        persistMuteState()
        monitor.refreshNow()
        return true
    }

    @discardableResult
    private func executeMuteAction(
        _ action: AudioMuteStateMachine.Action, device: AudioDevice?
    ) -> Bool {
        guard let device else { return false }
        switch action {
        case .setHardwareMute(_, let muted):
            return AudioHardwareService.setMute(
                muted, for: device.hardwareID, scope: kAudioDevicePropertyScopeInput)
        case .setFallbackGain(_, let gain, _):
            return AudioHardwareService.setVolume(
                gain, for: device.hardwareID, scope: kAudioDevicePropertyScopeInput)
        case .unsupported:
            return false
        }
    }

    private func handleSnapshotChange(previous: AudioSnapshot?, current: AudioSnapshot) {
        snapshot = current
        syncMicMuteState(from: current)
        menuBarController?.refreshIcons()
        updateMicBadge()

        if !isApplyingPriorityDecision {
            applyPriorityRules(previous: previous, current: current, notifyHUD: true)
        }
    }

    private func syncMicMuteState(from current: AudioSnapshot) {
        guard let input = current.defaultInput else {
            isMicMuted = false
            return
        }
        let before = muteMachine.persistedState
        muteMachine.observeExternalState(for: input)
        if muteMachine.persistedState != before {
            persistMuteState()
        }
        isMicMuted = muteMachine.effectiveInputMuted(for: input)
    }

    private func persistMuteState() {
        let state = muteMachine.persistedState
        if state.isEmpty {
            clearPersistedMuteState()
        } else if let data = try? JSONEncoder().encode(state) {
            UserDefaults.standard.set(data, forKey: Self.persistedMuteStateKey)
        }
    }

    private func restorePersistedMuteState() {
        guard let data = UserDefaults.standard.data(forKey: Self.persistedMuteStateKey),
            let state = try? JSONDecoder().decode(AudioMuteStateMachine.PersistedState.self, from: data)
        else { return }
        muteMachine.restore(state)
    }

    private func clearPersistedMuteState() {
        UserDefaults.standard.removeObject(forKey: Self.persistedMuteStateKey)
    }

    private func applyPriorityRules(
        previous: AudioSnapshot?, current: AudioSnapshot, notifyHUD: Bool
    ) {
        let rules = AudioPriorityRules(
            outputPriorityUIDs: settings.audioOutputPriorityUIDs,
            inputPriorityUIDs: settings.audioInputPriorityUIDs,
            autoSwitchOutput: settings.audioAutoSwitchOutput,
            autoSwitchInput: settings.audioAutoSwitchInput,
            preventBluetoothMicHijack: settings.audioPreventBluetoothMicHijack,
            pinSystemAlertsToBuiltIn: settings.audioPinSystemAlertsToBuiltIn,
            pinnedSystemAlertUID: settings.audioPinnedSystemAlertUID,
            hiddenDeviceUIDs: hiddenDeviceUIDs)

        let decision = AudioPriorityPolicy.evaluate(previous: previous, current: current, rules: rules)
        guard !decision.isEmpty else { return }

        isApplyingPriorityDecision = true
        defer { isApplyingPriorityDecision = false }

        if let outUID = decision.newDefaultOutputUID, let device = current.device(uid: outUID) {
            AudioHardwareService.setDefaultDevice(device.hardwareID, direction: .output)
        }
        if let inUID = decision.newDefaultInputUID, let device = current.device(uid: inUID) {
            AudioHardwareService.setDefaultDevice(device.hardwareID, direction: .input)
        }
        if let alertUID = decision.newSystemAlertUID, let device = current.device(uid: alertUID) {
            AudioHardwareService.setDefaultDevice(device.hardwareID, direction: .systemAlert)
        }

        if notifyHUD, let reason = decision.reasons.first {
            switch reason {
            case .preventedBluetoothMicHijack(let restored, _):
                core.showMessage(String(localized: "Kept Microphone: \(restored)"))
            case .preferredOutput(let name):
                core.showMessage(String(localized: "Output: \(name)"))
            case .preferredInput(let name):
                core.showMessage(String(localized: "Input: \(name)"))
            case .pinnedSystemAlerts:
                break
            }
        }
        monitor.refreshNow()
    }

    private func updateMicBadge() {
        let shouldShow = settings.audioEnabled && settings.audioShowMicMutedBadge && isMicMuted
        guard shouldShow else {
            micBadgeController?.hide(immediate: false)
            return
        }
        let controller =
            micBadgeController
            ?? MicMutedBadgeController { [weak self] in
                self?.toggleMicrophoneMute(showHUD: true)
            }
        micBadgeController = controller
        controller.update(
            visible: true,
            corner: settings.audioMicBadgeCorner,
            micName: snapshot.defaultInput?.name,
            metrics: settings.interfaceSize.metrics)
    }
}
