import AppKit
import SwiftUI

/// Owns the optional Audio Controls and Mic Status menu bar items; creates zero items when off.
@MainActor
final class AudioMenuBarController: NSObject, NSMenuDelegate {
    private unowned let coordinator: AudioCoordinator

    private var controlsItem: NSStatusItem?
    private let controlsMenu = NSMenu()
    private var micItem: NSStatusItem?
    private let micMenu = NSMenu()

    init(coordinator: AudioCoordinator) {
        self.coordinator = coordinator
        super.init()
        controlsMenu.delegate = self
        controlsMenu.autoenablesItems = false
        micMenu.delegate = self
        micMenu.autoenablesItems = false
    }

    isolated deinit {
        removeAll()
    }

    func update(style: AudioMenuBarStyle) {
        reconcileControlsItem(visible: style.showsUnifiedControls)
        reconcileMicItem(visible: style.showsMicIndicator)
        refreshIcons()
    }

    func refreshIcons() {
        updateControlsButton()
        updateMicButton()
    }

    func removeAll() {
        controlsMenu.cancelTracking()
        micMenu.cancelTracking()
        if let controlsItem {
            NSStatusBar.system.removeStatusItem(controlsItem)
            self.controlsItem = nil
        }
        if let micItem {
            NSStatusBar.system.removeStatusItem(micItem)
            self.micItem = nil
        }
    }

    // MARK: - Item lifecycle

