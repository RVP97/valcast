import SwiftUI

struct DiskUsageSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp
    @State private var hasFullDiskAccess = Permissions.hasFullDiskAccess()

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.diskUsageEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .diskUsageEnable, title: "Enable Disk Usage Map",
                        subtitle: """
                            Interactive sunburst and treemap disk analyzer with safe Trash staging. \
                            Holds zero memory while closed.
                            """)
                }
            }
            .settingsAnchor(.diskUsageEnable)

            Section {
                Picker(selection: $settings.diskUsageDefaultVisualization) {
                    ForEach(DiskVisualizationMode.allCases) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    SettingsRowTitle(.diskUsageDisplay, "Default Visualization")
                }
                .settingsEnabled(settings.diskUsageEnabled)

                Picker(selection: $settings.diskUsageSizeMetric) {
                    ForEach(DiskSizeMetric.allCases) { metric in
                        Text(metric.title).tag(metric)
                    }
                } label: {
                    SettingsRowTitle(.diskUsageDisplay, "Default Size Metric")
                    Text("Allocated size reflects actual disk blocks; logical size reflects file data length.")
                }
                .settingsEnabled(settings.diskUsageEnabled)

                Toggle(isOn: $settings.diskUsageTreatPackagesAsFiles) {
                    SettingsRowTitle(.diskUsageDisplay, "Treat Packages as Single Files")
                    Text("Display .app bundles and libraries as single items instead of expanding their contents.")
                }
                .settingsEnabled(settings.diskUsageEnabled)

                LabeledContent {
                    Button("Open Disk Usage Map") {
                        mainApp.send(.openDiskUsage)
                    }
                } label: {
                    SettingsRowTitle(.diskUsageDisplay, "Disk Usage Window")
                    Text("Open the interactive volume and folder analyzer.")
                }
                .settingsEnabled(settings.diskUsageEnabled)
            } header: {
                SettingsSectionHeader(.diskUsageDisplay)
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        Text(hasFullDiskAccess ? "Granted" : "Not Granted")
                            .font(.callout)
                            .foregroundStyle(
                                hasFullDiskAccess ? Theme.Colors.success : Theme.Colors.textSecondary)
                        Button("Open System Settings") {
                            Permissions.openFullDiskAccessSettings()
                        }
                    }
                } label: {
                    SettingsRowTitle(.diskUsagePermissions, "Full Disk Access")
                    Text("Optional for your Home folder; required to include protected system and app data folders.")
                }
            } header: {
                SettingsSectionHeader(.diskUsagePermissions)
            }
            .settingsEnabled(settings.diskUsageEnabled)

            FeatureCommandsSection(owner: .diskUsage, anchor: .diskUsageCommands)
                .settingsEnabled(settings.diskUsageEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.diskUsage)
        .onAppear { hasFullDiskAccess = Permissions.hasFullDiskAccess() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            hasFullDiskAccess = Permissions.hasFullDiskAccess()
        }
    }
}
