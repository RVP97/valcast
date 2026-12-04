import SwiftUI

struct OnePasswordSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @State private var cliVersion: String?
    @State private var isAppInstalled = false
    @State private var accounts: [OnePasswordAccount] = []
    @State private var testStatus: String?
    @State private var isTesting = false

    var body: some View {
        @Bindable var settings = settings
        Form {
            Section {
                Toggle(isOn: $settings.onePasswordEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .onePasswordGeneral,
                        title: "Enable 1Password",
                        subtitle: """
                            Search vaults via the official 1Password CLI and Touch ID. \
                            Secrets never touch disk or Clipboard History.
                            """
                    )
                }
            }
            .settingsAnchor(.onePasswordGeneral)

            Section {
                SettingsRow(
                    title: String(localized: "1Password CLI"),
                    subtitle: cliStatusSubtitle
                ) {
                    if isTesting {
                        ProgressView().controlSize(.small)
                    } else {
                        Button("Test Connection") { testConnection() }
                            .disabled(!settings.onePasswordEnabled)
                    }
                }

                if let testStatus {
                    Text(verbatim: testStatus)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }

                if !accounts.isEmpty {
                    SettingsRow(
                        title: String(localized: "Connected Accounts"),
                        subtitle: accounts.map(\.displayLabel).joined(separator: ", ")
                    ) {
                        EmptyView()
                    }
                }

                TextField(
                    "Custom `op` CLI Path (optional)",
                    text: Binding(
                        get: { settings.onePasswordCLIPath ?? "" },
                        set: { value in
                            let trimmed = value.trimmingCharacters(in: .whitespacesAndNewlines)
                            settings.onePasswordCLIPath = trimmed.isEmpty ? nil : trimmed
                        }
                    )
                )
                .settingsEnabled(settings.onePasswordEnabled)
            } header: {
                SettingsSectionHeader(.onePasswordConnection)
            } footer: {
                Text(
                    "Requires 1Password 8 with “Integrate with 1Password CLI” enabled under 1Password ▸ Settings ▸ Developer."
                )
            }

            Section {
                Picker(selection: $settings.onePasswordDefaultAction) {
                    ForEach(OnePasswordDefaultAction.allCases) { action in
                        Text(action.title).tag(action)
                    }
                } label: {
                    SettingsRowTitle(.onePasswordBehavior, "Default Action")
                    Text("Action performed when pressing Return on an item.")
                }
                .settingsEnabled(settings.onePasswordEnabled)

                Picker(selection: $settings.onePasswordClipboardClearDelay) {
                    ForEach(OnePasswordClipboardClearDelay.allCases) { delay in
                        Text(delay.title).tag(delay)
                    }
                } label: {
                    SettingsRowTitle(.onePasswordBehavior, "Auto-Clear Copied Secrets")
                    Text("Automatically clears concealed passwords and one-time codes from the clipboard.")
                }
                .settingsEnabled(settings.onePasswordEnabled)
            } header: {
                SettingsSectionHeader(.onePasswordBehavior)
            }

            FeatureCommandsSection(owner: .onePassword, anchor: .onePasswordCommands)
                .settingsEnabled(settings.onePasswordEnabled)
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.onePassword)
        .task {
            probe()
        }
    }

    private var cliStatusSubtitle: String {
        if let cliVersion {
            let appNote = isAppInstalled
                ? String(localized: "1Password app detected")
                : String(localized: "1Password app not found")
            return String(localized: "op \(cliVersion) · \(appNote)")
        }
        return String(localized: "Not found. Install with `brew install 1password-cli`.")
    }

    private func probe() {
        isAppInstalled = OnePasswordClient.isDesktopAppInstalled
        guard let executable = OnePasswordClient.locateExecutable(customPath: settings.onePasswordCLIPath) else {
            cliVersion = nil
            accounts = []
            return
        }
        Task {
            cliVersion = await OnePasswordClient.cliVersion(executable: executable)
            accounts = (try? await OnePasswordClient.listAccounts(executable: executable)) ?? []
        }
    }

    private func testConnection() {
        isTesting = true
        testStatus = nil
        guard let executable = OnePasswordClient.locateExecutable(customPath: settings.onePasswordCLIPath) else {
            isTesting = false
            testStatus = OnePasswordClient.Failure.cliNotFound.localizedDescription
            return
        }
        Task {
            defer { isTesting = false }
            cliVersion = await OnePasswordClient.cliVersion(executable: executable)
            do {
                let accs = try await OnePasswordClient.listAccounts(executable: executable)
                accounts = accs
                let items = try await OnePasswordClient.listItems(
                    executable: executable, account: accs.count == 1 ? accs[0].accountUUID : nil)
                testStatus = String(localized: "Connected — \(items.count) items accessible via Touch ID.")
            } catch {
                testStatus = error.localizedDescription
            }
        }
    }
}
