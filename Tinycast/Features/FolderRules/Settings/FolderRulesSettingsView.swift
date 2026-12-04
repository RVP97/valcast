import AppKit
import SwiftUI

struct FolderRulesSettingsView: View {
    @Environment(AppSettings.self) private var settings
    @Environment(FolderRulesStore.self) private var store
    @Environment(MainAppLink.self) private var mainApp
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    @State private var selectedFolderID: UUID?
    @State private var editingRuleDraft: RuleEditTarget?
    @State private var previewTarget: FolderPreviewMode?
    @State private var confirmPermanentDelete = false
    @State private var folderError: String?
    @State private var folderPendingRemoval: WatchedFolder?
    @State private var rulePendingDeletion: RuleEditTarget?
    @State private var confirmClearActivity = false
    @State private var missingFolderIDs: Set<UUID> = []
    @State private var trashIsReadable = true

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
        .task(id: store.rulesRevision) {
            missingFolderIDs = Set(
                store.library.folders
                    .filter { !FileManager.default.fileExists(atPath: $0.expandedPath) }
                    .map(\.id))
        }
        .task(id: store.library.trashManagement.isEnabled) {
            guard store.library.trashManagement.isEnabled else { return }
            trashIsReadable = Self.canReadTrash()
        }
        .sheet(item: $editingRuleDraft) { target in
            if let folder = store.folder(id: target.folderID) {
                FolderRuleEditorSheet(
                    folder: folder,
                    initialRule: target.rule,
                    isNew: target.isNew,
                    allowPermanentDelete: store.library.allowPermanentDelete,
                    onSave: { saved in
                        saveRule(saved, inFolderID: target.folderID, isNew: target.isNew)
                    },
                    onSaveAndRun: { saved in
                        saveRule(saved, inFolderID: target.folderID, isNew: target.isNew)
                        mainApp.send(.runFolderRule(folderID: target.folderID, ruleID: saved.id))
                    }
                )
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
        .confirmationDialog(
            folderPendingRemoval.map { String(localized: "Stop watching “\($0.name)”?") } ?? "",
            isPresented: Binding(
                get: { folderPendingRemoval != nil },
                set: { if !$0 { folderPendingRemoval = nil } }),
            presenting: folderPendingRemoval
        ) { folder in
            Button("Stop Watching", role: .destructive) { removeFolder(folder) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("Its rules and Smart Hygiene settings are removed. Files in the folder stay where they are.")
        }
        .confirmationDialog(
            rulePendingDeletion.map { String(localized: "Delete “\($0.rule.name)”?") } ?? "",
            isPresented: Binding(
                get: { rulePendingDeletion != nil },
                set: { if !$0 { rulePendingDeletion = nil } }),
            presenting: rulePendingDeletion
        ) { target in
            Button("Delete", role: .destructive) { deleteRule(id: target.rule.id, in: target.folderID) }
            Button("Cancel", role: .cancel) {}
        } message: { _ in
            Text("This can’t be undone.")
        }
        .confirmationDialog("Clear Activity Log?", isPresented: $confirmClearActivity) {
            Button("Clear Activity Log", role: .destructive) { clearActivity() }
            Button("Cancel", role: .cancel) {}
        } message: {
            Text("Undo won’t be available for these actions anymore.")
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
            HStack(spacing: Theme.Spacing.lg) {
                Image(systemName: statusSymbol.name)
                    .font(.title2)
                    .foregroundStyle(statusSymbol.tint)
                    .contentTransition(.symbolEffect(.replace))
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(statusHeadline)
                        .fontWeight(.medium)
                        .contentTransition(.opacity)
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
                firstFolderPrompt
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
                            Label {
                                Text(template.title)
                                Text(template.subtitle)
                            } icon: {
                                Image(systemName: template.symbol)
                            }
                        }
                    }
                }
                .fixedSize()
            }
        } header: {
            SettingsSectionHeader(.folderRulesFolders)
        } footer: {
            Text("Templates start disabled so you can preview what will happen before turning them on.")
                .foregroundStyle(.secondary)
        }
    }

    /// The first-run prompt: one sentence on what a watched folder does, and three ways in.
    private var firstFolderPrompt: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Label {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Automate a Folder")
                        .fontWeight(.medium)
                    Text("Watch a folder and let rules file, rename, tag and tidy whatever lands in it.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            } icon: {
                Image(systemName: "folder.badge.gearshape")
                    .font(.title2)
                    .foregroundStyle(.tint)
            }
            HStack(spacing: Theme.Spacing.sm) {
                ForEach(FolderRuleTemplates.all.prefix(3)) { template in
                    Button {
                        addFolder(from: template)
                    } label: {
                        Label(template.title, systemImage: template.symbol)
                    }
                    .help(template.subtitle)
                }
            }
            .controlSize(.small)
        }
        .padding(.vertical, Theme.Spacing.xs)
    }

    private func folderRow(_ folder: WatchedFolder) -> some View {
        let isSelected = selectedFolder?.id == folder.id
        let isMissing = missingFolderIDs.contains(folder.id)
        return HStack(spacing: Theme.Spacing.md) {
            Toggle("Enable folder", isOn: folderEnabledBinding(for: folder))
                .labelsHidden()
                .toggleStyle(.checkbox)
            Button {
                selectedFolderID = folder.id
            } label: {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: folderSymbol(isSelected: isSelected, isMissing: isMissing))
                        .foregroundStyle(
                            isMissing ? Color.orange : isSelected ? Color.accentColor : .secondary)
                        .frame(width: Theme.Size.resultRowIcon)
                    VStack(alignment: .leading, spacing: 1) {
                        Text(folder.name)
                            .fontWeight(isSelected ? .semibold : .regular)
                            .foregroundStyle(folder.isEnabled ? .primary : .secondary)
                        if isMissing {
                            Text("Folder Not Found")
                                .font(.caption)
                                .foregroundStyle(.orange)
                        } else {
                            Text(folderSummary(folder))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .lineLimit(1)
                                .truncationMode(.middle)
                        }
                    }
                    Spacer()
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)

            if isMissing {
                Button("Locate…") { locateFolder(folder) }
                    .controlSize(.small)
                    .help(folder.path)
            }

            Button("Preview", systemImage: "eye") {
                previewTarget = .folderDryRun(folder)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Preview what rules will do")

            Button(
                folder.isPaused ? "Resume" : "Pause",
                systemImage: folder.isPaused ? "play.circle" : "pause.circle"
            ) {
                toggleFolderPaused(folder.id)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .foregroundStyle(folder.isPaused ? Color.orange : Color.secondary)
            .help(folder.isPaused ? "Resume watching this folder" : "Pause watching this folder")

            Button("Run Now", systemImage: "play.fill") {
                runFolder(id: folder.id)
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Run rules on this folder now")

            Button("Remove", systemImage: "minus.circle") {
                folderPendingRemoval = folder
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Stop watching folder")
        }
        .contextMenu {
            Button("Preview", systemImage: "eye") { previewTarget = .folderDryRun(folder) }
            Button("Run Now", systemImage: "play") { runFolder(id: folder.id) }
            Button("Reveal in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([folder.url])
            }
            .disabled(isMissing)
            Divider()
            Button("Remove", systemImage: "minus.circle", role: .destructive) {
                folderPendingRemoval = folder
            }
        }
    }

    private func folderSymbol(isSelected: Bool, isMissing: Bool) -> String {
        if isMissing { return "questionmark.folder" }
        return isSelected ? "folder.fill" : "folder"
    }

    private func smartHygieneSection(for folder: WatchedFolder) -> some View {
        Section {
            Toggle(isOn: hygieneBinding(for: folder, keyPath: \.pruneEmptyFolders)) {
                Text("Prune empty folders recursively")
                Text("Folders holding only .DS_Store count as empty.")
            }
            if folder.hygiene.pruneEmptyFolders {
                LabeledContent("Keep folder names") {
                    TextField(
                        "PDFs, Images, Code…",
                        text: keepListBinding(for: folder))
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 260)
                }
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
        }
    }

    private func rulesSection(for folder: WatchedFolder) -> some View {
        Section {
            if folder.rules.isEmpty {
                Text("No custom rules in \(folder.name).")
                    .foregroundStyle(.secondary)
            } else {
                ForEach(folder.rules) { rule in
                    ruleRow(rule, in: folder)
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
                    withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
                        saveRule(rule, inFolderID: folder.id, isNew: true)
                    }
                }
            }
        } header: {
            Text("Rules — \(folder.name)")
        }
    }

    private func ruleRow(_ rule: FolderRule, in folder: WatchedFolder) -> some View {
        let issue = rule.firstIssue(allowPermanentDelete: store.library.allowPermanentDelete)
        return HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
            Toggle("Enable rule", isOn: ruleEnabledBinding(for: rule, in: folder))
                .labelsHidden()
                .toggleStyle(.checkbox)

            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                HStack(spacing: Theme.Spacing.sm) {
                    Text(rule.name)
                        .fontWeight(.medium)
                        .foregroundStyle(rule.isEnabled ? .primary : .secondary)
                    if rule.delaySeconds > 0 {
                        Text(RuleDelayPreset.nearest(for: rule.delaySeconds).shortBadge)
                            .font(.caption2)
                            .foregroundStyle(.orange)
                            .padding(.horizontal, Theme.Spacing.xs)
                            .padding(.vertical, 1)
                            .background(Color.orange.opacity(0.14), in: Capsule())
                    }
                    if rule.continueMatching {
                        Text("Continues")
                            .font(.caption2)
                            .padding(.horizontal, Theme.Spacing.xs)
                            .padding(.vertical, 1)
                            .background(.quaternary, in: Capsule())
                    }
                }
                ruleSummaryLine(rule.conditionGroup.summary, symbol: "line.3.horizontal.decrease")
                ruleSummaryLine(
                    rule.actions.map(\.summaryTitle).joined(separator: " → "),
                    symbol: "arrow.turn.down.right")
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(.rect)
            .onTapGesture(count: 2) { editRule(rule, in: folder) }

            if let issue {
                Image(systemName: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
                    .help(issue.message)
                    .accessibilityLabel(issue.message)
            }

            Button("Run Now", systemImage: "play.fill") {
                mainApp.send(.runFolderRule(folderID: folder.id, ruleID: rule.id))
            }
            .labelStyle(.iconOnly)
            .buttonStyle(.borderless)
            .help("Run this rule now")

            Button("Edit…") { editRule(rule, in: folder) }
                .buttonStyle(.borderless)

            Menu {
                ruleMenuItems(rule, in: folder)
            } label: {
                Label("More", systemImage: "ellipsis.circle")
                    .labelStyle(.iconOnly)
            }
            .menuStyle(.button)
            .buttonStyle(.borderless)
            .menuIndicator(.hidden)
            .fixedSize()
        }
        .contextMenu { ruleMenuItems(rule, in: folder) }
    }

    private func ruleSummaryLine(_ text: String, symbol: String) -> some View {
        Label {
            Text(text)
                .lineLimit(1)
                .truncationMode(.tail)
        } icon: {
            Image(systemName: symbol)
                .imageScale(.small)
        }
        .font(.caption)
        .foregroundStyle(.secondary)
        .help(text)
    }

    @ViewBuilder
    private func ruleMenuItems(_ rule: FolderRule, in folder: WatchedFolder) -> some View {
        let index = folder.rules.firstIndex { $0.id == rule.id } ?? 0
        Button("Run Now", systemImage: "play.fill") {
            mainApp.send(.runFolderRule(folderID: folder.id, ruleID: rule.id))
        }
        Button("Edit…", systemImage: "pencil") { editRule(rule, in: folder) }
        Button("Duplicate", systemImage: "plus.square.on.square") { duplicateRule(rule, in: folder.id) }
        Divider()
        Button("Move Up", systemImage: "arrow.up") {
            moveRule(in: folder.id, from: index, to: index - 1)
        }
        .disabled(index == 0)
        Button("Move Down", systemImage: "arrow.down") {
            moveRule(in: folder.id, from: index, to: index + 1)
        }
        .disabled(index >= folder.rules.count - 1)
        Divider()
        Button("Delete…", systemImage: "trash", role: .destructive) {
            rulePendingDeletion = RuleEditTarget(folderID: folder.id, rule: rule, isNew: false)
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
                    TimelineView(.everyMinute) { context in
                        activityRow(entry, now: context.date)
                    }
                }
                Button("Clear Activity Log…") { confirmClearActivity = true }
            }
        } header: {
            SettingsSectionHeader(.folderRulesActivity)
        }
    }

    private func activityRow(_ entry: FolderRuleActivityEntry, now: Date) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: activitySymbol(entry))
                .foregroundStyle(entry.errorMessage == nil ? Color.secondary : Color.red)
                .frame(width: Theme.Size.resultRowIcon)
                .accessibilityHidden(true)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(entry.fileName)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Text(verbatim: entry.errorMessage ?? "\(entry.actionSummary) · \(entry.ruleName)")
                    .font(.caption)
                    .foregroundStyle(entry.errorMessage == nil ? Color.secondary : Color.red)
                    .lineLimit(1)
            }
            Spacer()
            Text(Self.relativeFormatter.localizedString(for: entry.timestamp, relativeTo: now))
                .font(.caption)
                .foregroundStyle(.secondary)
                .monospacedDigit()
            if entry.canUndo {
                Button("Undo") { undoActivity(id: entry.id) }
                    .buttonStyle(.borderless)
            } else if entry.isUndone {
                Text("Undone")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .contextMenu {
            if entry.canUndo {
                Button("Undo", systemImage: "arrow.uturn.backward") { undoActivity(id: entry.id) }
            }
            Button("Reveal in Finder", systemImage: "folder") {
                let path = entry.destinationPath ?? entry.sourcePath
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
            }
        }
    }

    private static let relativeFormatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.dateTimeStyle = .named
        return formatter
    }()

    private func activitySymbol(_ entry: FolderRuleActivityEntry) -> String {
        if entry.errorMessage != nil { return "exclamationmark.triangle.fill" }
        if entry.isUndone { return "arrow.uturn.backward" }
        switch entry.undoKind {
        case .restoreFromTrash: return "trash"
        case .moveBack: return "folder"
        case .restoreTags: return "tag"
        case .none: return "checkmark.circle"
        }
    }

    // MARK: - Helpers & Bindings

    private var statusSymbol: (name: String, tint: Color) {
        if settings.folderRulesPaused { return ("pause.circle.fill", .orange) }
        let isWatching = store.library.folders.contains { $0.isEnabled && !$0.isPaused }
        return isWatching ? ("checkmark.circle.fill", .green) : ("circle.dashed", .secondary)
    }

    private var statusHeadline: String {
        if settings.folderRulesPaused { return String(localized: "Folder Rules Paused") }
        let activeCount = store.library.folders.filter { $0.isEnabled && !$0.isPaused }.count
        if activeCount == 0 { return String(localized: "No Active Folders") }
        return String(localized: "Watching \(activeCount) folders")
    }

    private var statusSubtitle: String {
        let ruleCount = store.library.folders.reduce(0) { $0 + $1.rules.filter(\.isEnabled).count }
        return String(localized: "\(ruleCount) enabled rules · runs when files change")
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
        if let existing = watchedFolder(atPath: abbreviated) {
            selectedFolderID = existing.id
            return
        }
        let folder = WatchedFolder(path: abbreviated, name: url.lastPathComponent, isEnabled: true)
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            store.addFolder(folder)
            selectedFolderID = folder.id
        }
    }

    private func addFolder(from template: FolderRuleTemplate) {
        let templateFolder = FolderRuleTemplates.makeWatchedFolder(from: template, startEnabled: false)
        if let existing = watchedFolder(atPath: templateFolder.path) {
            store.updateLibrary { library in
                guard let idx = library.folders.firstIndex(where: { $0.id == existing.id }) else { return }
                library.folders[idx].rules.append(contentsOf: templateFolder.rules)
            }
            selectedFolderID = existing.id
            return
        }
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            store.addFolder(templateFolder)
            selectedFolderID = templateFolder.id
        }
    }

    private func toggleFolderPaused(_ folderID: UUID) {
        store.updateLibrary { library in
            guard let idx = library.folders.firstIndex(where: { $0.id == folderID }) else { return }
            library.folders[idx].isPaused.toggle()
        }
    }

    private func watchedFolder(atPath path: String) -> WatchedFolder? {
        let expanded = (path as NSString).expandingTildeInPath
        return store.library.folders.first { $0.expandedPath == expanded }
    }

    private func locateFolder(_ folder: WatchedFolder) {
        let start = URL(filePath: (folder.expandedPath as NSString).deletingLastPathComponent)
        guard let url = FolderPicker.choose(
            message: String(localized: "Choose where “\(folder.name)” moved to."),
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
        store.updateLibrary { library in
            guard let index = library.folders.firstIndex(where: { $0.id == folder.id }) else { return }
            library.folders[index].path = abbreviated
            library.folders[index].name = url.lastPathComponent
        }
    }

    private func removeFolder(_ folder: WatchedFolder) {
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            if selectedFolderID == folder.id { selectedFolderID = nil }
            store.removeFolder(id: folder.id)
        }
    }

    private func editRule(_ rule: FolderRule, in folder: WatchedFolder) {
        editingRuleDraft = RuleEditTarget(folderID: folder.id, rule: rule, isNew: false)
    }

    private func duplicateRule(_ rule: FolderRule, in folderID: UUID) {
        let copy = rule.duplicated(name: String(localized: "\(rule.name) Copy"))
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            store.updateLibrary { library in
                guard let fIndex = library.folders.firstIndex(where: { $0.id == folderID }),
                    let rIndex = library.folders[fIndex].rules.firstIndex(where: { $0.id == rule.id })
                else { return }
                library.folders[fIndex].rules.insert(copy, at: rIndex + 1)
            }
        }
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
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            moveRuleNow(in: folderID, from: source, to: destination)
        }
    }

    private func moveRuleNow(in folderID: UUID, from source: Int, to destination: Int) {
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
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            store.updateLibrary { library in
                guard let fIndex = library.folders.firstIndex(where: { $0.id == folderID }) else { return }
                library.folders[fIndex].rules.removeAll { $0.id == id }
            }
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

    /// Listing ~/.Trash is the only way to learn whether Full Disk Access was granted.
    private static func canReadTrash() -> Bool {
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
