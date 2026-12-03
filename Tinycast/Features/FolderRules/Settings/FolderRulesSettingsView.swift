import AppKit
import SwiftUI

struct FolderRulesSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(FolderRulesStore.self) private var store
    @Environment(MainAppLink.self) private var mainApp

    @State private var selectedFolderID: UUID?
    @State private var editingRuleDraft: RuleEditTarget?
    @State private var previewTarget: FolderPreviewMode?
    @State private var confirmPermanentDelete = false
    @State private var folderError: String?

    private var selectedFolder: WatchedFolder? {
        if let id = selectedFolderID, let match = store.folder(id: id) {
            return match
        }
        return store.library.folders.first
    }

    var body: some View {
        @Bindable var settings = settings
        return Form {
            Section {
                Toggle(isOn: $settings.folderRulesEnabled) {
                    SettingsFeatureToggleLabel(
                        anchor: .folderRulesEnable,
                        title: "Enable Folder Rules",
                        subtitle: "Automatically organize, deduplicate, and keep folders clean.")
                }
            }
            .settingsAnchor(.folderRulesEnable)

            if settings.folderRulesEnabled {
                statusSection
                watchedFoldersSection
                if let folder = selectedFolder {
                    smartHygieneSection(for: folder)
                    rulesSection(for: folder)
                }
                trashAndSafetySection
                activitySection
                FeatureCommandsSection(owner: .folderRules, anchor: .folderRulesCommands)
            }
        }
        .formStyle(.grouped)
        .settingsScrollTarget(.folderRules)
        .releasesFocusOnOutsideClick()
        .task(id: settings.folderRulesEnabled) {
            if settings.folderRulesEnabled {
                store.loadRules()
                store.loadActivityIfNeeded()
                if selectedFolderID == nil { selectedFolderID = store.library.folders.first?.id }
            }
        }
        .sheet(item: $editingRuleDraft) { target in
            if let folder = store.folder(id: target.folderID) {
                FolderRuleEditorSheet(
                    folder: folder,
                    initialRule: target.rule,
                    allowPermanentDelete: store.library.allowPermanentDelete
                ) { saved in
                    saveRule(saved, inFolderID: target.folderID, isNew: target.isNew)
                }
            }
        }
        .sheet(item: $previewTarget) { mode in
            FolderPreviewSheet(
                mode: mode,
                onTrashDuplicates: { folderID, path, batches in
                    trashDuplicates(folderID: folderID, folderPath: path, batches: batches)
                },
                onRunFolder: { folderID in
                    runFolder(id: folderID)
                })
        }
        .alert(
            "Allow Permanent Delete?",
            isPresented: $confirmPermanentDelete
        ) {
            Button("Allow Permanent Delete", role: .destructive) {
                store.updateLibrary { $0.allowPermanentDelete = true }
            }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text(
                """
                Rules using Delete Permanently bypass the Trash and cannot be undone. Keep this \
                off unless you specifically need irreversible deletion.
                """
            )
        }
        .alert(
            "Couldn’t Watch Folder",
            isPresented: Binding(get: { folderError != nil }, set: { if !$0 { folderError = nil } })
        ) {
            Button("OK", role: .cancel) {}
        } message: {
            Text(folderError ?? "")
        }
    }

    // MARK: - Sections

    private var statusSection: some View {
        Section {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    Text(statusHeadline)
                        .fontWeight(.medium)
                    Text(statusSubtitle)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                Button(settings.folderRulesPaused ? "Resume All" : "Pause All") {
                    settings.folderRulesPaused.toggle()
                }
                Button("Run All Now") { runAllNow() }
                    .disabled(store.library.folders.isEmpty && !store.library.trashManagement.isEnabled)
            }
        }
    }

    private var watchedFoldersSection: some View {
        Section {
            if store.library.folders.isEmpty {
                Text("Add a folder or start from a smart template to organize files automatically.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.library.folders) { folder in
                    folderRow(folder)
                }
            }
            HStack {
                Button("Add Folder…") { addFolderViaPicker() }
                Menu("Add from Template") {
                    ForEach(FolderRuleTemplates.all) { template in
                        Button {
                            addFolder(from: template)
                        } label: {
                            Label(template.title, systemImage: template.symbol)
                        }
                    }
                }
            }
        } header: {
            SettingsSectionHeader(.folderRulesFolders)
        } footer: {
            Text("Templates start disabled so you can preview what will happen before turning them on.")
                .foregroundStyle(.secondary)
        }
    }

    private func folderRow(_ folder: WatchedFolder) -> some View {
        let isSelected = selectedFolder?.id == folder.id
        return HStack(spacing: Theme.Spacing.md) {
            Toggle("Enable folder", isOn: folderEnabledBinding(for: folder))
                .labelsHidden()
                .toggleStyle(.checkbox)
            Button {
                selectedFolderID = folder.id
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: isSelected ? "folder.fill" : "folder")
                        .foregroundStyle(isSelected ? Color.accentColor : .secondary)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(folder.name)
                            .fontWeight(isSelected ? .semibold : .regular)
                            .foregroundStyle(.primary)
                        Text(folderSummary(folder))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            Button("Preview", systemImage: "eye") {
                previewTarget = .folderDryRun(folder)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Preview what rules will do")

            Button("Run Now", systemImage: "play.fill") {
                runFolder(id: folder.id)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Run rules on this folder now")

            Button("Remove", systemImage: "minus.circle") {
                if selectedFolderID == folder.id { selectedFolderID = nil }
                store.removeFolder(id: folder.id)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Stop watching folder")
        }
    }

    private func smartHygieneSection(for folder: WatchedFolder) -> some View {
        Section {
            Toggle(
                "Prune empty folders recursively",
                isOn: hygieneBinding(for: folder, keyPath: \.pruneEmptyFolders))
            if folder.hygiene.pruneEmptyFolders {
                LabeledContent("Keep folder names") {
                    TextField(
                        "PDFs, Images, Code…",
                        text: keepListBinding(for: folder))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                }
                Text("Walks bottom-up and treats .DS_Store-only folders as empty, pruning nested and newly emptied trees.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Toggle(
                "Auto-remove .DS_Store files",
                isOn: hygieneBinding(for: folder, keyPath: \.removeDSStore))

            Toggle(
                "Auto-trash installers (.dmg, .pkg)",
                isOn: hygieneBinding(for: folder, keyPath: \.trashInstallers))
            if folder.hygiene.trashInstallers {
                Picker("Trash installers after", selection: hygieneBinding(for: folder, keyPath: \.installerDelayDays)) {
                    Text("Immediately").tag(0)
                    Text("1 day").tag(1)
                    Text("3 days").tag(3)
                    Text("7 days").tag(7)
                    Text("30 days").tag(30)
                }
            }

            Toggle(
                "Auto-deduplicate identical files",
                isOn: hygieneBinding(for: folder, keyPath: \.deduplicateFiles))
            if folder.hygiene.deduplicateFiles {
                Picker("When duplicates match", selection: hygieneBinding(for: folder, keyPath: \.deduplicateStrategy)) {
                    ForEach(DedupeKeepStrategy.allCases, id: \.self) { strategy in
                        Text(strategy.title).tag(strategy)
                    }
                }
            }

            Toggle(
                "Purge stale partial downloads",
                isOn: hygieneBinding(for: folder, keyPath: \.purgePartialDownloads))
            if folder.hygiene.purgePartialDownloads {
                Stepper(
                    value: hygieneBinding(for: folder, keyPath: \.partialDownloadMaxAgeHours),
                    in: 1...168
                ) {
                    Text("Older than \(folder.hygiene.partialDownloadMaxAgeHours) hours")
                }
            }

            HStack {
                Button("Preview & De-duplicate Folder…") {
                    previewTarget = .deduplicate(folder)
                }
                Button("Preview All Folder Actions…") {
                    previewTarget = .folderDryRun(folder)
                }
            }
        } header: {
            Text("Smart Hygiene — \(folder.name)")
        } footer: {
            Text("One-click maintenance for \(folder.path) with zero manual rules required.")
                .foregroundStyle(.secondary)
        }
    }

    private func rulesSection(for folder: WatchedFolder) -> some View {
        Section {
            if folder.rules.isEmpty {
                    Text("No custom rules in \(folder.name).")
                        .foregroundStyle(.secondary)
            } else {
                ForEach(Array(folder.rules.enumerated()), id: \.element.id) { index, rule in
                    ruleRow(rule, at: index, in: folder)
                }
            }
            HStack {
                Button("Add Rule…") {
                    let draft = FolderRule(
                        name: String(localized: "New Rule"),
                        conditionGroup: RuleConditionGroup(
                            matchMode: .all,
                            items: [.condition(RuleCondition(attribute: .fileExtension, operator: .is, stringValue: "pdf"))]),
                        actions: [RuleAction(kind: .sortIntoSubfolder(pattern: "{kind}", conflict: .throwAwayIfIdentical))])
                    editingRuleDraft = RuleEditTarget(folderID: folder.id, rule: draft, isNew: true)
                }
                Button("Add Smart Auto-Categorize") {
                    let rule = FolderRule(
                        name: String(localized: "Smart Auto-Categorize"),
                        conditionGroup: RuleConditionGroup(
                            matchMode: .all,
                            items: [.condition(RuleCondition(attribute: .kind, operator: .isNotKind, kindValue: .folder))]),
                        actions: [RuleAction(kind: .autoCategorize(AutoCategorizeConfig()))])
                    saveRule(rule, inFolderID: folder.id, isNew: true)
                }
            }
        } header: {
            Text("Rules — \(folder.name)")
        }
    }

    private func ruleRow(_ rule: FolderRule, at index: Int, in folder: WatchedFolder) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Toggle("Enable rule", isOn: ruleEnabledBinding(for: rule, in: folder))
                .labelsHidden()
                .toggleStyle(.checkbox)

            VStack(alignment: .leading, spacing: 2) {
                HStack(spacing: 6) {
                    Text(rule.name).fontWeight(.medium)
                    if rule.continueMatching {
                        Text("Continues")
                            .font(.caption2)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
                Text(rule.actions.map(\.summaryTitle).joined(separator: " → "))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
            }

            Spacer()

            Button("Move Up", systemImage: "chevron.up") {
                moveRule(in: folder.id, from: index, to: index - 1)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(index == 0)

            Button("Move Down", systemImage: "chevron.down") {
                moveRule(in: folder.id, from: index, to: index + 1)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .disabled(index >= folder.rules.count - 1)

            Button("Edit") {
                editingRuleDraft = RuleEditTarget(folderID: folder.id, rule: rule, isNew: false)
            }
            .buttonStyle(.borderless)

            Button("Delete", systemImage: "trash") {
                deleteRule(id: rule.id, in: folder.id)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
        }
    }

    private var trashAndSafetySection: some View {
        Section {
            Toggle(
                "Manage macOS Trash automatically",
                isOn: Binding(
                    get: { store.library.trashManagement.isEnabled },
                    set: { enabled in
                        store.updateLibrary { $0.trashManagement.isEnabled = enabled }
                    }))

            if store.library.trashManagement.isEnabled {
                Toggle(
                    "Delete Trash items older than",
                    isOn: Binding(
                        get: { store.library.trashManagement.deleteOlderThanDays != nil },
                        set: { enabled in
                            store.updateLibrary { $0.trashManagement.deleteOlderThanDays = enabled ? 30 : nil }
                        }))
                if let days = store.library.trashManagement.deleteOlderThanDays {
                    Stepper(
                        value: Binding(
                            get: { days },
                            set: { value in
                                store.updateLibrary { $0.trashManagement.deleteOlderThanDays = value }
                            }),
                        in: 1...365
                    ) {
                        Text("\(days) days")
                    }
                }

                Toggle(
                    "Keep Trash under size cap",
                    isOn: Binding(
                        get: { store.library.trashManagement.maxSizeGB != nil },
                        set: { enabled in
                            store.updateLibrary { $0.trashManagement.maxSizeGB = enabled ? 5 : nil }
                        }))
                if let maxGB = store.library.trashManagement.maxSizeGB {
                    Stepper(
                        value: Binding(
                            get: { Int(maxGB.rounded()) },
                            set: { value in
                                store.updateLibrary { $0.trashManagement.maxSizeGB = Double(value) }
                            }),
                        in: 1...200
                    ) {
                        Text("\(Int(maxGB.rounded())) GB")
                    }
                }
                if !store.library.allowPermanentDelete {
                    Label(
                        "Enable \"Allow permanent delete actions\" below to activate automatic Trash cleanup.",
                        systemImage: "exclamationmark.triangle"
                    )
                    .font(.caption)
                    .foregroundStyle(.secondary)
                }
                if !trashIsReadable {
                    HStack {
                        Label(
                            "Full Disk Access is required to inspect macOS Trash.",
                            systemImage: "lock.shield"
                        )
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        Spacer()
                        Button("Open Privacy Settings") {
                            if let url = URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_AllFiles") {
                                NSWorkspace.shared.open(url)
                            }
                        }
                        .controlSize(.small)
                    }
                }
            }

            Toggle(
                "Allow permanent delete actions",
                isOn: Binding(
                    get: { store.library.allowPermanentDelete },
                    set: { enabled in
                        if enabled {
                            confirmPermanentDelete = true
                        } else {
                            store.updateLibrary { $0.allowPermanentDelete = false }
                        }
                    }))
        } header: {
            SettingsSectionHeader(.folderRulesTrash)
        } footer: {
            Text("By default, Folder Rules only moves items to Trash so every action can be undone.")
                .foregroundStyle(.secondary)
        }
    }

    private var activitySection: some View {
        Section {
            if store.activity.entries.isEmpty {
                Text("No actions recorded yet.")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(store.activity.entries.prefix(10)) { entry in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(entry.fileName)
                                .lineLimit(1)
                            Text(verbatim: "\(entry.actionSummary) · \(entry.ruleName)")
                                .font(.caption)
                                .foregroundStyle(entry.errorMessage == nil ? Color.secondary : Color.red)
                                .lineLimit(1)
                        }
                        Spacer()
                        Text(entry.timestamp.formatted(.relative(presentation: .named)))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        if entry.canUndo {
                            Button("Undo") { undoActivity(id: entry.id) }
                                .buttonStyle(.borderless)
                        } else if entry.isUndone {
                            Text("Undone")
                                .font(.caption)
                                .foregroundStyle(.secondary)
                        }
                    }
                }
                HStack {
                    Button("Clear Activity Log") { clearActivity() }
                }
            }
        } header: {
            SettingsSectionHeader(.folderRulesActivity)
        }
    }

    // MARK: - Helpers & Bindings

    private var statusHeadline: String {
        if settings.folderRulesPaused { return String(localized: "Folder Rules Paused") }
        let activeCount = store.library.folders.filter { $0.isEnabled && !$0.isPaused }.count
        if activeCount == 0 { return String(localized: "No Active Folders") }
        return String(localized: "Watching \(activeCount) folders")
    }

    private var statusSubtitle: String {
        let ruleCount = store.library.folders.reduce(0) { $0 + $1.rules.filter(\.isEnabled).count }
        return String(localized: "\(ruleCount) enabled rules · debounced FSEvents + hourly check")
    }

    private func folderSummary(_ folder: WatchedFolder) -> String {
        var parts = [folder.path]
        let rulesCount = folder.rules.filter(\.isEnabled).count
        if rulesCount > 0 { parts.append(String(localized: "\(rulesCount) rules")) }
        if folder.hygiene.hasAnyEnabled { parts.append(String(localized: "Smart Hygiene")) }
        return parts.joined(separator: " · ")
    }

    private func addFolderViaPicker() {
        let start = FileManager.default.homeDirectoryForCurrentUser.appending(path: "Downloads")
        guard let url = FolderPicker.choose(
            message: String(localized: "Choose a folder to automate with Folder Rules."),
            startingAt: start)
        else { return }
        let home = FileManager.default.homeDirectoryForCurrentUser.path
        let abbreviated = (url.path as NSString).abbreviatingWithTildeInPath
        guard FolderSafetyPolicy.isSafeWatchedFolder(path: abbreviated, homePath: home) else {
            folderError = String(
                localized: "System folders and your home root cannot be watched directly. Choose a subfolder instead."
            )
            return
        }
        let folder = WatchedFolder(path: abbreviated, name: url.lastPathComponent, isEnabled: true)
        store.addFolder(folder)
        selectedFolderID = folder.id
    }

    private func addFolder(from template: FolderRuleTemplate) {
        let folder = FolderRuleTemplates.makeWatchedFolder(from: template, startEnabled: false)
        store.addFolder(folder)
        selectedFolderID = folder.id
    }

    private func saveRule(_ rule: FolderRule, inFolderID folderID: UUID, isNew: Bool) {
        store.updateLibrary { library in
            guard let index = library.folders.firstIndex(where: { $0.id == folderID }) else { return }
            if isNew {
                library.folders[index].rules.append(rule)
            } else if let ruleIndex = library.folders[index].rules.firstIndex(where: { $0.id == rule.id }) {
                library.folders[index].rules[ruleIndex] = rule
            }
        }
    }

    private func moveRule(in folderID: UUID, from source: Int, to destination: Int) {
        store.updateLibrary { library in
            guard let fIndex = library.folders.firstIndex(where: { $0.id == folderID }) else { return }
            guard library.folders[fIndex].rules.indices.contains(source),
                library.folders[fIndex].rules.indices.contains(destination)
            else { return }
            let moved = library.folders[fIndex].rules.remove(at: source)
            library.folders[fIndex].rules.insert(moved, at: destination)
        }
    }

    private func deleteRule(id: UUID, in folderID: UUID) {
        store.updateLibrary { library in
            guard let fIndex = library.folders.firstIndex(where: { $0.id == folderID }) else { return }
            library.folders[fIndex].rules.removeAll { $0.id == id }
        }
    }

    private func folderEnabledBinding(for folder: WatchedFolder) -> Binding<Bool> {
        Binding(
            get: { store.folder(id: folder.id)?.isEnabled ?? folder.isEnabled },
            set: { enabled in
                store.updateLibrary { library in
                    guard let index = library.folders.firstIndex(where: { $0.id == folder.id }) else { return }
                    library.folders[index].isEnabled = enabled
                }
            })
    }

    private func ruleEnabledBinding(for rule: FolderRule, in folder: WatchedFolder) -> Binding<Bool> {
        Binding(
            get: {
                store.folder(id: folder.id)?.rules.first(where: { $0.id == rule.id })?.isEnabled
                    ?? rule.isEnabled
            },
            set: { enabled in
                store.updateLibrary { library in
                    guard let fIndex = library.folders.firstIndex(where: { $0.id == folder.id }),
                        let rIndex = library.folders[fIndex].rules.firstIndex(where: { $0.id == rule.id })
                    else { return }
                    library.folders[fIndex].rules[rIndex].isEnabled = enabled
                }
            })
    }

    private func hygieneBinding<T>(
        for folder: WatchedFolder, keyPath: WritableKeyPath<FolderHygieneConfig, T>
    ) -> Binding<T> {
        Binding(
            get: { store.folder(id: folder.id)?.hygiene[keyPath: keyPath] ?? folder.hygiene[keyPath: keyPath] },
            set: { newValue in
                store.updateLibrary { library in
                    guard let index = library.folders.firstIndex(where: { $0.id == folder.id }) else { return }
                    library.folders[index].hygiene[keyPath: keyPath] = newValue
                }
            })
    }

    private func keepListBinding(for folder: WatchedFolder) -> Binding<String> {
        Binding(
            get: {
                let names = store.folder(id: folder.id)?.hygiene.keepFolderNames
                    ?? folder.hygiene.keepFolderNames
                return names.joined(separator: ", ")
            },
            set: { raw in
                let parsed = raw
                    .split(separator: ",")
                    .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                    .filter { !$0.isEmpty }
                store.updateLibrary { library in
                    guard let index = library.folders.firstIndex(where: { $0.id == folder.id }) else { return }
                    library.folders[index].hygiene.keepFolderNames = parsed
                }
            })
    }

    // MARK: - Main-app bridged actions

    private func runAllNow() {
        mainApp.send(.runFolderRulesAll)
    }

    private func runFolder(id: UUID) {
        mainApp.send(.runFolderRules(id))
    }

    private func undoActivity(id: UUID) {
        mainApp.send(.undoFolderRuleActivity(id))
    }

    private func clearActivity() {
        mainApp.send(.clearFolderRuleActivity)
    }

    private var trashIsReadable: Bool {
        let trashURL = FileManager.default.homeDirectoryForCurrentUser.appending(
            path: ".Trash", directoryHint: .isDirectory)
        return (try? FileManager.default.contentsOfDirectory(atPath: trashURL.path)) != nil
    }

    private func trashDuplicates(folderID: UUID?, folderPath: String, batches: [VerifiedDuplicateBatch]) {
        mainApp.send(
            .trashFolderDuplicates(folderID: folderID, folderPath: folderPath, batches: batches))
    }
}

private struct RuleEditTarget: Identifiable {
    let id = UUID()
    let folderID: UUID
    let rule: FolderRule
    let isNew: Bool
}
