import Combine
import SwiftUI

struct BrowserSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var hasFullDiskAccess = Permissions.hasFullDiskAccess()
    /// Nothing announces a grant made in System Settings, so the pane asks while it is open.
    private let refreshTimer = Timer.publish(every: 1, on: .main, in: .common).autoconnect()

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.browserEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .browserBrowser, title: "Enable Browser search",
                        subtitle: "Search open tabs, bookmarks and history of your browsers.")
                }
                Toggle(isOn: $settings.browserTabsShowInLauncher) {
                    Text("Show open tabs in launcher")
                    Text("Each time the launcher opens, it asks running browsers for their tabs.")
                }
                .settingsEnabled(settings.browserEnabled)
            }
            .settingsAnchor(.browserBrowser)

            FeatureCommandsSection(owner: .browser, anchor: .browserCommands)
                .settingsEnabled(settings.browserEnabled)

            Section {
                ForEach(BrowserApp.allCases) { browser in
                    Toggle(isOn: included(browser)) {
                        Text(verbatim: browser.name)
                    }
                }
            } header: {
                SettingsSectionHeader(.browserBrowsers)
            } footer: {
                Text(
                    """
                    Open tabs are read only from browsers that are already running, never by \
                    launching one. Orion is searched for open tabs only.
                    """
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
            .settingsEnabled(settings.browserEnabled)

            Section {
                LabeledContent {
                    Button("Open Privacy Settings…") { Permissions.openAutomationSettings() }
                        .help("Opens Privacy & Security › Automation.")
                } label: {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        SettingsRowTitle(.browserPermissions, "Automation")
                        Text("macOS asks once per browser, the first time its tabs are searched.")
                            .foregroundStyle(.secondary)
                    }
                }
                LabeledContent {
                    HStack(spacing: Theme.Spacing.lg) {
                        HStack(spacing: Theme.Spacing.xs) {
                            Image(
                                systemName: hasFullDiskAccess
                                    ? "checkmark.circle.fill" : "exclamationmark.triangle.fill"
                            )
                            .accessibilityHidden(true)
                            Text(hasFullDiskAccess ? "Granted" : "Required")
                        }
                        .foregroundStyle(hasFullDiskAccess ? Color.green : Color.orange)
                        Button("Open Privacy Settings…") { Permissions.openFullDiskAccessSettings() }
                            .help("Opens Privacy & Security › Full Disk Access.")
                    }
                } label: {
                    VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                        SettingsRowTitle(.browserPermissions, "Full Disk Access")
                        Text("Needed only for Safari’s bookmarks and history.")
                            .foregroundStyle(.secondary)
                    }
                }
            } header: {
                SettingsSectionHeader(.browserPermissions)
            }
            .settingsEnabled(settings.browserEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.browser)
        .onReceive(refreshTimer) { _ in
            let granted = Permissions.hasFullDiskAccess()
            if granted != hasFullDiskAccess { hasFullDiskAccess = granted }
        }
    }

    private func included(_ browser: BrowserApp) -> Binding<Bool> {
        Binding(
            get: { BrowserApp.decode(settings.browserApps).contains(browser) },
            set: { on in
                var chosen = Set(BrowserApp.decode(settings.browserApps))
                if on { chosen.insert(browser) } else { chosen.remove(browser) }
                settings.browserApps = BrowserApp.allCases.filter(chosen.contains).map(\.rawValue)
            })
    }
}
