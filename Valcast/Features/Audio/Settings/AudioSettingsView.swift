import SwiftUI

struct AudioSettingsView: View {
    @Environment(AppSettings.self) private var settings

    @State private var snapshot: AudioSnapshot = .empty
    @State private var monitor: AudioHardwareMonitor?

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.audioEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .audioEnable, title: "Enable Audio",
                        subtitle:
                            """
                            Switch audio outputs and inputs, control volume, mute your mic globally, \
                            and prevent Bluetooth mic hijacking.
                            """
                    )
                }
            }
            .settingsAnchor(.audioEnable)

            FeatureCommandsSection(owner: .audio, anchor: .audioCommands)
                .settingsEnabled(settings.audioEnabled)

            menuBarSection(settings: $settings)
                .settingsEnabled(settings.audioEnabled)

            microphoneSection(settings: $settings)
                .settingsEnabled(settings.audioEnabled)

            prioritySection(settings: $settings)
                .settingsEnabled(settings.audioEnabled)

            devicesSection
                .settingsEnabled(settings.audioEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.audio)
        .task(id: settings.audioEnabled) {
            reconcileMonitor()
        }
        .onDisappear {
            monitor?.stop()
            monitor = nil
        }
    }

    // MARK: - Sections

    @ViewBuilder
    private func menuBarSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.audioMenuBarStyle) {
                ForEach(AudioMenuBarStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            } label: {
                SettingsRowTitle(.audioMenuBar, "Show in menu bar")
                Text(
                    "Audio Controls adds quick device pickers and sliders; Mic Status adds a one-click red muted mic indicator."
                )
            }
        } header: {
            SettingsSectionHeader(.audioMenuBar)
        }
    }

    @ViewBuilder
    private func microphoneSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.audioMicMuteMode) {
                ForEach(AudioMicMuteMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowTitle(.audioMicrophone, "Microphone shortcut mode")
                Text(self.settings.audioMicMuteMode.subtitle)
            }

            Toggle(isOn: settings.audioPlayMuteSound) {
                SettingsRowTitle(.audioMicrophone, "Play confirmation sound")
                Text("Plays a subtle tone when muting or unmuting the microphone.")
            }

            Toggle(isOn: settings.audioShowMicMutedBadge) {
                SettingsRowTitle(.audioMicrophone, "Floating Mic Muted badge")
                Text("Shows a small corner pill while muted; click it to unmute.")
            }

            if self.settings.audioShowMicMutedBadge {
                Picker(selection: settings.audioMicBadgeCorner) {
                    ForEach(AudioBadgeCorner.allCases) { corner in
                        Text(corner.title).tag(corner)
                    }
                } label: {
                    SettingsRowTitle(.audioMicrophone, "Badge corner")
                }
            }

            Toggle(isOn: settings.audioUnmuteMicOnQuit) {
                SettingsRowTitle(.audioMicrophone, "Unmute microphone on quit")
                Text("Restores your microphone automatically if Valcast muted it.")
            }
        } header: {
            SettingsSectionHeader(.audioMicrophone)
        }
    }

    @ViewBuilder
    private func prioritySection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.audioPreventBluetoothMicHijack) {
                SettingsRowTitle(.audioPriority, "Prevent Bluetooth mic hijack")
                Text(
                    """
                    Keeps your preferred mic active when AirPods or Bluetooth headphones connect \
                    so audio never drops to low-quality hands-free mode.
                    """
                )
            }

            Toggle(isOn: settings.audioPinSystemAlertsToBuiltIn) {
                SettingsRowTitle(.audioPriority, "Pin system alerts to Built-in Speakers")
                Text("Keeps macOS alert sounds on Built-in Speakers when switching headphones or DACs.")
            }

            Toggle(isOn: settings.audioAutoSwitchOutput) {
                SettingsRowTitle(.audioPriority, "Auto-switch output by priority")
                Text("Switches to your highest-ranked connected output when devices connect or disconnect.")
            }

            if self.settings.audioAutoSwitchOutput {
                priorityList(
                    title: String(localized: "Output Priority"),
                    uids: settings.audioOutputPriorityUIDs,
                    available: snapshot.outputDevices,
                    direction: .output)
            }

            Toggle(isOn: settings.audioAutoSwitchInput) {
                SettingsRowTitle(.audioPriority, "Auto-switch input by priority")
                Text("Switches to your highest-ranked connected microphone when devices connect or disconnect.")
            }

            if self.settings.audioAutoSwitchInput {
                priorityList(
                    title: String(localized: "Input Priority"),
                    uids: settings.audioInputPriorityUIDs,
                    available: snapshot.inputDevices,
                    direction: .input)
            }
        } header: {
            SettingsSectionHeader(.audioPriority)
        }
    }

    @ViewBuilder
    private var devicesSection: some View {
        Section {
            if snapshot.outputDevices.isEmpty && snapshot.inputDevices.isEmpty {
                Text(
                    settings.audioEnabled
                        ? "No audio devices detected."
                        : "Turn on Audio to manage connected devices and favorite outputs."
                )
                .foregroundStyle(.secondary)
            } else {
                ForEach(snapshot.outputDevices) { device in
                    deviceRow(device: device, direction: .output)
                }
                ForEach(snapshot.inputDevices) { device in
                    deviceRow(device: device, direction: .input)
                }
            }

            let offlineHidden = settings.audioHiddenDeviceUIDs.filter { uid in
                !snapshot.devices.contains { $0.id == uid }
            }
            if !offlineHidden.isEmpty {
                HStack {
                    Text("\(offlineHidden.count) offline hidden devices")
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button("Restore All Hidden") {
                        settings.audioHiddenDeviceUIDs = []
                    }
                    .controlSize(.small)
                }
            }
        } header: {
            SettingsSectionHeader(.audioDevices)
        } footer: {
            Text("Star output devices to include them in Cycle Audio Output.")
        }
    }

    // MARK: - Subviews

    @ViewBuilder
    private func priorityList(
        title: String,
        uids: Binding<[String]>,
        available: [AudioDevice],
        direction: AudioDirection
    ) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack {
                Text(title)
                    .font(.subheadline.weight(.medium))
                Spacer()
                let unranked = available.filter { !uids.wrappedValue.contains($0.id) }
                if !unranked.isEmpty {
                    Menu("Add Device") {
                        ForEach(unranked) { device in
                            Button(device.name) {
                                uids.wrappedValue.append(device.id)
                            }
                        }
                    }
                    .controlSize(.small)
                    .fixedSize()
                }
            }

            if uids.wrappedValue.isEmpty {
                Text("No priority order set. Add devices to rank them from highest to lowest.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else {
                ForEach(Array(uids.wrappedValue.enumerated()), id: \.element) { index, uid in
                    let device = available.first { $0.id == uid }
                    HStack(spacing: 8) {
                        Text(verbatim: "\(index + 1).")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                            .frame(width: 18, alignment: .trailing)
                        Image(
                            systemName: device?.sfSymbol(for: direction)
                                ?? (direction == .input ? "mic.fill" : "speaker.wave.2.fill")
                        )
                        .foregroundStyle(device == nil ? .tertiary : .secondary)
                        .frame(width: 16)
                        Text(device?.name ?? uid)
                            .lineLimit(1)
                            .foregroundStyle(device == nil ? .secondary : .primary)
                        if device == nil {
                            Text("Disconnected")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        Spacer()
                        Button {
                            guard index > 0 else { return }
                            uids.wrappedValue.swapAt(index, index - 1)
                        } label: {
                            Image(systemName: "chevron.up")
                        }
                        .buttonStyle(.borderless)
                        .disabled(index == 0)
                        .accessibilityLabel("Move up")

                        Button {
                            guard index + 1 < uids.wrappedValue.count else { return }
                            uids.wrappedValue.swapAt(index, index + 1)
                        } label: {
                            Image(systemName: "chevron.down")
                        }
                        .buttonStyle(.borderless)
                        .disabled(index + 1 >= uids.wrappedValue.count)
                        .accessibilityLabel("Move down")

                        Button {
                            uids.wrappedValue.remove(at: index)
                        } label: {
                            Image(systemName: "xmark")
                        }
                        .buttonStyle(.borderless)
                        .accessibilityLabel("Remove")
                    }
                    .padding(.vertical, 2)
                }
            }
        }
        .padding(.vertical, 4)
    }

    @ViewBuilder
    private func deviceRow(device: AudioDevice, direction: AudioDirection) -> some View {
        let isOutput = direction == .output
        let isActive =
            isOutput
            ? device.id == snapshot.defaultOutputUID
            : device.id == snapshot.defaultInputUID
        let isFavorite = settings.audioFavoriteOutputUIDs.contains(device.id)
        let isHidden = settings.audioHiddenDeviceUIDs.contains(device.id)

        HStack(spacing: 10) {
            Image(systemName: device.sfSymbol(for: direction))
                .foregroundStyle(isActive ? Color.accentColor : Color.secondary)
                .frame(width: 18)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(device.name)
                        .lineLimit(1)
                    if isActive {
                        Text("Active")
                            .font(.caption2.weight(.medium))
                            .padding(.horizontal, 6)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                            .foregroundStyle(Color.accentColor)
                    }
                }
                Text(
                    isOutput
                        ? String(localized: "Output · \(device.transport.displayName)")
                        : String(localized: "Input · \(device.transport.displayName)")
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }

            Spacer()

            if isOutput {
                Button {
                    toggleFavorite(device.id)
                } label: {
                    Image(systemName: isFavorite ? "star.fill" : "star")
                        .foregroundStyle(isFavorite ? Color.yellow : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help(
                    isFavorite
                        ? String(localized: "Remove from Favorite Outputs")
                        : String(localized: "Add to Favorite Outputs"))
                .accessibilityLabel(
                    isFavorite
                        ? String(localized: "Remove from Favorite Outputs")
                        : String(localized: "Add to Favorite Outputs"))
            }

            Button(isHidden ? "Unhide" : "Hide") {
                toggleHidden(device.id)
            }
            .controlSize(.small)
        }
    }

    // MARK: - Helpers

    private func reconcileMonitor() {
        guard settings.audioEnabled else {
            monitor?.stop()
            monitor = nil
            snapshot = .empty
            return
        }
        if monitor == nil {
            let newMonitor = AudioHardwareMonitor()
            newMonitor.onSnapshotChange = { _, updated in
                snapshot = updated
            }
            snapshot = newMonitor.start()
            monitor = newMonitor
        }
    }

    private func toggleFavorite(_ uid: String) {
        var list = settings.audioFavoriteOutputUIDs
        if let index = list.firstIndex(of: uid) {
            list.remove(at: index)
        } else {
            list.append(uid)
        }
        settings.audioFavoriteOutputUIDs = list
    }

    private func toggleHidden(_ uid: String) {
        var list = settings.audioHiddenDeviceUIDs
        if let index = list.firstIndex(of: uid) {
            list.remove(at: index)
        } else {
            list.append(uid)
        }
        settings.audioHiddenDeviceUIDs = list
    }
}
