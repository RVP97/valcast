import AppKit
import SwiftUI

struct IdleAppsSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppIndex.self) private var appIndex
    @Environment(MainAppLink.self) private var mainApp

    @State private var pickingApp = false

    private var status: MainAppStatus.IdleApps { mainApp.status.idleApps }

    private var suggestedPresets: [IdleAppPreset] {
        let installedIDs = Set(appIndex.apps.compactMap(\.bundleID))
        let installedMatches = IdleAppPresetCatalog.suggestedPresets(
            excluding: settings.idleAppsRules,
            installedBundleIDs: installedIDs.isEmpty ? nil : installedIDs)
        if !installedMatches.isEmpty { return installedMatches }
        return IdleAppPresetCatalog.suggestedPresets(excluding: settings.idleAppsRules)
    }

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.idleAppsEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .idleAppsEnable, title: "Enable Idle Apps",
                        subtitle:
                            "Automatically hides or gracefully quits apps after they sit inactive in the background."
                    )
                }

                if settings.idleAppsEnabled {
                    statusControlsRow
                }
            }
            .settingsAnchor(.idleAppsEnable)

            FeatureCommandsSection(owner: .idleApps, anchor: .idleAppsCommands)
                .settingsEnabled(settings.idleAppsEnabled)

            rulesSection
                .settingsEnabled(settings.idleAppsEnabled)

            if !suggestedPresets.isEmpty {
                presetsSection
                    .settingsEnabled(settings.idleAppsEnabled)
            }

            safetySection(settings: $settings)
                .settingsEnabled(settings.idleAppsEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.idleApps)
    }

    // MARK: - Sections

    private var statusControlsRow: some View {
        HStack(spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(statusHeadline)
                    .font(.body)
                Text(statusSubtitle)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: Theme.Spacing.md)

            if let record = status.lastAutoQuitApp {
                Button("Reopen \(record.appName)") {
                    mainApp.send(.reopenLastAutoQuitApp)
                }
                .controlSize(.small)
                .help("Reopens the last application automatically quit by Idle Apps.")
            }

            Button(settings.idleAppsPaused ? "Resume" : "Pause") {
                settings.idleAppsPaused.toggle()
            }
            .controlSize(.small)

            Button("Run Check Now") {
                mainApp.send(.runIdleAppsCheckNow)
            }
            .controlSize(.small)
            .disabled(settings.idleAppsPaused || !settings.idleAppsRules.contains(where: \.isEnabled))
        }
    }

    private var rulesSection: some View {
        Section {
            if settings.idleAppsRules.isEmpty {
                Text("No app rules yet. Add an application below or pick a quick preset.")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                TimelineView(.periodic(from: .now, by: 5)) { context in
                    ForEach(settings.idleAppsRules) { rule in
                        IdleAppRuleRow(
                            rule: rule,
                            liveState: IdleAppScheduler.liveState(
                                for: rule,
                                snapshot: status.snapshots[rule.id],
                                now: context.date,
                                isPaused: settings.idleAppsPaused,
                                pausedAt: status.pausedAt),
                            onChangeAction: { action in
                                mutateRule(id: rule.id) { $0.action = action }
                            },
                            onChangeMinutes: { minutes in
                                mutateRule(id: rule.id) { $0.idleMinutes = IdleAppsBounds.clampedMinutes(minutes) }
                            },
                            onToggleEnabled: { enabled in
                                mutateRule(id: rule.id) { $0.isEnabled = enabled }
                            },
                            onRemove: { removeRule(id: rule.id) }
                        )
                    }
                }
            }

            Button("Add Application…") { pickingApp = true }
                .popover(isPresented: $pickingApp, arrowEdge: .bottom) {
                    AppPickerPopover(excluded: excludedBundleIDs) { bundleID in
                        addRule(IdleAppRule(bundleID: bundleID, action: .hide, idleMinutes: 15, isEnabled: true))
                        pickingApp = false
                    }
                }
        } header: {
            SettingsSectionHeader(.idleAppsRules)
        } footer: {
            Text(
                "Zero polling: Idle Apps sleeps until the exact next app deadline and pauses timers while your Mac sleeps."
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    private var presetsSection: some View {
        Section {
            ForEach(suggestedPresets) { preset in
                IdleAppPresetRow(preset: preset) {
                    addRule(preset.rule)
                }
            }
        } header: {
            SettingsSectionHeader(.idleAppsPresets)
        } footer: {
            Text("One-click suggestions for common distractors. Nothing is added until you click Add.")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    @ViewBuilder
    private func safetySection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Toggle(isOn: settings.idleAppsSkipAudioApps) {
                SettingsRowTitle(.idleAppsSafety, "Skip apps playing audio")
                Text("Defers hiding or quitting while an app is actively outputting audio or media.")
            }

            Toggle(isOn: settings.idleAppsSkipFullscreenApps) {
                SettingsRowTitle(.idleAppsSafety, "Skip apps with fullscreen windows")
                Text("Leaves apps alone while any of their windows is in fullscreen mode.")
            }

            Toggle(isOn: settings.idleAppsNotifyHUD) {
                SettingsRowTitle(.idleAppsSafety, "Show notification on hide or quit")
                Text("Briefly displays a pill HUD whenever an idle app is automatically hidden or quit.")
            }
        } header: {
            SettingsSectionHeader(.idleAppsSafety)
        } footer: {
            Text(
                """
                Idle Apps never acts on the active frontmost app and never force-kills: Quit sends \
                a standard ⌘Q so apps with unsaved documents can prompt cleanly.
                """
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
    }

    // MARK: - Helpers

    private var excludedBundleIDs: Set<String> {
        var ids = Set(settings.idleAppsRules.map(\.bundleID))
        if let own = Bundle.main.bundleIdentifier {
            ids.insert(own)
        }
        return ids
    }

    private var statusHeadline: String {
        if settings.idleAppsPaused { return String(localized: "Idle Apps Paused") }
        let enabledCount = settings.idleAppsRules.filter(\.isEnabled).count
        if enabledCount == 0 { return String(localized: "No Active Rules") }
        return String(localized: "Monitoring \(enabledCount) apps")
    }

    private var statusSubtitle: String {
        if settings.idleAppsPaused {
            return String(localized: "Idle timers are frozen until you resume.")
        }
        if !settings.idleAppsRules.contains(where: \.isEnabled) {
            return String(localized: "Add or enable a rule to begin tracking idle time.")
        }
        return String(localized: "Sleep-aware scheduling with zero background polling.")
    }

    private func addRule(_ rule: IdleAppRule) {
        var rules = settings.idleAppsRules
        guard !rules.contains(where: { $0.id == rule.id }) else { return }
        rules.append(rule)
        settings.idleAppsRules = IdleAppsBounds.sanitizedRules(
            rules, excludingBundleID: Bundle.main.bundleIdentifier)
    }

    private func mutateRule(id: String, _ mutation: (inout IdleAppRule) -> Void) {
        var rules = settings.idleAppsRules
        guard let index = rules.firstIndex(where: { $0.id == id }) else { return }
        mutation(&rules[index])
        settings.idleAppsRules = rules
    }

    private func removeRule(id: String) {
        settings.idleAppsRules.removeAll { $0.id == id }
    }
}

private struct IdleAppRuleRow: View {
    let rule: IdleAppRule
    let liveState: IdleAppLiveState
    let onChangeAction: (IdleAppAction) -> Void
    let onChangeMinutes: (Int) -> Void
    let onToggleEnabled: (Bool) -> Void
    let onRemove: () -> Void

    @Environment(AppIndex.self) private var appIndex
    @State private var editingCustomMinutes = false
    @State private var customMinutesDraft = 15

    var body: some View {
        let (name, icon) = AppPresentation.resolve(bundleID: rule.bundleID, in: appIndex)
        LabeledContent {
            HStack(spacing: Theme.Spacing.sm) {
                Picker(
                    "Action",
                    selection: Binding(get: { rule.action }, set: { onChangeAction($0) })
                ) {
                    ForEach(IdleAppAction.allCases) { action in
                        Text(action.title).tag(action)
                    }
                }
                .labelsHidden()
                .pickerStyle(.menu)
                .controlSize(.small)
                .frame(width: 74)

                timeoutMenu

                Toggle(
                    "Enable \(name) rule",
                    isOn: Binding(get: { rule.isEnabled }, set: { onToggleEnabled($0) })
                )
                .labelsHidden()
                .toggleStyle(.switch)
                .controlSize(.mini)

                Button(action: onRemove) {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.tertiary)
                }
                .buttonStyle(.plain)
                .accessibilityLabel("Remove \(name) rule")
            }
        } label: {
            Label {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(name).lineLimit(1)
                    Text(IdleAppScheduler.statusLabel(for: liveState))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(statusColor)
                        .lineLimit(1)
                }
            } icon: {
                Image(nsImage: icon)
                    .resizable()
                    .frame(width: SettingsListMetrics.iconSize, height: SettingsListMetrics.iconSize)
                    .opacity(rule.isEnabled ? 1 : 0.45)
            }
        }
        .popover(isPresented: $editingCustomMinutes, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: Theme.Spacing.md) {
                Text("Custom idle timeout")
                    .font(.headline)
                HStack(spacing: Theme.Spacing.sm) {
                    TextField(
                        "Minutes",
                        value: $customMinutesDraft,
                        format: .number
                    )
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 72)
                    Stepper(
                        "",
                        value: $customMinutesDraft,
                        in: IdleAppsBounds.minuteRange
                    )
                    .labelsHidden()
                    Text("minutes")
                        .foregroundStyle(.secondary)
                }
                HStack {
                    Spacer()
                    Button("Cancel") { editingCustomMinutes = false }
                    Button("Apply") {
                        onChangeMinutes(customMinutesDraft)
                        editingCustomMinutes = false
                    }
                    .keyboardShortcut(.defaultAction)
                }
            }
            .padding(Theme.Spacing.lg)
            .frame(width: 240)
        }
    }

    private var timeoutMenu: some View {
        Menu {
            ForEach(IdleAppsBounds.presetMinutes, id: \.self) { minutes in
                Button {
                    onChangeMinutes(minutes)
                } label: {
                    if rule.idleMinutes == minutes {
                        Label(
                            IdleAppsBounds.formatTimeout(minutes: minutes),
                            systemImage: "checkmark")
                    } else {
                        Text(IdleAppsBounds.formatTimeout(minutes: minutes))
                    }
                }
            }
            Divider()
            Button("Custom…") {
                customMinutesDraft = rule.idleMinutes
                editingCustomMinutes = true
            }
        } label: {
            Text(IdleAppsBounds.formatTimeout(minutes: rule.idleMinutes))
                .monospacedDigit()
        }
        .controlSize(.small)
        .frame(width: 84)
    }

    private var statusColor: Color {
        switch liveState {
        case .activeNow: .green
        case .paused: .orange
        case .protected: .blue
        case .countingDown, .due, .hidden: .secondary
        case .notRunning, .disabled: .secondary
        }
    }
}

private struct IdleAppPresetRow: View {
    let preset: IdleAppPreset
    let onAdd: () -> Void

    @Environment(AppIndex.self) private var appIndex

    var body: some View {
        let resolved = AppPresentation.resolve(bundleID: preset.bundleID, in: appIndex)
        let displayName = resolved.name == preset.bundleID ? preset.defaultName : resolved.name
        LabeledContent {
            HStack(spacing: Theme.Spacing.md) {
                Text(
                    verbatim:
                        "\(preset.action.title) · \(IdleAppsBounds.formatTimeout(minutes: preset.idleMinutes))"
                )
                .font(.caption)
                .foregroundStyle(.secondary)
                Button("Add", action: onAdd)
                    .controlSize(.small)
            }
        } label: {
            Label {
                Text(displayName).lineLimit(1)
            } icon: {
                Image(nsImage: resolved.icon)
                    .resizable()
                    .frame(width: SettingsListMetrics.iconSize, height: SettingsListMetrics.iconSize)
            }
        }
    }
}
