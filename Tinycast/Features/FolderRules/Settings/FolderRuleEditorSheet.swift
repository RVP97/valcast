import SwiftUI

/// Hazel-style rule editor with nested condition groups, rich actions, and live read-only preview.
struct FolderRuleEditorSheet: View {
    @Environment(\.dismiss) private var dismiss

    let folder: WatchedFolder
    let allowPermanentDelete: Bool
    let onSave: (FolderRule) -> Void

    @State private var rule: FolderRule
    @State private var previewItems: [RulePreviewItem] = []
    @State private var isPreviewing = false
    @State private var previewTask: Task<Void, Never>?

    init(
        folder: WatchedFolder,
        initialRule: FolderRule,
        allowPermanentDelete: Bool,
        onSave: @escaping (FolderRule) -> Void
    ) {
        self.folder = folder
        self.allowPermanentDelete = allowPermanentDelete
        self.onSave = onSave
        _rule = State(initialValue: initialRule)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
                    metadataSection
                    conditionsSection
                    actionsSection
                    livePreviewSection
                }
                .padding(Theme.Spacing.xl)
            }
            Divider()
            footer
        }
        .frame(minWidth: 680, minHeight: 580)
        .onAppear { refreshPreview() }
        .onChange(of: rule) { _, _ in refreshPreview() }
        .onDisappear { previewTask?.cancel() }
    }

    private var header: some View {
        HStack {
            Text("Edit Rule")
                .font(.headline)
            Spacer()
            Text(folder.name)
                .font(.caption)
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
    }

    private var metadataSection: some View {
        HStack(spacing: Theme.Spacing.lg) {
            TextField("Rule name", text: $rule.name)
                .textFieldStyle(.roundedBorder)
            Toggle("Enabled", isOn: $rule.isEnabled)
            Toggle("Continue matching rules", isOn: $rule.continueMatching)
        }
    }

    private var conditionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            Text("Conditions")
                .font(.subheadline)
                .fontWeight(.semibold)
            ConditionGroupEditorView(group: $rule.conditionGroup, depth: 0)
        }
    }

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("Do the following")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                addActionMenu
            }

            if rule.actions.isEmpty {
                Text("Add at least one action.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, 6)
            } else {
                ForEach(Array(rule.actions.enumerated()), id: \.element.id) { index, _ in
                    RuleActionRowView(
                        action: $rule.actions[index],
                        allowPermanentDelete: allowPermanentDelete,
                        canMoveUp: index > 0,
                        canMoveDown: index < rule.actions.count - 1,
                        onMoveUp: { rule.actions.swapAt(index, index - 1) },
                        onMoveDown: { rule.actions.swapAt(index, index + 1) },
                        onRemove: { rule.actions.remove(at: index) })
                }
            }
        }
    }

    private var addActionMenu: some View {
        Menu("Add Action", systemImage: "plus") {
            Button("Smart Auto-Categorize") {
                rule.actions.append(RuleAction(kind: .autoCategorize(AutoCategorizeConfig())))
            }
            Button("Sort into Subfolder…") {
                rule.actions.append(
                    RuleAction(kind: .sortIntoSubfolder(pattern: "{kind}/{year}/{month}", conflict: .throwAwayIfIdentical)))
            }
            Button("Sort with Apple Intelligence…") {
                rule.actions.append(RuleAction(kind: .sortWithAI(AISortConfig())))
            }
            Divider()
            Button("Move to Folder…") {
                rule.actions.append(RuleAction(kind: .move(destination: "~/Documents", conflict: .renameWithCounter)))
            }
            Button("Copy to Folder…") {
                rule.actions.append(RuleAction(kind: .copy(destination: "~/Documents", conflict: .renameWithCounter)))
            }
            Button("Rename with Pattern…") {
                rule.actions.append(
                    RuleAction(
                        kind: .rename(
                            pattern: "{dateAdded:yyyy-MM-dd} {name}",
                            conflict: .renameWithCounter)))
            }
            Divider()
            Button("Add Tags…") { rule.actions.append(RuleAction(kind: .addTags(["Processed"]))) }
            Button("Remove Tags…") { rule.actions.append(RuleAction(kind: .removeTags([]))) }
            Button("Set Tags…") { rule.actions.append(RuleAction(kind: .setTags([]))) }
            Button("Set Color Label…") { rule.actions.append(RuleAction(kind: .setColorLabel(.blue))) }
            Divider()
            Button("Unarchive") { rule.actions.append(RuleAction(kind: .unarchive(trashArchiveAfter: true))) }
            Button("Archive as ZIP") { rule.actions.append(RuleAction(kind: .archive(trashOriginalAfter: false))) }
            Button("Run Apple Shortcut…") { rule.actions.append(RuleAction(kind: .runShortcut(name: ""))) }
            Button("Run Shell Script…") { rule.actions.append(RuleAction(kind: .runShellScript(script: ""))) }
            Divider()
            Button("Open File") { rule.actions.append(RuleAction(kind: .openFile)) }
            Button("Reveal in Finder") { rule.actions.append(RuleAction(kind: .revealInFinder)) }
            Button("Show Notification…") {
                rule.actions.append(RuleAction(kind: .notify(message: "Organized {name}")))
            }
            Divider()
            Button("Move to Trash") { rule.actions.append(RuleAction(kind: .moveToTrash)) }
            if allowPermanentDelete {
                Button("Delete Permanently", role: .destructive) {
                    rule.actions.append(RuleAction(kind: .deletePermanently))
                }
            }
        }
    }

    private var livePreviewSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                Text("Live Preview (Read-Only)")
                    .font(.subheadline)
                    .fontWeight(.semibold)
                Spacer()
                if isPreviewing {
                    ProgressView().controlSize(.small)
                } else {
                    Text("\(previewItems.count) matching items")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Button("Refresh") { refreshPreview() }
                    .buttonStyle(.borderless)
            }

            GroupBox {
                if previewItems.isEmpty && !isPreviewing {
                    Text("No files in \(folder.name) currently match this rule.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(6)
                } else {
                    VStack(alignment: .leading, spacing: 6) {
                        ForEach(previewItems.prefix(25)) { item in
                            HStack(alignment: .firstTextBaseline) {
                                Text(item.fileName)
                                    .font(.caption)
                                    .fontWeight(.medium)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Image(systemName: "arrow.right")
                                    .font(.caption2)
                                    .foregroundStyle(.secondary)
                                Text(item.proposedDestination ?? item.actionSummary)
                                    .font(.caption)
                                    .foregroundStyle(item.isWarning ? Color.orange : Color.secondary)
                                    .lineLimit(1)
                                    .truncationMode(.middle)
                                Spacer()
                            }
                        }
                        if previewItems.count > 25 {
                            Text("Showing first 25 of \(previewItems.count) matches.")
                                .font(.caption2)
                                .foregroundStyle(.secondary)
                        }
                    }
                    .padding(4)
                }
            }
        }
    }

    private var footer: some View {
        HStack {
            Spacer()
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            Button("Save Rule") {
                var trimmed = rule
                trimmed.name = trimmed.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.name.isEmpty { trimmed.name = String(localized: "Untitled Rule") }
                onSave(trimmed)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(rule.actions.isEmpty)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
    }

    private func refreshPreview() {
        previewTask?.cancel()
        let draft = rule
        let targetFolder = folder
        isPreviewing = true
        previewTask = Task {
            try? await Task.sleep(for: .milliseconds(250))
            guard !Task.isCancelled else { return }
            let items = await Task.detached(priority: .utility) {
                await FolderRulesRunner.previewRule(draft, in: targetFolder)
            }.value
            guard !Task.isCancelled else { return }
            previewItems = items
            isPreviewing = false
        }
    }
}

// MARK: - Recursive Condition Group Editor

private struct ConditionGroupEditorView: View {
    @Binding var group: RuleConditionGroup
    let depth: Int

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.sm) {
                    Text("If")
                    Picker("Match Mode", selection: $group.matchMode) {
                        ForEach(ConditionMatchMode.allCases, id: \.self) { mode in
                            Text(mode.title).tag(mode)
                        }
                    }
                    .labelsHidden()
                    .frame(width: 90)
                    Text("of the following conditions are met:")
                    Spacer()
                    Button("Add Condition", systemImage: "plus") {
                        group.items.append(.condition(RuleCondition()))
                    }
                    .buttonStyle(.borderless)
                    if depth < 3 {
                        Button("Add Group", systemImage: "plus.square.on.square") {
                            group.items.append(
                                .group(RuleConditionGroup(matchMode: .any, items: [.condition(RuleCondition())])))
                        }
                        .buttonStyle(.borderless)
                    }
                }
                .font(.caption)

                ForEach(Array(group.items.enumerated()), id: \.element.id) { index, _ in
                    itemRow(at: index)
                }
            }
            .padding(4)
        }
    }

    @ViewBuilder
    private func itemRow(at index: Int) -> some View {
        switch group.items[index] {
        case .condition:
            ConditionRowView(
                condition: Binding(
                    get: {
                        if case .condition(let cond) = group.items[index] { return cond }
                        return RuleCondition()
                    },
                    set: { group.items[index] = .condition($0) }),
                onRemove: { group.items.remove(at: index) })
        case .group:
            HStack(alignment: .top, spacing: Theme.Spacing.xs) {
                ConditionGroupEditorView(
                    group: Binding(
                        get: {
                            if case .group(let nested) = group.items[index] { return nested }
                            return RuleConditionGroup()
                        },
                        set: { group.items[index] = .group($0) }),
                    depth: depth + 1)
                Button("Remove Group", systemImage: "minus.circle") {
                    group.items.remove(at: index)
                }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
                .padding(.top, 6)
            }
        }
    }
}

