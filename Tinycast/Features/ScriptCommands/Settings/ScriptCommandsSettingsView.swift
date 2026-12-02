import SwiftUI

struct ScriptCommandsSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(AppIndex.self) private var appIndex
    @Environment(ScriptCommandCoordinator.self) private var coordinator
    @State private var query = ""
    @State private var createFailure: String?

    private var entries: [AppEntry] {
        guard !query.isEmpty else { return coordinator.entries }
        // Membership only: score order would move the row being edited out from under the caret.
        let matched = Set(appIndex.matches(query).map(\.id))
        return coordinator.entries.filter { matched.contains($0.id) }
    }

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.scriptCommandsEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .scriptCommandsScriptCommands,
                        title: "Enable Script Commands",
                        subtitle: "Run Raycast-compatible scripts from the launcher.")
                }
            }
            .settingsAnchor(.scriptCommandsScriptCommands)

            if settings.scriptCommandsEnabled {
                folders
                if !coordinator.issues.isEmpty { issues }
                scripts
                FeatureCommandsSection(owner: .scriptCommands, anchor: .scriptCommandsCommands)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.scriptCommands)
        .releasesFocusOnOutsideClick()
        // Scripts change on disk while Settings sits closed, so the pane reads them fresh.
        .task(id: settings.scriptCommandsEnabled) { coordinator.applyPresence() }
        .alert(
            "Couldn’t Create Script",
            isPresented: Binding(get: { createFailure != nil }, set: { if !$0 { createFailure = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(createFailure ?? "")
        }
    }

    private var folders: some View {
        Section {
            ForEach(settings.scriptCommandDirectories, id: \.self) { directory in
                HStack {
                    Label(directory, systemImage: "folder")
                        .lineLimit(1)
                        .truncationMode(.middle)
                    Spacer()
                    Button("Show in Finder", systemImage: "magnifyingglass") {
                        coordinator.revealDirectory(directory)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                    Button("Remove", systemImage: "minus.circle") {
                        coordinator.removeDirectory(directory)
                    }
                    .labelStyle(.iconOnly)
                    .buttonStyle(.borderless)
                }
            }
            HStack {
                Button("Add Folder…") { coordinator.chooseDirectory() }
                Button("Create Script Command") { createScript() }
                    .disabled(settings.scriptCommandDirectories.isEmpty)
            }
        } header: {
            SettingsSectionHeader(.scriptCommandsDirectories)
        } footer: {
            Text("Executable files with @raycast metadata become launcher commands.")
                .foregroundStyle(.secondary)
        }
    }

    private var issues: some View {
        Section("Not Loaded") {
            ForEach(coordinator.issues, id: \.self) { issue in
                VStack(alignment: .leading, spacing: 2) {
                    Text(issue.fileName)
                    Text(issue.message)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private var scripts: some View {
        Section {
            SettingsFilterField(prompt: "Search scripts…", query: $query)
            LauncherItemsList(
                entries: entries, query: query, isEnabled: true,
                emptyMessage: LocalizedStringResource(
                    "script-commands-empty", defaultValue: "No script commands found."))
        } header: {
            SettingsSectionHeader(.scriptCommandsScripts)
        }
    }

    private func createScript() {
        do {
            let url = try coordinator.writeTemplate()
            NSWorkspace.shared.activateFileViewerSelecting([url])
        } catch {
            createFailure = error.localizedDescription
        }
    }
}
