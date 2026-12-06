import SwiftUI

/// Settings › Notch › AI Agents: the switch, and one-click hooks for each agent's own config.
struct AIAgentsSettingsSection: View {
    @Environment(AppSettings.self) private var settings

    @State private var statuses: [AgentKind: AgentHookInstallStatus] = [:]
    @State private var pending: AgentHookConfigService.Preview?
    @State private var failure: String?

    var body: some View {
        Section {
            Toggle(isOn: Bindable(settings).notchAIAgentsEnabled) {
                SettingsRowTitle(.notchAgents, "Show AI agents")
                Text("Answer Claude Code permission prompts and follow agent sessions in the notch.")
            }

            ForEach(AgentKind.allCases, id: \.self) { agent in
                hookRow(agent)
            }
        } header: {
            SettingsSectionHeader(.notchAgents)
        } footer: {
            Text(
                """
                A prompt you leave unanswered goes back to the terminal after 40 seconds; Valcast \
                never allows anything on its own. Codex reports only finished turns. Sessions in T3 \
                Code use the same hooks; T3 Code keeps its own approvals, so the notch only follows them.
                """
            )
            .font(.caption)
            .foregroundStyle(.secondary)
        }
        .onAppear(perform: refresh)
        .confirmationDialog(
            pending.map(dialogTitle) ?? "", isPresented: isConfirming, titleVisibility: .visible,
            presenting: pending
        ) { preview in
            Button(preview.isInstall ? "Install" : "Remove", role: preview.isInstall ? nil : .destructive) {
                apply(preview)
            }
            Button("Cancel", role: .cancel) {}
        } message: { preview in
            Text(dialogMessage(preview))
        }
        .alert(
            "Couldn't change the hooks", isPresented: isFailing, presenting: failure
        ) { _ in
            Button("OK", role: .cancel) {}
        } message: { message in
            Text(verbatim: message)
        }
    }

    private func hookRow(_ agent: AgentKind) -> some View {
        let status = statuses[agent] ?? .notInstalled
        return LabeledContent {
            HStack(spacing: Theme.Spacing.xs) {
                if status == .installed || status == .outdated {
                    Button("Remove") { review(agent, install: false) }
                }
                if status != .installed {
                    Button(status == .outdated ? "Repair" : "Install") { review(agent, install: true) }
                        .disabled(status == .conflict || status == .unreadable)
                }
            }
        } label: {
            switch agent {
            case .claude: SettingsRowTitle(.notchAgents, "Claude Code hooks")
            case .codex: SettingsRowTitle(.notchAgents, "Codex notifications")
            }
            Text(verbatim: statusLine(status, agent: agent))
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private func statusLine(_ status: AgentHookInstallStatus, agent: AgentKind) -> String {
        let path = AgentHookConfigService.displayPath(for: agent)
        return switch status {
        case .installed: String(localized: "Installed in \(path)")
        case .outdated: String(localized: "Points at another copy of Valcast")
        case .notInstalled: String(localized: "Not installed")
        case .conflict: String(localized: "Another notify program is set in \(path)")
        case .unreadable: String(localized: "Valcast can't read \(path)")
        }
    }

    private var isConfirming: Binding<Bool> {
        Binding(get: { pending != nil }, set: { if !$0 { pending = nil } })
    }

    private var isFailing: Binding<Bool> {
        Binding(get: { failure != nil }, set: { if !$0 { failure = nil } })
    }

    private func dialogTitle(_ preview: AgentHookConfigService.Preview) -> String {
        let name = preview.agent.displayName
        return preview.isInstall
            ? String(localized: "Install Valcast's hooks for \(name)?")
            : String(localized: "Remove Valcast's hooks from \(name)?")
    }

    private func dialogMessage(_ preview: AgentHookConfigService.Preview) -> String {
        let changes = preview.changes.formatted(.list(type: .and))
        if preview.agent == .codex {
            return preview.isInstall
                ? String(localized: "Adds this line to \(preview.path): \(changes)")
                : String(localized: "Removes Valcast's notify line from \(preview.path).")
        }
        return preview.isInstall
            ? String(localized: """
                Adds Valcast's hook to \(changes) in \(preview.path). Other hooks and settings stay \
                as they are.
                """)
            : String(localized: """
                Removes Valcast's hook from \(changes) in \(preview.path). Other hooks and settings \
                stay as they are.
                """)
    }

    private func review(_ agent: AgentKind, install: Bool) {
        do {
            let preview = try AgentHookConfigService.preview(agent, install: install)
            if preview.changes.isEmpty {
                refresh()
            } else {
                pending = preview
            }
        } catch {
            failure = error.localizedDescription
        }
    }

    private func apply(_ preview: AgentHookConfigService.Preview) {
        do {
            statuses[preview.agent] = try AgentHookConfigService.apply(
                preview.agent, install: preview.isInstall)
        } catch {
            failure = error.localizedDescription
        }
    }

    private func refresh() {
        for agent in AgentKind.allCases {
            statuses[agent] = AgentHookConfigService.status(of: agent)
        }
    }
}