private struct ConditionRowView: View {
    @Binding var condition: RuleCondition
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.xs) {
            Picker("Attribute", selection: $condition.attribute) {
                ForEach(ConditionAttribute.allCases, id: \.self) { attr in
                    Text(attr.title).tag(attr)
                }
            }
            .labelsHidden()
            .frame(width: 135)
            .onChange(of: condition.attribute) { _, newAttr in
                if !newAttr.supportedOperators.contains(condition.operator) {
                    condition.operator = newAttr.defaultOperator
                }
            }

            Picker("Operator", selection: $condition.operator) {
                ForEach(condition.attribute.supportedOperators, id: \.self) { op in
                    Text(op.title).tag(op)
                }
            }
            .labelsHidden()
            .frame(width: 145)

            valueEditor

            Spacer(minLength: 0)

            Button("Remove", systemImage: "minus.circle") { onRemove() }
                .labelStyle(.iconOnly)
                .buttonStyle(.borderless)
        }
    }

    @ViewBuilder
    private var valueEditor: some View {
        switch condition.attribute {
        case .name, .fileExtension, .fullName, .sourceDomain, .contents:
            TextField(
                condition.operator == .matchesRegex ? "Regular expression" : "Value",
                text: $condition.stringValue)
                .textFieldStyle(.roundedBorder)
        case .kind:
            Picker("Kind", selection: $condition.kindValue) {
                ForEach(FolderFileKind.allCases, id: \.self) { kind in
                    Text(kind.title).tag(kind)
                }
            }
            .labelsHidden()
            .frame(width: 140)
        case .dateAdded, .dateCreated, .dateModified, .dateLastOpened:
            if condition.operator == .inTheLast || condition.operator == .notInTheLast {
                TextField("Amount", value: $condition.numberValue, format: .number)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
                Picker("Date Unit", selection: $condition.dateUnit) {
                    ForEach(RelativeDateUnit.allCases, id: \.self) { unit in
                        Text(unit.title).tag(unit)
                    }
                }
                .labelsHidden()
                .frame(width: 100)
            } else {
                DatePicker("Date", selection: $condition.dateValue, displayedComponents: .date)
                    .labelsHidden()
            }
        case .sizeBytes:
            TextField("Size", value: $condition.numberValue, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 70)
            Picker("Size Unit", selection: $condition.sizeUnit) {
                ForEach(ByteSizeUnit.allCases, id: \.self) { unit in
                    Text(unit.title).tag(unit)
                }
            }
            .labelsHidden()
            .frame(width: 70)
        case .subitemCount, .depth:
            TextField("Count", value: $condition.numberValue, format: .number)
                .textFieldStyle(.roundedBorder)
                .frame(width: 70)
        case .tags:
            if condition.operator == .hasTag || condition.operator == .doesNotHaveTag {
                TextField("Tag name", text: $condition.stringValue)
                    .textFieldStyle(.roundedBorder)
            }
        case .isDuplicate:
            EmptyView()
        }
    }
}

