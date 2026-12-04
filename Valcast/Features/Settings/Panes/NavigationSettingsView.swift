import SwiftUI

/// Moving somewhere — a window, a menu item — rather than changing something. Two features,
/// one switch, so the pane lives here rather than inside either of them.
struct NavigationSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var hasScreenRecording = Permissions.hasScreenRecording()

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.navigationEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .navigationNavigation, title: "Enable navigation",
                        subtitle: "Switch windows and search menu bar items.")
                }
            }
            .settingsAnchor(.navigationNavigation)

            // No "show in launcher" switch: the per-command checkboxes below already are one.
            FeatureCommandsSection(
                owner: .navigation, anchor: .navigationCommands,
                excluding: [.searchMenuItems]
            )
            .settingsEnabled(settings.navigationEnabled)

            Section {
                Picker(selection: $settings.windowSwitcherStyle) {
                    ForEach(WindowSwitcherStyle.allCases) { style in
                        Text(style.title).tag(style)
                    }
                } label: {
                    SettingsRowTitle(.navigationSwitcher, "Switcher style")
                    Text("Hold the shortcut’s modifiers to keep it open; let go to switch.")
                }

                if settings.windowSwitcherStyle == .overlay, !hasScreenRecording {
                    screenRecordingRow
                }
            } header: {
                SettingsSectionHeader(.navigationSwitcher)
            }
            .settingsEnabled(settings.navigationEnabled)

            // The menu-search command sits with the two settings that only it reads.
            Section {
                if let entry = CommandCatalog.entry(for: .searchMenuItems) {
                    FeatureCommandRow(entry: entry)
                }

                Toggle(isOn: $settings.menuSearchShowsAppleMenu) {
                    SettingsRowTitle(.navigationMenuSearch, "Show Apple menu items")
                }

                SettingsRow(
                    title: "Excluded Applications",
                    subtitle: String(localized: "Their menus are never searched."),
                    anchor: .navigationMenuSearch
                ) {
                    EmptyView()
                }

                DisabledApplicationsList(bundleIDs: $settings.menuSearchDisabledApps)
            } header: {
                SettingsSectionHeader(.navigationMenuSearch)
            }
            .settingsEnabled(settings.navigationEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.navigation)
        .task {
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                hasScreenRecording = Permissions.hasScreenRecording()
            }
        }
    }

    private var screenRecordingRow: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.lg) {
            Image(systemName: "rectangle.dashed.badge.record")
                .foregroundStyle(.secondary)
                .frame(width: SettingsListMetrics.iconSize)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Window previews need Screen Recording")
                Text("Without it the switcher shows app icons instead.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer(minLength: Theme.Spacing.lg)
            Button("Open System Settings") {
                Permissions.requestScreenRecording()
                Permissions.openScreenRecordingSettings()
            }
        }
    }
}
