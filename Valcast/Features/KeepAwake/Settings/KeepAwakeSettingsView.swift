import ServiceManagement
import SwiftUI

struct KeepAwakeSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppIndex.self) private var appIndex

    @State private var presetDraft = ""
    @State private var presetError: String?
    @State private var editingTrigger: KeepAwakeTrigger?
    @State private var isAddingTrigger = false
    @State private var daemonStatus: SMAppService.Status = .notRegistered
    @State private var daemonMessage: String?

    private let closedLidService = KeepAwakeClosedLidService()

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.keepAwakeEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .keepAwakeKeepAwake, title: "Enable Keep Awake",
                        subtitle: "Keep your Mac awake on demand, on a schedule, or while apps run.")
                }
            }
            .settingsAnchor(.keepAwakeKeepAwake)

            FeatureCommandsSection(owner: .keepAwake, anchor: .keepAwakeCommands)
                .settingsEnabled(settings.keepAwakeEnabled)

            menuBarSection(settings: $settings)
                .settingsEnabled(settings.keepAwakeEnabled)

            sessionSection(settings: $settings)
                .settingsEnabled(settings.keepAwakeEnabled)

            powerSection(settings: $settings)
                .settingsEnabled(settings.keepAwakeEnabled)

            closedLidSection(settings: $settings)
                .settingsEnabled(settings.keepAwakeEnabled)

            triggersSection(settings: $settings)
                .settingsEnabled(settings.keepAwakeEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.keepAwake)
        .task {
            daemonStatus = closedLidService.daemonStatus
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                daemonStatus = closedLidService.daemonStatus
            }
        }
        .sheet(isPresented: $isAddingTrigger) {
            KeepAwakeTriggerEditorSheet(trigger: nil) { created in
                settings.keepAwakeTriggers.append(created)
            }
        }
        .sheet(item: $editingTrigger) { trigger in
            KeepAwakeTriggerEditorSheet(trigger: trigger) { updated in
                if let index = settings.keepAwakeTriggers.firstIndex(where: { $0.id == updated.id }) {
                    settings.keepAwakeTriggers[index] = updated
                }
            }
        }
    }

    @ViewBuilder
    private func menuBarSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.keepAwakeMenuBarVisibility) {
                ForEach(KeepAwakeMenuBarVisibility.allCases) { visibility in
                    Text(visibility.title).tag(visibility)
                }
            } label: {
                SettingsRowTitle(.keepAwakeMenuBar, "Show in menu bar")
                Text("Shows a cup icon in the menu bar for quick access and status.")
            }

            Toggle(isOn: settings.keepAwakeShowsCountdown) {
                SettingsRowTitle(.keepAwakeMenuBar, "Show remaining time")
                Text("Displays a countdown beside the menu bar icon during timed sessions.")
            }
            .disabled(self.settings.keepAwakeMenuBarVisibility == .never)

            Picker(selection: settings.keepAwakeClickAction) {
                ForEach(KeepAwakeClickAction.allCases) { action in
                    Text(action.title).tag(action)
                }
            } label: {
                SettingsRowTitle(.keepAwakeMenuBar, "Left-click action")
                Text("Right-click or Option-click performs the alternate action.")
            }
            .disabled(self.settings.keepAwakeMenuBarVisibility == .never)
        } header: {
            SettingsSectionHeader(.keepAwakeMenuBar)
        }
    }

    @ViewBuilder
    private func sessionSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.keepAwakeMode) {
                ForEach(KeepAwakeMode.allCases) { mode in
                    Text(mode.title).tag(mode)
                }
            } label: {
                SettingsRowTitle(.keepAwakeSession, "Prevent")
                Text("Letting the display sleep saves power while downloads and builds keep running.")
            }

            Picker(selection: settings.keepAwakeDefaultDuration) {
                Text("Indefinitely").tag(0)
                ForEach(self.settings.keepAwakePresets, id: \.self) { seconds in
                    Text(TimerFormatting.duration(seconds, locale: .current)).tag(seconds)
                }
            } label: {
                SettingsRowTitle(.keepAwakeSession, "Default duration")
                Text("Used by Toggle Keep Awake, menu bar click-toggle, and start at launch.")
            }

            Toggle(isOn: settings.keepAwakeStartAtLaunch) {
                SettingsRowTitle(.keepAwakeSession, "Start session at launch")
                Text("Automatically starts a session using the default duration when Valcast opens.")
            }

            Toggle(isOn: settings.keepAwakeNudgeUserActivity) {
                SettingsRowTitle(.keepAwakeSession, "Keep status active")
                Text("Periodically declares local user activity so chat apps don't mark you away.")
            }

            Picker(selection: settings.keepAwakeEndingWarningMinutes) {
                Text("Off").tag(0)
                ForEach(KeepAwakePresets.warningLeadOptions.filter { $0 > 0 }, id: \.self) { minutes in
                    Text("\(minutes) minutes").tag(minutes)
                }
            } label: {
                SettingsRowTitle(.keepAwakeSession, "Warn before ending")
                Text("Shows a banner and notification before a timed session expires.")
            }

            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    SettingsRowTitle(.keepAwakeSession, "Preset durations")
                    Spacer()
                    if self.settings.keepAwakePresets != KeepAwakePresets.defaults {
                        Button("Reset Defaults") {
                            self.settings.keepAwakePresets = KeepAwakePresets.defaults
                        }
                        .controlSize(.small)
                    }
                }
                ForEach(self.settings.keepAwakePresets, id: \.self) { seconds in
                    HStack {
                        Text(TimerFormatting.duration(seconds, locale: .current))
                        Spacer()
                        Button {
                            removePreset(seconds)
                        } label: {
                            Image(systemName: "xmark.circle.fill")
                                .foregroundStyle(.tertiary)
                        }
                        .buttonStyle(.plain)
                        .disabled(self.settings.keepAwakePresets.count <= 1)
                        .accessibilityLabel(
                            String(
                                localized: "Remove \(TimerFormatting.duration(seconds, locale: .current))")
                        )
                    }
                }
                HStack(spacing: 8) {
                    TextField("Add duration (e.g. 45m, 3h)", text: $presetDraft)
                        .textFieldStyle(.roundedBorder)
                        .onSubmit { addPreset() }
                    Button("Add") { addPreset() }
                        .disabled(presetDraft.trimmingCharacters(in: .whitespaces).isEmpty)
                }
                if let presetError {
                    Text(presetError)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        } header: {
            SettingsSectionHeader(.keepAwakeSession)
        }
    }

    @ViewBuilder
    private func powerSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.keepAwakeEndOnLowBattery) {
                SettingsRowTitle(.keepAwakePower, "End on low battery")
                Text("Stops the session while on battery once charge drops below the threshold.")
            }
            if self.settings.keepAwakeEndOnLowBattery {
                Stepper(
                    value: settings.keepAwakeLowBatteryThreshold,
                    in: KeepAwakePresets.batteryThresholdRange,
                    step: 5
                ) {
                    LabeledContent("Battery threshold") {
                        Text(verbatim: "\(self.settings.keepAwakeLowBatteryThreshold)%")
                            .monospacedDigit()
                    }
                }
            }

            Toggle(isOn: settings.keepAwakeEndOnPowerDisconnect) {
                SettingsRowTitle(.keepAwakePower, "End when power adapter disconnects")
                Text("Automatically ends an active session if the charger is unplugged.")
            }
        } header: {
            SettingsSectionHeader(.keepAwakePower)
        }
    }

    @ViewBuilder
    private func closedLidSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.keepAwakeClosedLidDefault) {
                SettingsRowTitle(.keepAwakeClosedLid, "Keep awake with lid closed by default")
                Text("Prevents clamshell sleep even without an external display or power adapter.")
            }

            Toggle(isOn: settings.keepAwakeEndClosedLidOnLowBattery) {
                SettingsRowTitle(.keepAwakeClosedLid, "End closed-lid mode on low battery")
                Text("Restores normal lid sleep when battery drops below the limit.")
            }
            if self.settings.keepAwakeEndClosedLidOnLowBattery {
                Stepper(
                    value: settings.keepAwakeClosedLidBatteryThreshold,
                    in: KeepAwakePresets.batteryThresholdRange,
                    step: 5
                ) {
                    LabeledContent("Closed-lid battery limit") {
                        Text(verbatim: "\(self.settings.keepAwakeClosedLidBatteryThreshold)%")
                            .monospacedDigit()
                    }
                }
            }

            LabeledContent {
                daemonActionControl
            } label: {
                SettingsRowTitle(.keepAwakeClosedLid, "Privileged helper")
                Text(daemonStatusDescription)
            }
            if let daemonMessage {
                Text(daemonMessage)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            SettingsSectionHeader(.keepAwakeClosedLid)
        } footer: {
            Text("Without the approved helper, toggling closed-lid mode prompts for an administrator password each time.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private var daemonActionControl: some View {
        switch daemonStatus {
        case .enabled:
            HStack(spacing: 8) {
                Text("Enabled")
                    .foregroundStyle(.secondary)
                Button("Remove", role: .destructive) { unregisterDaemon() }
            }
        case .requiresApproval:
            Button("Open Login Items…") {
                closedLidService.openLoginItemsSettings()
            }
        case .notRegistered, .notFound:
            Button("Install Helper…") { registerDaemon() }
        @unknown default:
            Button("Install Helper…") { registerDaemon() }
        }
    }

    private var daemonStatusDescription: String {
        switch daemonStatus {
        case .enabled:
            String(localized: "Approved in Login Items; closed-lid mode switches without prompting.")
        case .requiresApproval:
            String(localized: "Registered — approve Valcast in System Settings › Login Items.")
        case .notRegistered:
            String(localized: "Install once to toggle closed-lid mode without repeated password prompts.")
        case .notFound:
            String(localized: "Unavailable in unsigned builds; administrator prompts will be used instead.")
        @unknown default:
            String(localized: "Install once to toggle closed-lid mode without repeated password prompts.")
        }
    }

    @ViewBuilder
    private func triggersSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            if self.settings.keepAwakeTriggers.isEmpty {
                Text("No triggers yet. Add one to keep your Mac awake automatically.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(settings.keepAwakeTriggers) { $trigger in
                    HStack(spacing: 10) {
                        Toggle("", isOn: $trigger.isEnabled)
                            .labelsHidden()
                        VStack(alignment: .leading, spacing: 2) {
                            Text(triggerRowTitle(trigger))
                                .lineLimit(1)
                            if let subtitle = triggerRowSubtitle(trigger) {
                                Text(subtitle)
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                        Spacer()
                        Button("Edit") { editingTrigger = trigger }
                            .controlSize(.small)
                        Button {
                            self.settings.keepAwakeTriggers.removeAll { $0.id == trigger.id }
                        } label: {
                            Image(systemName: "trash")
                                .foregroundStyle(.secondary)
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel(String(localized: "Delete Trigger"))
                    }
                }
            }
            Button("Add Trigger…") { isAddingTrigger = true }
        } header: {
            SettingsSectionHeader(.keepAwakeTriggers)
        } footer: {
            Text("Automatic sessions end when their trigger stops matching. Manual sessions always take precedence.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private func addPreset() {
        let trimmed = presetDraft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        guard let parsed = TimerRequest.parse(trimmed), parsed.label == nil,
            parsed.seconds >= 60, parsed.seconds <= 24 * 3600
        else {
            presetError = String(localized: "Enter a duration between 1m and 24h, like 45m or 3h.")
            return
        }
        presetError = nil
        presetDraft = ""
        settings.keepAwakePresets = KeepAwakePresets.sanitized(
            settings.keepAwakePresets + [parsed.seconds])
    }

    private func removePreset(_ seconds: Int) {
        let remaining = settings.keepAwakePresets.filter { $0 != seconds }
        guard !remaining.isEmpty else { return }
        settings.keepAwakePresets = remaining
        if settings.keepAwakeDefaultDuration == seconds {
            settings.keepAwakeDefaultDuration = 0
        }
    }

    private func registerDaemon() {
        daemonMessage = nil
        do {
            daemonStatus = try closedLidService.registerDaemon()
            if daemonStatus == .requiresApproval {
                closedLidService.openLoginItemsSettings()
            }
        } catch {
            daemonStatus = closedLidService.daemonStatus
            daemonMessage = error.localizedDescription
        }
    }

    private func unregisterDaemon() {
        daemonMessage = nil
        Task {
            let liveDisabled = await closedLidService.readSystemSleepDisabled() == true
            let needsRestore = closedLidService.isOwnedByUs || liveDisabled
            if needsRestore {
                let restored = await closedLidService.setSleepDisabled(false)
                guard restored == .succeeded else {
                    daemonStatus = closedLidService.daemonStatus
                    daemonMessage = String(localized: "Restore system sleep before removing the helper.")
                    return
                }
            }
            do {
                try await closedLidService.unregisterDaemon()
                daemonStatus = closedLidService.daemonStatus
            } catch {
                daemonStatus = closedLidService.daemonStatus
                daemonMessage = error.localizedDescription
            }
        }
    }

    private func triggerRowTitle(_ trigger: KeepAwakeTrigger) -> String {
        switch trigger.kind {
        case .app(let bundleID, let frontmost):
            let (name, _) = AppPresentation.resolve(bundleID: bundleID, in: appIndex)
            return frontmost
                ? String(localized: "While \(name) is frontmost")
                : String(localized: "While \(name) is running")
        case .powerAdapter:
            return String(localized: "While on power adapter")
        case .externalDisplay:
            return String(localized: "While external display is connected")
        case .schedule(let schedule):
            return KeepAwakeCoordinator.scheduleSummary(schedule)
        }
    }

    private func triggerRowSubtitle(_ trigger: KeepAwakeTrigger) -> String? {
        var parts: [String] = []
        if case .schedule(let schedule) = trigger.kind {
            parts.append(Self.weekdaySummary(schedule.weekdays))
        }
        if trigger.allowClosedLid {
            parts.append(String(localized: "Closed-lid enabled"))
        }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    private static func weekdaySummary(_ weekdays: Set<Int>) -> String {
        if weekdays == KeepAwakeSchedule.allWeekdays { return String(localized: "Every day") }
        if weekdays == KeepAwakeSchedule.workdays { return String(localized: "Weekdays") }
        if weekdays == [1, 7] { return String(localized: "Weekends") }
        let symbols = Calendar.current.shortWeekdaySymbols
        return weekdays.sorted().compactMap { day -> String? in
            let index = day - 1
            return symbols.indices.contains(index) ? symbols[index] : nil
        }.joined(separator: ", ")
    }
}

extension KeepAwakeMode {
    var title: String {
        switch self {
        case .display: String(localized: "Display and system sleep")
        case .system: String(localized: "System sleep only")
        }
    }
}

extension KeepAwakeMenuBarVisibility {
    var title: String {
        switch self {
        case .always: String(localized: "Always")
        case .whenActive: String(localized: "Only while active")
        case .never: String(localized: "Never")
        }
    }
}

extension KeepAwakeClickAction {
    var title: String {
        switch self {
        case .toggle: String(localized: "Toggle session")
        case .menu: String(localized: "Open menu")
        }
    }
}
