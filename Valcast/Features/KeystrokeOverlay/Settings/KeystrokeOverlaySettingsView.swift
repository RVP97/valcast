import Combine
import SwiftUI

struct KeystrokeOverlaySettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp

    @State private var hasAccessibility = Permissions.isAccessibilityTrusted()
    @State private var hasInputMonitoring = Permissions.hasInputMonitoring()
    private let permissionTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    private var hasInputPermission: Bool {
        hasAccessibility || hasInputMonitoring
    }

    private var isCasting: Bool {
        mainApp.status.keystrokeOverlayCasting
    }

    private var isPositionUnlocked: Bool {
        mainApp.status.keystrokeOverlayPositionUnlocked
    }

    var body: some View {
        @Bindable var settings = settings

        Form {
            Section {
                Toggle(isOn: $settings.keystrokeOverlayEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .keystrokeOverlayKeystrokeOverlay,
                        title: "Enable Keystroke Overlay",
                        subtitle: """
                            Display live keystrokes, shortcuts, and mouse clicks on screen for \
                            demos, tutorials, and recordings.
                            """)
                }
            }
            .settingsAnchor(.keystrokeOverlayKeystrokeOverlay)

            if settings.keystrokeOverlayEnabled, !hasInputPermission {
                permissionBanner
            }

            Section {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.sm) {
                        Button("Preview") {
                            mainApp.send(.previewKeystrokeOverlay)
                        }
                        .disabled(!settings.keystrokeOverlayEnabled)

                        Button(isCasting ? "Stop Casting" : "Start Casting") {
                            mainApp.send(.toggleKeystrokeOverlayCasting)
                        }
                        .buttonStyle(.borderedProminent)
                        .tint(isCasting ? .red : .accentColor)
                        .disabled(!settings.keystrokeOverlayEnabled || !hasInputPermission)
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.md) {
                        Circle()
                            .fill(isCasting ? Color.green : Color.secondary.opacity(0.4))
                            .frame(width: 8, height: 8)
                            .accessibilityHidden(true)
                        VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                            Text(isCasting ? "Casting Active" : "Standby")
                            Text(
                                isCasting
                                    ? "Keystrokes are shown live until you stop casting."
                                    : "No keystrokes are captured while on standby."
                            )
                            .foregroundStyle(.secondary)
                        }
                    }
                }

                Toggle(isOn: $settings.keystrokeOverlayShowMenuBarIcon) {
                    SettingsRowTitle(.keystrokeOverlayCapture, "Show in menu bar")
                    Text("Adds a status icon to toggle casting and switch capture modes.")
                }

                Picker(selection: $settings.keystrokeOverlayCaptureMode) {
                    ForEach(KeystrokeCaptureMode.allCases) { mode in
                        Text(verbatim: mode.title).tag(mode)
                    }
                } label: {
                    SettingsRowTitle(.keystrokeOverlayCapture, "Capture mode")
                    Text("Shortcuts Only hides typed prose and shows only chords and special keys.")
                }

                Toggle(isOn: $settings.keystrokeOverlayShowMouseClicks) {
                    SettingsRowTitle(.keystrokeOverlayCapture, "Show mouse clicks")
                    Text("Draw a subtle click ring around the cursor and show modifier or right-click badges.")
                }
            } header: {
                SettingsSectionHeader(.keystrokeOverlayCapture)
            } footer: {
                Text(
                    """
                    Secure Input fields (passwords, passkeys, Keychain prompts, and terminal sudo) \
                    are suppressed automatically on every key event.
                    """)
            }
            .settingsEnabled(settings.keystrokeOverlayEnabled)

            Section {
                DisabledApplicationsList(bundleIDs: $settings.keystrokeOverlayExcludedBundleIDs)

                if settings.keystrokeOverlayExcludedBundleIDs
                    != KeystrokeExclusionPolicy.defaultExcludedBundleIDs
                {
                    Button("Restore Default Password Managers") {
                        settings.keystrokeOverlayExcludedBundleIDs =
                            KeystrokeExclusionPolicy.defaultExcludedBundleIDs
                    }
                }
            } header: {
                SettingsSectionHeader(.keystrokeOverlayExcludedApps)
            } footer: {
                Text("Keystrokes and mouse clicks are never displayed while an excluded app is frontmost.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .settingsEnabled(settings.keystrokeOverlayEnabled)

            Section {
                KeystrokeOverlayThemePreview(
                    theme: settings.keystrokeOverlayTheme,
                    size: settings.keystrokeOverlaySize,
                    opacity: settings.keystrokeOverlayOpacity)

                Picker(selection: $settings.keystrokeOverlayTheme) {
                    ForEach(KeystrokeOverlayTheme.allCases) { theme in
                        Text(verbatim: theme.title).tag(theme)
                    }
                } label: {
                    SettingsRowTitle(.keystrokeOverlayAppearance, "Style")
                }

                Picker(selection: $settings.keystrokeOverlaySize) {
                    ForEach(KeystrokeOverlaySize.allCases) { size in
                        Text(verbatim: size.title).tag(size)
                    }
                } label: {
                    SettingsRowTitle(.keystrokeOverlayAppearance, "Size")
                }

                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        Slider(
                            value: $settings.keystrokeOverlayOpacity,
                            in: KeystrokeOverlayConfig.opacityRange,
                            step: 0.05)
                            .frame(width: 150)
                        Text(verbatim: "\(Int(round(settings.keystrokeOverlayOpacity * 100)))%")
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                } label: {
                    SettingsRowTitle(.keystrokeOverlayAppearance, "Opacity")
                }

                LabeledContent {
                    HStack(spacing: Theme.Spacing.md) {
                        Slider(
                            value: $settings.keystrokeOverlayLingerDuration,
                            in: KeystrokeOverlayConfig.lingerRange,
                            step: 0.2)
                            .frame(width: 150)
                        Text(verbatim: String(format: "%.1fs", settings.keystrokeOverlayLingerDuration))
                            .monospacedDigit()
                            .foregroundStyle(.secondary)
                            .frame(width: 40, alignment: .trailing)
                    }
                } label: {
                    SettingsRowTitle(.keystrokeOverlayAppearance, "Linger duration")
                }

                Picker(selection: $settings.keystrokeOverlayMaxLines) {
                    ForEach(KeystrokeOverlayConfig.maxLinesRange, id: \.self) { count in
                        Text(verbatim: "\(count)").tag(count)
                    }
                } label: {
                    SettingsRowTitle(.keystrokeOverlayAppearance, "Max lines")
                    Text("Maximum stacked keystroke rows visible at once.")
                }
            } header: {
                SettingsSectionHeader(.keystrokeOverlayAppearance)
            }
            .settingsEnabled(settings.keystrokeOverlayEnabled)

            Section {
                Picker(selection: $settings.keystrokeOverlayDisplayTarget) {
                    ForEach(KeystrokeOverlayDisplayTarget.allCases) { target in
                        Text(verbatim: target.title).tag(target)
                    }
                } label: {
                    SettingsRowTitle(.keystrokeOverlayPosition, "Display")
                }

                Picker(
                    selection: Binding(
                        get: { settings.keystrokeOverlayAnchor },
                        set: { newAnchor in
                            settings.keystrokeOverlayAnchor = newAnchor
                            settings.keystrokeOverlayCustomOrigin = nil
                        })
                ) {
                    ForEach(KeystrokeOverlayAnchor.allCases) { anchor in
                        Text(verbatim: anchor.title).tag(anchor)
                    }
                } label: {
                    SettingsRowTitle(.keystrokeOverlayPosition, "Screen anchor")
                    if settings.keystrokeOverlayCustomOrigin != nil {
                        Text("Using a custom dragged position; picking an anchor resets it.")
                    }
                }

                Toggle(
                    isOn: Binding(
                        get: { isPositionUnlocked },
                        set: { mainApp.send(.setKeystrokeOverlayPositionUnlocked($0)) })
                ) {
                    SettingsRowTitle(.keystrokeOverlayPosition, "Unlock to drag on screen")
                    Text("Temporarily makes the overlay draggable so you can place it anywhere.")
                }

                if settings.keystrokeOverlayCustomOrigin != nil {
                    LabeledContent {
                        Button("Reset Position") {
                            mainApp.send(.resetKeystrokeOverlayCustomPosition)
                        }
                    } label: {
                        Text("Custom position saved")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                SettingsSectionHeader(.keystrokeOverlayPosition)
            }
            .settingsEnabled(settings.keystrokeOverlayEnabled)

            FeatureCommandsSection(owner: .keystrokeOverlay, anchor: .keystrokeOverlayCommands)
                .settingsEnabled(settings.keystrokeOverlayEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.keystrokeOverlay)
        .onReceive(permissionTimer) { _ in
            hasAccessibility = Permissions.isAccessibilityTrusted()
            hasInputMonitoring = Permissions.hasInputMonitoring()
        }
        .onDisappear {
            if settings.keystrokeOverlayEnabled {
                mainApp.send(.setKeystrokeOverlayPositionUnlocked(false))
            }
        }
    }

    private var permissionBanner: some View {
        Section {
            LabeledContent {
                HStack(spacing: Theme.Spacing.sm) {
                    Button("Accessibility…") {
                        Permissions.openAccessibilitySettings()
                    }
                    Button("Input Monitoring…") {
                        KeystrokeOverlayCoordinator.openInputMonitoringSettings()
                    }
                }
            } label: {
                HStack(alignment: .center, spacing: Theme.Spacing.lg) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                        .frame(width: SettingsListMetrics.iconSize)
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        Text("Keystroke Overlay needs Accessibility or Input Monitoring access")
                            .foregroundStyle(.orange)
                        Text("Grant either permission in System Settings to display live keystrokes.")
                            .foregroundStyle(.secondary)
                    }
                }
            }
        }
    }
}
