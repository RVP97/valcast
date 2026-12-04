import SwiftUI

struct KeyboardCleanSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp

    @State private var accessibilityTrusted = Permissions.isAccessibilityTrusted()

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.keyboardCleanEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .keyboardCleanEnable,
                        title: "Enable Keyboard Clean",
                        subtitle:
                            "Temporarily lock your keyboard and optionally your trackpad while cleaning your Mac."
                    )
                }

                if settings.keyboardCleanEnabled && !accessibilityTrusted {
                    permissionRow
                }

                if settings.keyboardCleanEnabled && accessibilityTrusted {
                    LabeledContent {
                        HStack(spacing: Theme.Spacing.sm) {
                            Button("Lock Keyboard") {
                                mainApp.send(.startKeyboardClean(lockPointer: false))
                            }
                            Button("Lock Keyboard & Trackpad") {
                                mainApp.send(.startKeyboardClean(lockPointer: true))
                            }
                        }
                    } label: {
                        SettingsRowTitle(.keyboardCleanEnable, "Start cleaning now")
                        Text("Installs the input lock only while cleaning is active.")
                    }
                }
            }
            .settingsAnchor(.keyboardCleanEnable)

            FeatureCommandsSection(owner: .keyboardClean, anchor: .keyboardCleanCommands)
                .settingsEnabled(settings.keyboardCleanEnabled)

            safetySection(settings: $settings)
                .settingsEnabled(settings.keyboardCleanEnabled)

            feedbackSection(settings: $settings)
                .settingsEnabled(settings.keyboardCleanEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.keyboardClean)
        .task {
            accessibilityTrusted = Permissions.isAccessibilityTrusted()
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                accessibilityTrusted = Permissions.isAccessibilityTrusted()
            }
        }
    }

    // MARK: - Sections

    private var permissionRow: some View {
        LabeledContent {
            Button("Grant Access…") {
                Permissions.openAccessibilitySettings()
            }
            .help("Opens Privacy & Security › Accessibility.")
        } label: {
            Label {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Accessibility access required")
                    Text("Required to block keyboard, media key, and trackpad input while cleaning.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }
        }
    }

    @ViewBuilder
    private func safetySection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.keyboardCleanAutoUnlockSeconds) {
                ForEach(KeyboardCleanSafetyPolicy.durationPresets, id: \.self) { seconds in
                    Text(KeyboardCleanFormatting.durationPresetLabel(seconds)).tag(seconds)
                }
                Text(KeyboardCleanFormatting.durationPresetLabel(0)).tag(0)
            } label: {
                SettingsRowTitle(.keyboardCleanSafety, "Auto-unlock timer")
                Text(
                    "Automatically unlocks after the countdown. Trackpad lock always enforces a safety timer."
                )
            }

            Picker(selection: settings.keyboardCleanUnlockShortcut) {
                ForEach(KeyboardCleanUnlockShortcut.allCases) { shortcut in
                    Text(shortcut.title).tag(shortcut)
                }
            } label: {
                SettingsRowTitle(.keyboardCleanSafety, "Emergency unlock shortcut")
                Text("Always detected before input is swallowed, even when the trackpad is locked.")
            }

            Toggle(isOn: settings.keyboardCleanLockPointerByDefault) {
                SettingsRowTitle(.keyboardCleanSafety, "Lock trackpad by default")
                Text(
                    "Blocks clicks and scrolling when running Clean Keyboard, while keeping Unlock clickable."
                )
            }
        } header: {
            SettingsSectionHeader(.keyboardCleanSafety)
        }
    }

    @ViewBuilder
    private func feedbackSection(settings: Bindable<AppSettings>) -> some View {
        Section {
            Picker(selection: settings.keyboardCleanOverlayPlacement) {
                ForEach(KeyboardCleanOverlayPlacement.allCases) { placement in
                    Text(placement.title).tag(placement)
                }
            } label: {
                SettingsRowTitle(.keyboardCleanFeedback, "Overlay display")
                Text("Choose whether the floating lock card appears on the primary screen or all screens.")
            }

            Toggle(isOn: settings.keyboardCleanPlaysSound) {
                SettingsRowTitle(.keyboardCleanFeedback, "Play confirmation sounds")
                Text("Plays a subtle sound when cleaning lock engages and unlocks.")
            }

            Toggle(isOn: settings.keyboardCleanShowInMenuBar) {
                SettingsRowTitle(.keyboardCleanFeedback, "Show in menu bar")
                Text("Adds a menu bar icon for quick locking and live countdown status.")
            }
        } header: {
            SettingsSectionHeader(.keyboardCleanFeedback)
        }
    }
}
