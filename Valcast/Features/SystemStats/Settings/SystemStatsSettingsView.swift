import SwiftUI

struct SystemStatsSettingsView: View {
    @Environment(AppSettings.self) private var settings

    var body: some View {
        @Bindable var settings = settings
        let sensors = SystemStatsConfiguration.sanitize(settings.systemStatsSensors)

        Form {
            Section {
                Toggle(isOn: $settings.systemStatsEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .systemStatsSystemStats,
                        title: "Enable System Stats",
                        subtitle: """
                            Monitor CPU, memory, network, disk, and battery in your menu bar \
                            with live history graphs.
                            """)
                }
            }
            .settingsAnchor(.systemStatsSystemStats)

            Section {
                Toggle(isOn: $settings.systemStatsMenuBarVisible) {
                    SettingsRowTitle(.systemStatsDisplay, "Show in menu bar")
                    Text("When off, background polling pauses until you open System Stats.")
                }

                Toggle(isOn: $settings.systemStatsCombinedMenuBar) {
                    SettingsRowTitle(.systemStatsDisplay, "Combine into one item")
                    Text("Display all enabled monitors side by side inside a single menu bar item.")
                }
                .settingsEnabled(settings.systemStatsMenuBarVisible)

                Picker(selection: $settings.systemStatsDisplayStyle) {
                    ForEach(SystemStatsDisplayStyle.allCases) { style in
                        Text(verbatim: style.title).tag(style)
                    }
                } label: {
                    SettingsRowTitle(.systemStatsDisplay, "Menu bar style")
                    Text("Default style used by sensors unless overridden below.")
                }
                .settingsEnabled(settings.systemStatsMenuBarVisible)

                Picker(selection: $settings.systemStatsUpdateInterval) {
                    ForEach(SystemStatsUpdateInterval.allCases) { interval in
                        Text(verbatim: interval.title).tag(interval)
                    }
                } label: {
                    SettingsRowTitle(.systemStatsDisplay, "Update interval")
                    Text("Longer intervals reduce background wake-ups and battery use.")
                }
            } header: {
                SettingsSectionHeader(.systemStatsDisplay)
            }
            .settingsEnabled(settings.systemStatsEnabled)

            Section {
                ForEach(Array(sensors.enumerated()), id: \.element.id) { index, sensor in
                    sensorRow(sensor: sensor, index: index, total: sensors.count)
                }
            } header: {
                SettingsSectionHeader(.systemStatsSensors)
            } footer: {
                Text(
                    """
                    Only enabled sensors are sampled. Per-core load, disk volumes, and top \
                    processes pause whenever the stats panel is closed.
                    """)
            }
            .settingsEnabled(settings.systemStatsEnabled)

            FeatureCommandsSection(owner: .systemStats, anchor: .systemStatsCommands)
                .settingsEnabled(settings.systemStatsEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.systemStats)
    }

    private func sensorRow(sensor: SystemStatsSensorConfig, index: Int, total: Int) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            SymbolImage(name: sensor.module.sfSymbol, size: 14, monochrome: true)
                .foregroundStyle(.secondary)
                .frame(width: 18)

            Toggle(isOn: enabledBinding(for: sensor.module)) {
                Text(verbatim: sensor.module.title)
            }
            .toggleStyle(.checkbox)

            Spacer(minLength: Theme.Spacing.sm)

            Picker(selection: styleBinding(for: sensor.module)) {
                Text("Default").tag(SystemStatsDisplayStyle?.none)
                Divider()
                ForEach(SystemStatsDisplayStyle.allCases) { style in
                    Text(verbatim: style.title).tag(SystemStatsDisplayStyle?.some(style))
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .frame(width: 108)
            .disabled(!sensor.isEnabled)

            HStack(spacing: 2) {
                Button {
                    settings.systemStatsSensors = SystemStatsConfiguration.move(
                        settings.systemStatsSensors, module: sensor.module, offset: -1)
                } label: {
                    SymbolImage(name: "chevron.up", size: 11, monochrome: true)
                }
                .buttonStyle(.borderless)
                .disabled(index == 0)
                .help("Move up")
                .accessibilityLabel(String(localized: "Move up"))

                Button {
                    settings.systemStatsSensors = SystemStatsConfiguration.move(
                        settings.systemStatsSensors, module: sensor.module, offset: 1)
                } label: {
                    SymbolImage(name: "chevron.down", size: 11, monochrome: true)
                }
                .buttonStyle(.borderless)
                .disabled(index == total - 1)
                .help("Move down")
                .accessibilityLabel(String(localized: "Move down"))
            }
        }
    }

    private func enabledBinding(for module: SystemStatsModule) -> Binding<Bool> {
        Binding(
            get: {
                SystemStatsConfiguration.sanitize(settings.systemStatsSensors)
                    .first(where: { $0.module == module })?.isEnabled ?? false
            },
            set: { newValue in
                var list = SystemStatsConfiguration.sanitize(settings.systemStatsSensors)
                if let index = list.firstIndex(where: { $0.module == module }) {
                    list[index].isEnabled = newValue
                }
                settings.systemStatsSensors = list
            })
    }

    private func styleBinding(for module: SystemStatsModule) -> Binding<SystemStatsDisplayStyle?> {
        Binding(
            get: {
                SystemStatsConfiguration.sanitize(settings.systemStatsSensors)
                    .first(where: { $0.module == module })?.style
            },
            set: { newStyle in
                var list = SystemStatsConfiguration.sanitize(settings.systemStatsSensors)
                if let index = list.firstIndex(where: { $0.module == module }) {
                    list[index].style = newStyle
                }
                settings.systemStatsSensors = list
            })
    }
}
