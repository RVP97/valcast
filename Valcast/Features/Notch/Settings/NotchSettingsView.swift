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
                Picker(selection: $settings.notchIslandMaterial) {
                    ForEach(NotchIslandMaterial.allCases, id: \.self) { material in
                        Text(verbatim: material.title).tag(material)
                    }
                } label: {
                    SettingsRowTitle(.notchAppearance, "Island Material")
                    Text("Liquid Glass applies to the open island. The closed notch stays black.")
                }

                Picker(selection: $settings.notchHomeLayout) {
                    ForEach(NotchHomeLayout.allCases, id: \.self) { layout in
                        Text(verbatim: layout.title).tag(layout)
                    }
                } label: {
                    SettingsRowTitle(.notchAppearance, "Home Page")
                    Text("Summary shows a tile for each page with something to say.")
                }

                Toggle(isOn: $settings.notchShowsAgentFace) {
                    SettingsRowTitle(.notchAppearance, "Agent Face")
                    Text("Show a small face in the closed notch that reacts to your AI agents.")
                }
                .settingsEnabled(settings.notchAIAgentsEnabled)
            } header: {
                SettingsSectionHeader(.notchAppearance)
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
                Toggle(isOn: $settings.notchShowsMicrophone) {
                    SettingsRowTitle(.notchActivities, "Microphone in Use")
                    Text("Show which app is recording and for how long. Valcast’s own dictation is left out.")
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
                Toggle(isOn: $settings.notchShowsDownloadsHUD) {
                    SettingsRowTitle(.notchNotifications, "Finished Downloads")
                    Text("Flash each file that lands in Downloads and add it to the tray.")
                }
                Toggle(isOn: $settings.notchShowsScreenshotsHUD) {
                    SettingsRowTitle(.notchNotifications, "New Screenshots")
                    Text("Flash each new screenshot and add it to the tray.")
                }
            } header: {
                SettingsSectionHeader(.notchNotifications)
            }
            .settingsEnabled(settings.notchEnabled)

            Section {
                Toggle(isOn: $settings.notchVolumeMixerEnabled) {
                    SettingsRowTitle(.notchAudio, "Volume Mixer")
                    Text("""
                        Set each app's volume, up to double its normal level, on the notch's Sound \
                        page. Needs System Audio Recording permission, which macOS asks for on first use.
                        """)
                }
                Toggle(isOn: $settings.notchLyricsEnabled) {
                    SettingsRowTitle(.notchAudio, "Synced Lyrics")
                    Text("""
                        Show time-synced lyrics on the Media page. The song's title, artist, album \
                        and length are sent to LRCLIB when you open them.
                        """)
                }
            } header: {
                SettingsSectionHeader(.notchAudio)
            }
            .settingsEnabled(settings.notchEnabled)

            Section {
                Toggle(isOn: $settings.notchDisplayControlEnabled) {
                    SettingsRowTitle(.notchMonitors, "Brightness & Input Control")
                    Text("""
                        Set brightness, contrast and input for external displays that support \
                        DDC/CI, on the notch's Displays page. Needs a Mac with Apple silicon.
                        """)
                }
            } header: {
                SettingsSectionHeader(.notchMonitors)
            }
            .settingsEnabled(settings.notchEnabled)

            AIAgentsSettingsSection()
                .settingsEnabled(settings.notchEnabled)

            FeatureCommandsSection(owner: .notch, anchor: .notchCommands)
                .settingsEnabled(settings.notchEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.notch)
    }
}
