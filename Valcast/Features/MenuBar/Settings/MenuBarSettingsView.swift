import AppKit
import SwiftUI

struct MenuBarSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp
    @State private var hasScreenRecording = Permissions.hasScreenRecording()
    @State private var spacing = MenuBarSpacingStore.load()

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.menuBarEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .menuBarMenuBar,
                        title: "Enable Menu Bar Manager",
                        subtitle: "Hide, organize, and search menu bar icons with native dividers.")
                }

                VStack(alignment: .leading, spacing: 8) {
                    SettingsRowTitle(.menuBarMenuBar, "Arranging icons")
                    HStack(spacing: 6) {
                        Text("Hidden icons")
                            .font(.caption.weight(.medium))
                            .foregroundStyle(.secondary)
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(.quaternary))
                        Text("|")
                            .font(.caption.weight(.bold).monospaced())
                            .foregroundStyle(Color.accentColor)
                        Text("Visible icons")
                            .font(.caption.weight(.medium))
                            .padding(.horizontal, 8)
                            .padding(.vertical, 4)
                            .background(RoundedRectangle(cornerRadius: 6).fill(Color.accentColor.opacity(0.14)))
                        Image(systemName: settings.menuBarToggleIcon.symbolName(isExpanded: false))
                            .font(.caption.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                    }
                    Text(
                        """
                        Click the toggle icon in your menu bar to reveal the divider, then hold ⌘ and drag any icon left of | to hide it.
                        """
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                .settingsEnabled(settings.menuBarEnabled)

                LabeledContent {
                    Button("Reset Positions") {
                        mainApp.send(.resetMenuBarDividers)
                    }
                    .help("Restores the toggle and dividers to their default order.")
                } label: {
                    SettingsRowTitle(.menuBarMenuBar, "Reset divider positions")
                    Text("Put the toggle and dividers back in order if you dragged them past each other.")
                        .foregroundStyle(.secondary)
                }
                .settingsEnabled(settings.menuBarEnabled)
            }
            .settingsAnchor(.menuBarMenuBar)

            Section {
                Picker(selection: $settings.menuBarDisplayMode) {
                    ForEach(MenuBarDisplayMode.allCases, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    SettingsRowTitle(.menuBarDisplay, "Show hidden items")
                    Text(
                        "Menu Bar Panel shows hidden icons in a floating bar below the menu bar, avoiding the camera notch."
                    )
                    .foregroundStyle(.secondary)
                }

                if settings.menuBarEnabled, settings.menuBarDisplayMode == .panel, !hasScreenRecording
                {
                    screenRecordingRow
                }

                Toggle(isOn: $settings.menuBarAlwaysHiddenEnabled) {
                    SettingsRowTitle(.menuBarDisplay, "Always-hidden section")
                    Text("Adds a second divider for items revealed only on Option-click or command.")
                        .foregroundStyle(.secondary)
                }

                Picker(selection: $settings.menuBarToggleIcon) {
                    ForEach(MenuBarToggleIcon.allCases, id: \.self) { icon in
                        Label(icon.title, systemImage: icon.symbolName(isExpanded: false))
                            .tag(icon)
                    }
                } label: {
                    SettingsRowTitle(.menuBarDisplay, "Toggle icon")
                }
            } header: {
                SettingsSectionHeader(.menuBarDisplay)
            }
            .settingsEnabled(settings.menuBarEnabled)

            Section {
                Toggle(isOn: $settings.menuBarShowOnHover) {
                    SettingsRowTitle(.menuBarTriggers, "Show on hover")
                    Text("Reveal hidden icons after resting the pointer in the menu bar.")
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $settings.menuBarShowOnClick) {
                    SettingsRowTitle(.menuBarTriggers, "Show on clicking empty space")
                    Text("Reveal hidden icons when clicking blank space in the menu bar.")
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $settings.menuBarShowOnScroll) {
                    SettingsRowTitle(.menuBarTriggers, "Show on scrolling")
                    Text("Scroll or swipe over the menu bar to toggle hidden icons.")
                        .foregroundStyle(.secondary)
                }

                Toggle(isOn: $settings.menuBarAutoRehide) {
                    SettingsRowTitle(.menuBarTriggers, "Automatically rehide")
                    Text("Pauses while the pointer is in the menu bar or a menu is open.")
                        .foregroundStyle(.secondary)
                }

                Picker(selection: $settings.menuBarRehideDelay) {
                    ForEach(MenuBarRehideDelay.allCases, id: \.self) { delay in
                        Text(delay.title).tag(delay)
                    }
                } label: {
                    SettingsRowTitle(.menuBarTriggers, "Rehide after")
                }
                .settingsEnabled(settings.menuBarAutoRehide)
            } header: {
                SettingsSectionHeader(.menuBarTriggers)
            }
            .settingsEnabled(settings.menuBarEnabled)

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        Slider(
                            value: spacingBinding,
                            in: Double(MenuBarSpacing.range.lowerBound)...Double(
                                MenuBarSpacing.range.upperBound),
                            step: 1
                        )
                        .frame(width: 140)
                        Text(spacingLabel(spacing.spacing))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                } label: {
                    SettingsRowTitle(.menuBarSpacing, "Item spacing")
                    Text("Horizontal gap between menu bar icons.")
                        .foregroundStyle(.secondary)
                }

                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        Slider(
                            value: paddingBinding,
                            in: Double(MenuBarSpacing.range.lowerBound)...Double(
                                MenuBarSpacing.range.upperBound),
                            step: 1
                        )
                        .frame(width: 140)
                        Text(spacingLabel(spacing.selectionPadding))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 56, alignment: .trailing)
                    }
                } label: {
                    SettingsRowTitle(.menuBarSpacing, "Selection padding")
                    Text("Horizontal padding around a clicked icon highlight.")
                        .foregroundStyle(.secondary)
                }

                HStack {
                    Spacer()
                    Button("Reset to System Defaults") {
                        MenuBarSpacingStore.reset()
                        spacing = MenuBarSpacingStore.load()
                    }
                    .disabled(!spacing.isCustomized)
                }
            } header: {
                SettingsSectionHeader(.menuBarSpacing)
            } footer: {
                Text(
                    """
                    Applies macOS NSStatusItemSpacing and NSStatusItemSelectionPadding preferences. \
                    Menu bar apps and Control Center must relaunch, or you can log out and back in, \
                    for changes to take effect.
                    """
                )
            }

            FeatureCommandsSection(owner: .menuBar, anchor: .menuBarCommands)
                .settingsEnabled(settings.menuBarEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.menuBar)
        .task {
            for await _ in NotificationCenter.default.notifications(
                named: NSApplication.didBecomeActiveNotification)
            {
                hasScreenRecording = Permissions.hasScreenRecording()
                spacing = MenuBarSpacingStore.load()
            }
        }
    }

    private var spacingBinding: Binding<Double> {
        Binding(
            get: { Double(spacing.effectiveSpacing) },
            set: { newValue in
                spacing.spacing = MenuBarSpacing.clamped(Int(newValue.rounded()))
                MenuBarSpacingStore.save(spacing)
            })
    }

    private var paddingBinding: Binding<Double> {
        Binding(
            get: { Double(spacing.effectiveSelectionPadding) },
            set: { newValue in
                spacing.selectionPadding = MenuBarSpacing.clamped(Int(newValue.rounded()))
                MenuBarSpacingStore.save(spacing)
            })
    }

    private func spacingLabel(_ value: Int?) -> String {
        guard let value else { return String(localized: "Default") }
        return String(localized: "\(value) pt")
    }

    private var screenRecordingRow: some View {
        HStack(alignment: .center, spacing: Theme.Spacing.lg) {
            Image(systemName: "exclamationmark.triangle.fill")
                .foregroundStyle(.orange)
                .frame(width: SettingsListMetrics.iconSize)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Screen Recording access required for Menu Bar Panel")
                    .foregroundStyle(.orange)
                Text("Without it, hidden icons expand directly in the menu bar instead.")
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