    private func reconcileControlsItem(visible: Bool) {
        if visible, controlsItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = "AudioControls"
            item.menu = controlsMenu
            controlsItem = item
        } else if !visible, let existing = controlsItem {
            controlsMenu.cancelTracking()
            NSStatusBar.system.removeStatusItem(existing)
            controlsItem = nil
        }
    }

    private func reconcileMicItem(visible: Bool) {
        if visible, micItem == nil {
            let item = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
            item.autosaveName = "AudioMicStatus"
            if let button = item.button {
                button.target = self
                button.action = #selector(handleMicClick(_:))
                button.sendAction(on: [.leftMouseUp, .rightMouseUp])
            }
            micItem = item
        } else if !visible, let existing = micItem {
            micMenu.cancelTracking()
            NSStatusBar.system.removeStatusItem(existing)
            micItem = nil
        }
    }

    private func updateControlsButton() {
        guard let button = controlsItem?.button else { return }
        let output = coordinator.snapshot.defaultOutput
        let level = output?.outputVolume ?? 0.5
        let muted = output?.isOutputMuted ?? false
        let symbol = VolumeLevel.symbol(level: level, muted: muted)
        let image = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: String(localized: "Audio Controls"))
        image?.isTemplate = true
        button.image = image
        if let output {
            let percent = VolumeLevel.percentage(level, locale: .current)
            button.toolTip =
                muted
                ? String(localized: "\(output.name) (Muted)")
                : "\(output.name) — \(percent)"
        } else {
            button.toolTip = String(localized: "Audio Controls")
        }
    }

    private func updateMicButton() {
        guard let button = micItem?.button else { return }
        let muted = coordinator.isMicMuted
        let symbol = muted ? "mic.slash.fill" : "mic.fill"
        let base = NSImage(
            systemSymbolName: symbol,
            accessibilityDescription: muted
                ? String(localized: "Microphone Muted")
                : String(localized: "Microphone Live"))
        if muted {
            let config = NSImage.SymbolConfiguration(paletteColors: [.systemRed])
            let colored = base?.withSymbolConfiguration(config)
            colored?.isTemplate = false
            button.image = colored
        } else {
            base?.isTemplate = true
            button.image = base
        }
        let micName = coordinator.snapshot.defaultInput?.name ?? String(localized: "Microphone")
        button.toolTip =
            muted
            ? String(localized: "\(micName) — Muted (Click to unmute)")
            : String(localized: "\(micName) — Live (Click to mute)")
    }

    @objc private func handleMicClick(_ sender: NSStatusBarButton) {
        let event = NSApp.currentEvent
        let isSecondary =
            event?.type == .rightMouseUp
            || !(event?.modifierFlags.isDisjoint(with: [.control, .option]) ?? true)
        guard isSecondary else {
            coordinator.toggleMicrophoneMute(showHUD: true)
            return
        }
        guard let micItem else { return }
        // Attached only for secondary clicks so left-click stays an instant one-click mute toggle.
        micItem.menu = micMenu
        sender.performClick(nil)
        micItem.menu = nil
    }

    // MARK: - NSMenuDelegate

    func menuNeedsUpdate(_ menu: NSMenu) {
        if menu === controlsMenu {
            rebuildControlsMenu()
        } else if menu === micMenu {
            rebuildMicMenu()
        }
    }

    private func rebuildControlsMenu() {
        controlsMenu.removeAllItems()
        let snapshot = coordinator.snapshot
        let hidden = coordinator.hiddenDeviceUIDs

        // Output slider + mute header
        let outputPanel = NSMenuItem()
        let outputHost = NSHostingView(
            rootView: AudioMenuSliderRow(
                title: String(localized: "Output"),
                deviceName: snapshot.defaultOutput?.name,
                volume: snapshot.defaultOutput?.outputVolume,
                isMuted: snapshot.defaultOutput?.isOutputMuted ?? false,
                isInput: false,
                onVolumeChange: { [weak coordinator] level in
                    coordinator?.setOutputVolume(level)
                },
                onToggleMute: { [weak coordinator] in
                    coordinator?.toggleOutputMute(showHUD: false)
                }
            ).motionScope())
        outputHost.frame.size = NSSize(width: 280, height: outputHost.fittingSize.height)
        outputPanel.view = outputHost
        controlsMenu.addItem(outputPanel)

        let outputs = snapshot.outputDevices.filter { !hidden.contains($0.id) }
        for device in outputs {
            let item = makeDeviceItem(
                device: device, direction: .output,
                isSelected: device.id == snapshot.defaultOutputUID,
                action: #selector(selectOutput(_:)))
            controlsMenu.addItem(item)
        }

        controlsMenu.addItem(.separator())

        // Input gain slider + one-click Mic Mute pill
        let inputPanel = NSMenuItem()
        let inputHost = NSHostingView(
            rootView: AudioMenuSliderRow(
                title: String(localized: "Input"),
                deviceName: snapshot.defaultInput?.name,
                volume: snapshot.defaultInput?.inputVolume,
                isMuted: coordinator.isMicMuted,
                isInput: true,
                onVolumeChange: { [weak coordinator] level in
                    coordinator?.setInputVolume(level)
                },
                onToggleMute: { [weak coordinator] in
                    coordinator?.toggleMicrophoneMute(showHUD: false)
                }
            ).motionScope())
        inputHost.frame.size = NSSize(width: 280, height: inputHost.fittingSize.height)
        inputPanel.view = inputHost
        controlsMenu.addItem(inputPanel)

        let inputs = snapshot.inputDevices.filter { !hidden.contains($0.id) }
        for device in inputs {
            let item = makeDeviceItem(
                device: device, direction: .input,
                isSelected: device.id == snapshot.defaultInputUID,
                action: #selector(selectInput(_:)))
            controlsMenu.addItem(item)
        }

        controlsMenu.addItem(.separator())

        // System Alert Output submenu
        if !outputs.isEmpty {
            let alertParent = NSMenuItem(
                title: String(localized: "System Alerts Output"), action: nil, keyEquivalent: "")
            let alertSubmenu = NSMenu()
            for device in outputs {
                let item = makeDeviceItem(
                    device: device, direction: .systemAlert,
                    isSelected: device.id == snapshot.defaultSystemAlertUID,
                    action: #selector(selectAlertOutput(_:)))
                alertSubmenu.addItem(item)
            }
            alertSubmenu.addItem(.separator())
            let pinBuiltIn = NSMenuItem(
                title: String(localized: "Keep Pinned to Built-in Speakers"),
                action: #selector(togglePinAlerts), keyEquivalent: "")
            pinBuiltIn.target = self
            pinBuiltIn.state = coordinator.pinSystemAlertsToBuiltIn ? .on : .off
            alertSubmenu.addItem(pinBuiltIn)
            alertParent.submenu = alertSubmenu
            controlsMenu.addItem(alertParent)
        }

        let preventHijack = NSMenuItem(
            title: String(localized: "Prevent Bluetooth Mic Hijack"),
            action: #selector(togglePreventBluetoothHijack), keyEquivalent: "")
        preventHijack.target = self
        preventHijack.state = coordinator.preventBluetoothMicHijack ? .on : .off
        controlsMenu.addItem(preventHijack)

        controlsMenu.addItem(.separator())
        controlsMenu.addItem(
            makeActionItem(String(localized: "Audio Devices…"), action: #selector(openAudioDevices)))
        controlsMenu.addItem(
            makeActionItem(String(localized: "Audio Settings…"), action: #selector(openSettings)))
    }

    private func rebuildMicMenu() {
        micMenu.removeAllItems()
        let muted = coordinator.isMicMuted
        let statusTitle =
            muted ? String(localized: "Unmute Microphone") : String(localized: "Mute Microphone")
        let toggleItem = makeActionItem(statusTitle, action: #selector(toggleMic))
        toggleItem.image = NSImage(
            systemSymbolName: muted ? "mic.fill" : "mic.slash.fill", accessibilityDescription: nil)
        micMenu.addItem(toggleItem)

        let inputs = coordinator.snapshot.inputDevices.filter {
            !coordinator.hiddenDeviceUIDs.contains($0.id)
        }
        if !inputs.isEmpty {
            micMenu.addItem(.separator())
            micMenu.addItem(.sectionHeader(title: String(localized: "Input Device")))
            for device in inputs {
                micMenu.addItem(
                    makeDeviceItem(
                        device: device, direction: .input,
                        isSelected: device.id == coordinator.snapshot.defaultInputUID,
                        action: #selector(selectInput(_:))))
            }
        }

        micMenu.addItem(.separator())
        micMenu.addItem(
            makeActionItem(String(localized: "Audio Devices…"), action: #selector(openAudioDevices)))
        micMenu.addItem(
            makeActionItem(String(localized: "Audio Settings…"), action: #selector(openSettings)))
    }

    private func makeDeviceItem(
        device: AudioDevice, direction: AudioDirection, isSelected: Bool, action: Selector
    ) -> NSMenuItem {
        let item = NSMenuItem(title: device.name, action: action, keyEquivalent: "")
        item.target = self
        item.representedObject = device.id
        item.state = isSelected ? .on : .off
        let image = NSImage(
            systemSymbolName: device.sfSymbol(for: direction), accessibilityDescription: nil)
        image?.isTemplate = true
        item.image = image
        return item
    }

    private func makeActionItem(_ title: String, action: Selector) -> NSMenuItem {
        let item = NSMenuItem(title: title, action: action, keyEquivalent: "")
        item.target = self
        return item
    }

    // MARK: - Actions

    @objc private func selectOutput(_ sender: NSMenuItem) {
        guard let uid = sender.representedObject as? String,
            let device = coordinator.snapshot.device(uid: uid)
        else { return }
        coordinator.setDefaultOutput(device, showHUD: false)
    }

    @objc private func selectInput(_ sender: NSMenuItem) {
        guard let uid = sender.representedObject as? String,
            let device = coordinator.snapshot.device(uid: uid)
        else { return }
        coordinator.setDefaultInput(device, showHUD: false)
    }

    @objc private func selectAlertOutput(_ sender: NSMenuItem) {
        guard let uid = sender.representedObject as? String,
            let device = coordinator.snapshot.device(uid: uid)
        else { return }
        coordinator.setSystemAlertOutput(device, showHUD: false)
    }

    @objc private func toggleMic() {
        coordinator.toggleMicrophoneMute(showHUD: true)
    }

    @objc private func togglePinAlerts() {
        coordinator.togglePinSystemAlerts()
    }

    @objc private func togglePreventBluetoothHijack() {
        coordinator.togglePreventBluetoothMicHijack()
    }

    @objc private func openAudioDevices() {
        coordinator.showAudioDevices(filter: .all)
    }

    @objc private func openSettings() {
        coordinator.openSettings()
    }
}

private struct AudioMenuSliderRow: View {
    let title: String
    let deviceName: String?
    let volume: Double?
    let isMuted: Bool
    let isInput: Bool
    let onVolumeChange: (Double) -> Void
    let onToggleMute: () -> Void

    @State private var sliderValue: Double
    @State private var localMuted: Bool

    init(
        title: String,
        deviceName: String?,
        volume: Double?,
        isMuted: Bool,
        isInput: Bool,
        onVolumeChange: @escaping (Double) -> Void,
        onToggleMute: @escaping () -> Void
    ) {
        self.title = title
        self.deviceName = deviceName
        self.volume = volume
        self.isMuted = isMuted
        self.isInput = isInput
        self.onVolumeChange = onVolumeChange
        self.onToggleMute = onToggleMute
        _sliderValue = State(initialValue: volume ?? 0)
        _localMuted = State(initialValue: isMuted)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if isInput {
                    Button {
                        localMuted.toggle()
                        onToggleMute()
                    } label: {
                        HStack(spacing: 4) {
                            Image(systemName: localMuted ? "mic.slash.fill" : "mic.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text(localMuted ? String(localized: "Muted") : String(localized: "Live"))
                                .font(.system(size: 11, weight: .semibold))
                        }
                        .padding(.horizontal, 8)
                        .padding(.vertical, 3)
                        .foregroundStyle(localMuted ? Color.white : Color.primary)
                        .background(
                            Capsule().fill(
                                localMuted ? Color.red : Color.primary.opacity(0.10)))
                    }
                    .buttonStyle(.plain)
                } else if let volume {
                    Text(VolumeLevel.percentage(localMuted ? 0 : sliderValue, locale: .current))
                        .font(.system(size: 11).monospacedDigit())
                        .foregroundStyle(.secondary)
                        .opacity(volume >= 0 ? 1 : 0)
                }
            }

            if volume != nil {
                HStack(spacing: 8) {
                    Button {
                        localMuted.toggle()
                        onToggleMute()
                    } label: {
                        Image(
                            systemName: isInput
                                ? (localMuted ? "mic.slash.fill" : "mic.fill")
                                : VolumeLevel.symbol(level: sliderValue, muted: localMuted)
                        )
                        .font(.system(size: 12))
                        .foregroundStyle(isInput && localMuted ? Color.red : Color.secondary)
                        .frame(width: 16)
                    }
                    .buttonStyle(.plain)

                    Slider(
                        value: Binding(
                            get: { sliderValue },
                            set: { next in
                                sliderValue = next
                                if localMuted && next > 0.01 { localMuted = false }
                                onVolumeChange(next)
                            }),
                        in: 0...1
                    )
                    .controlSize(.small)

                    if isInput {
                        Text(VolumeLevel.percentage(localMuted ? 0 : sliderValue, locale: .current))
                            .font(.system(size: 11).monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 34, alignment: .trailing)
                    }
                }
            } else if let deviceName {
                Text(String(localized: "\(deviceName) has fixed volume"))
                    .font(.system(size: 11))
                    .foregroundStyle(.tertiary)
                    .lineLimit(1)
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 6)
        .frame(width: 280)
    }
}
