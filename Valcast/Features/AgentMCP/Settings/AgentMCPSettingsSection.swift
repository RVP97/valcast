import AppKit
import SwiftUI

struct AgentMCPSettingsSection: View {
    @Environment(AppCore.self) private var core
    @Environment(AppSettings.self) private var settings
    @Environment(MainAppLink.self) private var mainApp

    @State private var copiedLabel: String?

    private var status: MainAppStatus.AgentMCP { mainApp.status.agentMCP }
    private var executablePath: String {
        Bundle.main.executableURL?.path ?? CommandLine.arguments[0]
    }
    private var socketPath: String { AppPaths.agentMCPSocket().path }
    private var tokenPath: String { AppPaths.agentMCPToken().path }

    var body: some View {
        Section {
            Toggle(isOn: Bindable(settings).agentMCPEnabled) {
                SettingsRowTitle(.generalAgentMCP, "Local Agent MCP Server")
                Text(
                    "Let local AI agents read and change every setting, feature, and store over MCP."
                )
            }

            if settings.agentMCPEnabled {
                LabeledContent {
                    HStack(spacing: Theme.Spacing.sm) {
                        Circle()
                            .fill(status.isSocketRunning ? Color.green : Color.secondary)
                            .frame(width: 8, height: 8)
                        Text(status.isSocketRunning ? "Running" : "Stopped")
                            .foregroundStyle(.secondary)
                    }
                } label: {
                    Text("Local Socket")
                    Text(socketPath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }

                LabeledContent {
                    HStack(spacing: Theme.Spacing.xs) {
                        Button("Claude Code") {
                            copy(
                                AgentMCPClientConfig.claudeCodeCLI(executablePath: executablePath),
                                label: "Claude Code")
                        }
                        Button("JSON") {
                            copy(
                                AgentMCPClientConfig.mcpServersJSON(executablePath: executablePath),
                                label: "JSON")
                        }
                        Button("Codex TOML") {
                            copy(
                                AgentMCPClientConfig.codexTOML(executablePath: executablePath),
                                label: "Codex TOML")
                        }
                        Button("CLI Alias") {
                            copy(
                                AgentMCPClientConfig.ctlAlias(executablePath: executablePath),
                                label: "CLI Alias")
                        }
                    }
                } label: {
                    Text("Copy Setup")
                    if let copiedLabel {
                        Text("Copied \(copiedLabel) configuration.")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    } else {
                        Text("Ready-to-paste client config using --role=mcp.")
                    }
                }

                Toggle(isOn: Bindable(settings).agentMCPHTTPEnabled) {
                    SettingsRowTitle(.generalAgentMCP, "HTTP Endpoint")
                    Text(
                        "Expose Streamable HTTP on 127.0.0.1 with bearer authentication."
                    )
                }

                if settings.agentMCPHTTPEnabled {
                    LabeledContent {
                        TextField(
                            "", value: Bindable(settings).agentMCPHTTPPort, format: .number.grouping(.never)
                        )
                        .frame(width: 78)
                        .multilineTextAlignment(.trailing)
                    } label: {
                        Text("Port")
                        Text(AgentMCPClientConfig.httpEndpointURL(port: settings.agentMCPHTTPPort))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }

                    LabeledContent {
                        HStack(spacing: Theme.Spacing.xs) {
                            Button("Copy Token") {
                                if let data = try? Data(contentsOf: AppPaths.agentMCPToken()),
                                    let token = String(bytes: data, encoding: .utf8)?
                                        .trimmingCharacters(in: .whitespacesAndNewlines),
                                    !token.isEmpty
                                {
                                    copy(token, label: "HTTP Token")
                                }
                            }
                            Button("Rotate") {
                                mainApp.send(.regenerateAgentMCPToken)
                            }
                        }
                    } label: {
                        Text("Bearer Token")
                        Text(tokenPath)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                }

                if let error = status.lastError {
                    Text(error)
                        .font(.caption)
                        .foregroundStyle(.red)
                }
            }
        } header: {
            SettingsSectionHeader(.generalAgentMCP)
        }
    }

    private func copy(_ text: String, label: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        copiedLabel = label
    }
}