// MARK: - Action Row Editor

private struct RuleActionRowView: View {
    @Binding var action: RuleAction
    let allowPermanentDelete: Bool
    let canMoveUp: Bool
    let canMoveDown: Bool
    let onMoveUp: () -> Void
    let onMoveDown: () -> Void
    let onRemove: () -> Void

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack {
                    Text(action.kind.actionTypeName)
                        .font(.caption)
                        .fontWeight(.semibold)
                    Spacer()
                    Button("Move Up", systemImage: "chevron.up", action: onMoveUp)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .disabled(!canMoveUp)
                    Button("Move Down", systemImage: "chevron.down", action: onMoveDown)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                        .disabled(!canMoveDown)
                    Button("Remove", systemImage: "minus.circle", action: onRemove)
                        .labelStyle(.iconOnly)
                        .buttonStyle(.borderless)
                }
                detailEditor
            }
            .padding(4)
        }
    }

    @ViewBuilder
    private var detailEditor: some View {
        switch action.kind {
        case .autoCategorize(let config):
            autoCategorizeEditor(config)
        case .sortIntoSubfolder(let pattern, let conflict):
            VStack(alignment: .leading, spacing: 6) {
                patternField(pattern) { newPattern in
                    action.kind = .sortIntoSubfolder(pattern: newPattern, conflict: conflict)
                }
                conflictPicker(conflict) { newConflict in
                    action.kind = .sortIntoSubfolder(pattern: pattern, conflict: newConflict)
                }
            }
        case .move(let destination, let conflict):
            destinationEditor(destination: destination, conflict: conflict) { d, c in
                action.kind = .move(destination: d, conflict: c)
            }
        case .copy(let destination, let conflict):
            destinationEditor(destination: destination, conflict: conflict) { d, c in
                action.kind = .copy(destination: d, conflict: c)
            }
        case .rename(let pattern, let conflict):
            VStack(alignment: .leading, spacing: 6) {
                patternField(pattern) { newPattern in
                    action.kind = .rename(pattern: newPattern, conflict: conflict)
                }
                conflictPicker(conflict) { newConflict in
                    action.kind = .rename(pattern: pattern, conflict: newConflict)
                }
            }
        case .sortWithAI(let config):
            aiSortEditor(config)
        case .addTags(let tags):
            tagsField(tags) { action.kind = .addTags($0) }
        case .removeTags(let tags):
            tagsField(tags) { action.kind = .removeTags($0) }
        case .setTags(let tags):
            tagsField(tags) { action.kind = .setTags($0) }
        case .setColorLabel(let label):
            Picker("Finder label", selection: Binding(
                get: { label },
                set: { action.kind = .setColorLabel($0) }))
            {
                ForEach(FinderColorLabel.allCases, id: \.self) { color in
                    Text(color.title).tag(color)
                }
            }
        case .unarchive(let trashAfter):
            Toggle("Move archive to Trash after extracting", isOn: Binding(
                get: { trashAfter },
                set: { action.kind = .unarchive(trashArchiveAfter: $0) }))
        case .archive(let trashAfter):
            Toggle("Move original to Trash after archiving", isOn: Binding(
                get: { trashAfter },
                set: { action.kind = .archive(trashOriginalAfter: $0) }))
        case .runShortcut(let name):
            TextField("Shortcut name", text: Binding(
                get: { name },
                set: { action.kind = .runShortcut(name: $0) }))
                .textFieldStyle(.roundedBorder)
        case .runShellScript(let script):
            VStack(alignment: .leading, spacing: 4) {
                TextField("Shell script ($1 = file path)", text: Binding(
                    get: { script },
                    set: { action.kind = .runShellScript(script: $0) }), axis: .vertical)
                    .font(.system(.caption, design: .monospaced))
                    .textFieldStyle(.roundedBorder)
                    .lineLimit(2...5)
                Text("Receives file path as $1 and $TINYCAST_FILE_PATH.")
                    .font(.caption2)
                    .foregroundStyle(.secondary)
            }
        case .notify(let message):
            patternField(message) { action.kind = .notify(message: $0) }
        case .moveToTrash:
            Text("Moves matched items to Trash (undoable from Activity).")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .deletePermanently:
            Text(
                allowPermanentDelete
                    ? "Permanently deletes matched items without Trash."
                    : "Blocked until Permanent Delete is enabled in Folder Rules settings."
            )
            .font(.caption)
            .foregroundStyle(.red)
        case .openFile, .revealInFinder:
            EmptyView()
        }
    }

    private func autoCategorizeEditor(_ config: AutoCategorizeConfig) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text("Sorts files into PDFs, Spreadsheets, Documents, Images, Video, Audio, Archives, Presentations, Apps, and Code.")
                .font(.caption)
                .foregroundStyle(.secondary)
            Toggle("Organize Code into language subfolders (Code/Python, Code/Swift…)", isOn: Binding(
                get: { config.useCodeLanguageSubfolders },
                set: { value in
                    var next = config
                    next.useCodeLanguageSubfolders = value
                    action.kind = .autoCategorize(next)
                }))
            Toggle("Group inside {year}/{month} subfolders", isOn: Binding(
                get: { config.groupByYearMonth },
                set: { value in
                    var next = config
                    next.groupByYearMonth = value
                    action.kind = .autoCategorize(next)
                }))
            conflictPicker(config.conflict) { newConflict in
                var next = config
                next.conflict = newConflict
                action.kind = .autoCategorize(next)
            }
        }
    }

    private func aiSortEditor(_ config: AISortConfig) -> some View {
        let status = FolderAISortService.availabilityStatus()
        return VStack(alignment: .leading, spacing: 6) {
            if let message = status.message {
                Label(message, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
            } else {
                Label("Uses on-device Apple Intelligence (private, never leaves your Mac).", systemImage: "sparkles")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            TextField("Optional category hint (e.g. Taxes, Bank Statements, Work)", text: Binding(
                get: { config.instructionHint },
                set: { value in
                    var next = config
                    next.instructionHint = value
                    action.kind = .sortWithAI(next)
                }))
                .textFieldStyle(.roundedBorder)
            Toggle("Apply automatically without preview", isOn: Binding(
                get: { config.autoApply },
                set: { value in
                    var next = config
                    next.autoApply = value
                    action.kind = .sortWithAI(next)
                }))
            conflictPicker(config.conflict) { newConflict in
                var next = config
                next.conflict = newConflict
                action.kind = .sortWithAI(next)
            }
        }
    }

    private func destinationEditor(
        destination: String, conflict: ConflictPolicy,
        update: @escaping @MainActor (String, ConflictPolicy) -> Void
    ) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            HStack {
                TextField("Destination path", text: Binding(
                    get: { destination },
                    set: { update($0, conflict) }))
                    .textFieldStyle(.roundedBorder)
                Button("Choose…") {
                    let start = URL(filePath: (destination as NSString).expandingTildeInPath)
                    if let url = FolderPicker.choose(
                        message: String(localized: "Choose destination folder."), startingAt: start)
                    {
                        update((url.path as NSString).abbreviatingWithTildeInPath, conflict)
                    }
                }
            }
            conflictPicker(conflict) { update(destination, $0) }
        }
    }

    private func patternField(_ value: String, onChange: @escaping @MainActor (String) -> Void) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            TextField("Pattern", text: Binding(get: { value }, set: onChange))
                .textFieldStyle(.roundedBorder)
            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 4) {
                    ForEach(PatternTokenExpander.availableTokens, id: \.token) { tokenInfo in
                        Button {
                            onChange(value + tokenInfo.token)
                        } label: {
                            Text(verbatim: tokenInfo.token)
                        }
                        .buttonStyle(.bordered)
                        .controlSize(.mini)
                        .help(tokenInfo.label)
                    }
                }
            }
        }
    }

    private func tagsField(_ tags: [String], onChange: @escaping @MainActor ([String]) -> Void) -> some View {
        TextField(
            "Comma-separated tags (e.g. Finance, Important)",
            text: Binding(
                get: { tags.joined(separator: ", ") },
                set: { raw in
                    let parsed = raw
                        .split(separator: ",")
                        .map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }
                        .filter { !$0.isEmpty }
                    onChange(parsed)
                }))
            .textFieldStyle(.roundedBorder)
    }

    private func conflictPicker(
        _ conflict: ConflictPolicy, onChange: @escaping @MainActor (ConflictPolicy) -> Void
    ) -> some View {
        Picker("If file exists", selection: Binding(get: { conflict }, set: onChange)) {
            ForEach(ConflictPolicy.allCases, id: \.self) { policy in
                Text(policy.title).tag(policy)
            }
        }
    }
}
