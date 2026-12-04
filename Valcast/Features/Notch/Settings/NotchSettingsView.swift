import SwiftUI

struct NotchSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.notchEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .notchNotch,
                        title: "Enable Notch",
                        subtitle: """
                            Turn the top edge of your screen into a Dynamic Island for media, \
                            timers, calendar, battery, and file staging.
                            """)
                }
            }
            .settingsAnchor(.notchNotch)

            Section {
                Picker(selection: $settings.notchScreenMode) {
                    ForEach(NotchScreenMode.allCases, id: \.self) { mode in
                        Text(verbatim: mode.title).tag(mode)
                    }
                } label: {
                    SettingsRowTitle(.notchDisplay, "Show on")
                }

                Picker(selection: $settings.notchNonNotchStyle) {
                    ForEach(NotchNonNotchStyle.allCases, id: \.self) { style in
                        Text(verbatim: style.title).tag(style)
                    }
                } label: {
                    SettingsRowTitle(.notchDisplay, "Non-Notch Displays")
                }

                Toggle(isOn: $settings.notchShowInFullScreen) {
                    SettingsRowTitle(.notchDisplay, "Show in full-screen apps")
                }
            } header: {
                SettingsSectionHeader(.notchDisplay)
            }
            .settingsEnabled(settings.notchEnabled)

            Section {
                Toggle(isOn: $settings.notchOpenOnHover) {
                    SettingsRowTitle(.notchInteraction, "Open on hover")
                }

                Picker(selection: $settings.notchHoverDelay) {
                    ForEach(NotchHoverDelay.allCases, id: \.self) { delay in
                        Text(verbatim: delay.title).tag(delay)
                    }
                } label: {
                    SettingsRowTitle(.notchInteraction, "Hover Delay")
                }
                .settingsEnabled(settings.notchOpenOnHover)

                Toggle(isOn: $settings.notchHapticsEnabled) {
                    SettingsRowTitle(.notchInteraction, "Haptic feedback")
                }
            } header: {
                SettingsSectionHeader(.notchInteraction)
            }
            .settingsEnabled(settings.notchEnabled)

            Section {
                Toggle(isOn: $settings.notchShowsNowPlaying) {
                    SettingsRowTitle(.notchActivities, "Now Playing")
                }
                Toggle(isOn: $settings.notchShowsTimers) {
                    SettingsRowTitle(.notchActivities, "Running Timers")
                }
                Toggle(isOn: $settings.notchShowsKeepAwake) {
                    SettingsRowTitle(.notchActivities, "Keep Awake Indicator")
                }
                Toggle(isOn: $settings.notchShowsCharging) {
                    SettingsRowTitle(.notchActivities, "Charging Status")
                }
            } header: {
                SettingsSectionHeader(.notchActivities)
            }
            .settingsEnabled(settings.notchEnabled)

            Section {
                Toggle(isOn: $settings.notchShowsVolumeHUD) {
                    SettingsRowTitle(.notchNotifications, "Volume Changes")
                }
                Toggle(isOn: $settings.notchShowsBatteryHUD) {
                    SettingsRowTitle(.notchNotifications, "Power Connected & Disconnected")
                }
                Toggle(isOn: $settings.notchShowsTimerFinishedHUD) {
                    SettingsRowTitle(.notchNotifications, "Timer Finished")
                }
            } header: {
                SettingsSectionHeader(.notchNotifications)
            }
            .settingsEnabled(settings.notchEnabled)

            FeatureCommandsSection(owner: .notch, anchor: .notchCommands)
                .settingsEnabled(settings.notchEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.notch)
    }
}
