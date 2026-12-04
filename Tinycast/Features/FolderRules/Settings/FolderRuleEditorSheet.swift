import AppKit
import SwiftUI

/// Folder Rules' own motion: reflow never bounces, and Reduce Motion turns movement into a cut.
enum FolderRulesMotion {
    static let reflowAnimation = Animation.smooth(duration: 0.26, extraBounce: 0)
    static let fade = Animation.easeOut(duration: Theme.Duration.enter)
    static let previewDebounce = Duration.milliseconds(250)

    static func reflow(reduceMotion: Bool) -> Animation? {
        reduceMotion ? nil : reflowAnimation
    }
}

enum FolderRulesMetrics {
    static let iconButton: CGFloat = 22
    static let attributeWidth: CGFloat = 140
    static let operatorWidth: CGFloat = 150
    static let previewLimit = 25
    static let maxGroupDepth = 3
}

/// The editors' small glyph buttons: hover lifts the ink, a press darkens and settles in place.
struct FolderRulesIconButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        FolderRulesIconButton(configuration: configuration)
    }
}

private struct FolderRulesIconButton: View {
    let configuration: ButtonStyleConfiguration
    @Environment(\.isEnabled) private var isEnabled
    @State private var isHovered = false

    var body: some View {
        configuration.label
            .labelStyle(.iconOnly)
            .foregroundStyle(isHovered && isEnabled ? HierarchicalShapeStyle.primary : .secondary)
            .frame(width: FolderRulesMetrics.iconButton, height: FolderRulesMetrics.iconButton)
            .contentShape(.rect)
            .opacity(isEnabled ? 1 : 0.35)
            .brightness(configuration.isPressed ? Theme.PressMotion.darken : 0)
            .pressScale(configuration.isPressed)
            .animation(.easeOut(duration: Theme.Duration.hover), value: isHovered)
            .onHover { isHovered = $0 }
    }
}

/// Hazel-style rule editor: a condition sentence, ordered actions, and a live read-only preview.
struct FolderRuleEditorSheet: View {
    @Environment(\.dismiss) private var dismiss
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    let folder: WatchedFolder
    let isNew: Bool
    let allowPermanentDelete: Bool
    let onSave: (FolderRule) -> Void
    var onSaveAndRun: ((FolderRule) -> Void)?

    @State private var rule: FolderRule
    @State private var previewItems: [RulePreviewItem] = []
    @State private var isPreviewing = false
    @State private var hasPreviewed = false
    @State private var folderMissing = false
    @State private var testFile: URL?
    @State private var verdicts: [UUID: Bool]?
    @State private var refreshCount = 0

    init(
        folder: WatchedFolder,
        initialRule: FolderRule,
        isNew: Bool,
        allowPermanentDelete: Bool,
        onSave: @escaping (FolderRule) -> Void,
        onSaveAndRun: ((FolderRule) -> Void)? = nil
    ) {
        self.folder = folder
        self.isNew = isNew
        self.allowPermanentDelete = allowPermanentDelete
        self.onSave = onSave
        self.onSaveAndRun = onSaveAndRun
        _rule = State(initialValue: initialRule)
    }

    private var currentIssue: RuleIssue? {
        rule.firstIssue(allowPermanentDelete: allowPermanentDelete)
    }

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxl) {
                    metadataSection
                    conditionsSection
                    actionsSection
                    livePreviewSection
                }
                .padding(Theme.Spacing.xxl)
            }
            Divider()
            footer
        }
        .frame(minWidth: 720, minHeight: 600)
        .task(id: PreviewKey(rule: rule, testFile: testFile, refreshCount: refreshCount)) {
            await refresh(rule: rule, testFile: testFile)
        }
        .motionScope()
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.md) {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                (isNew ? Text("New Rule") : Text("Edit Rule"))
                    .font(.headline)
                Label(folder.path, systemImage: "folder")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            Spacer()
        }
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.md)
    }

    private var metadataSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.lg) {
                TextField("Rule name", text: $rule.name)
                    .textFieldStyle(.roundedBorder)
                Toggle("Enabled", isOn: $rule.isEnabled)
                Toggle("Continue matching rules", isOn: $rule.continueMatching)
                    .help("Let later rules also act on files this rule matches.")
            }
            HStack(spacing: Theme.Spacing.md) {
                Label("Run timing", systemImage: "clock")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                Picker(selection: Binding(
                    get: { RuleDelayPreset.nearest(for: rule.delaySeconds) },
                    set: { rule.delaySeconds = $0.rawValue }
                )) {
                    ForEach(RuleDelayPreset.allCases) { preset in
                        Text(preset.title).tag(preset)
                    }
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .frame(width: 170)
                Text(
                    rule.delaySeconds > 0
                        ? "Waits after a file is added or modified before running automatically."
                        : "Acts as soon as a matching file finishes writing."
                )
                .font(.caption)
                .foregroundStyle(.secondary)
            }
        }
    }

    private func sectionTitle(_ title: LocalizedStringKey) -> some View {
        Text(title)
            .font(.subheadline)
            .fontWeight(.semibold)
    }

    // MARK: Conditions

    private var conditionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                sectionTitle("Conditions")
                Spacer()
                testControl
            }
            .frame(minHeight: FolderRulesMetrics.iconButton)
            ConditionGroupEditorView(
                group: $rule.conditionGroup, depth: 0, verdicts: verdicts, onRemoveGroup: nil)
        }
    }

    @ViewBuilder
    private var testControl: some View {
        if let testFile {
            HStack(spacing: Theme.Spacing.xs) {
                VerdictMark(matched: verdicts?[rule.conditionGroup.id])
                Text(testHeadline(for: testFile))
                    .font(.callout)
                    .lineLimit(1)
                    .truncationMode(.middle)
                Button("Stop Testing", systemImage: "xmark") {
                    withAnimation(FolderRulesMotion.fade) { self.testFile = nil }
                }
                .buttonStyle(FolderRulesIconButtonStyle())
                .help("Stop Testing")
            }
            .transition(.opacity)
        } else {
            Button("Test a File…", systemImage: "checklist") { chooseTestFile() }
                .buttonStyle(.borderless)
                .help("Check each condition against one file. Nothing is changed.")
                .transition(.opacity)
        }
    }

    private func testHeadline(for url: URL) -> String {
        let name = url.lastPathComponent
        guard let verdicts else {
            return isPreviewing
                ? name : String(localized: "Couldn’t read “\(name)”")
        }
        return verdicts[rule.conditionGroup.id] == true
            ? String(localized: "Matches “\(name)”")
            : String(localized: "Doesn’t match “\(name)”")
    }

    private func chooseTestFile() {
        let panel = NSOpenPanel()
        panel.canChooseFiles = true
        panel.canChooseDirectories = true
        panel.allowsMultipleSelection = false
        panel.directoryURL = folder.url
        panel.prompt = String(localized: "Test")
        panel.message = String(localized: "Choose an item in \(folder.name) to check against each condition.")
        guard panel.runModal() == .OK, let url = panel.url else { return }
        withAnimation(FolderRulesMotion.fade) { testFile = url }
    }

    // MARK: Actions

    private var actionsSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack {
                sectionTitle("Do the following")
                Spacer()
                addActionMenu
            }

            if rule.actions.isEmpty {
                Text("Add at least one action.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .padding(.vertical, Theme.Spacing.sm)
                    .transition(.opacity)
            }
            ForEach($rule.actions) { $action in
                RuleActionRowView(
                    action: $action,
                    allowPermanentDelete: allowPermanentDelete,
                    canMoveUp: action.id != rule.actions.first?.id,
                    canMoveDown: action.id != rule.actions.last?.id,
                    onMove: { offset in moveAction(id: action.id, by: offset) },
                    onRemove: { removeAction(id: action.id) })
                .transition(.opacity)
            }
        }
    }

    private func appendAction(_ kind: RuleActionKind) {
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            rule.actions.append(RuleAction(kind: kind))
        }
    }

    private func moveAction(id: UUID, by offset: Int) {
        guard let index = rule.actions.firstIndex(where: { $0.id == id }),
            rule.actions.indices.contains(index + offset)
        else { return }
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            rule.actions.swapAt(index, index + offset)
        }
    }

    private func removeAction(id: UUID) {
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            rule.actions.removeAll { $0.id == id }
        }
    }

    private func actionItem(_ title: LocalizedStringKey, _ kind: RuleActionKind) -> some View {
        Button(title, systemImage: kind.symbolName) { appendAction(kind) }
    }

    private var addActionMenu: some View {
        Menu("Add Action", systemImage: "plus") {
            actionItem("Smart Auto-Categorize", .autoCategorize(AutoCategorizeConfig()))
            actionItem(
                "Sort into Subfolder…",
                .sortIntoSubfolder(pattern: "{kind}/{year}/{month}", conflict: .throwAwayIfIdentical))
            actionItem("Sort with Apple Intelligence…", .sortWithAI(AISortConfig()))
            Divider()
            actionItem("Move to Folder…", .move(destination: "~/Documents", conflict: .renameWithCounter))
            actionItem("Copy to Folder…", .copy(destination: "~/Documents", conflict: .renameWithCounter))
            actionItem(
                "Rename with Pattern…",
                .rename(pattern: "{dateAdded:yyyy-MM-dd} {name}", conflict: .renameWithCounter))
            Divider()
            actionItem("Add Tags…", .addTags(["Processed"]))
            actionItem("Remove Tags…", .removeTags([]))
            actionItem("Set Tags…", .setTags([]))
            actionItem("Set Color Label…", .setColorLabel(.blue))
            Divider()
            actionItem("Unarchive", .unarchive(trashArchiveAfter: true))
            actionItem("Archive as ZIP", .archive(trashOriginalAfter: false))
            actionItem("Run Apple Shortcut…", .runShortcut(name: ""))
            actionItem("Run Shell Script…", .runShellScript(script: ""))
            Divider()
            actionItem("Open File", .openFile)
            actionItem("Reveal in Finder", .revealInFinder)
            actionItem("Show Notification…", .notify(message: "Organized {name}"))
            Divider()
            actionItem("Move to Trash", .moveToTrash)
            if allowPermanentDelete {
                Button(
                    "Delete Permanently", systemImage: RuleActionKind.deletePermanently.symbolName,
                    role: .destructive
                ) {
                    appendAction(.deletePermanently)
                }
            }
        }
        .fixedSize()
    }

    // MARK: Preview

    private var livePreviewSection: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
            HStack(spacing: Theme.Spacing.sm) {
                sectionTitle("Live Preview (Read-Only)")
                Spacer()
                ProgressView()
                    .controlSize(.small)
                    .hidden()
                    .overlay {
                        if isPreviewing {
                            ProgressView().controlSize(.small).appearsAfterLoadingGrace()
                        }
                    }
                Text("\(previewItems.count) matching items")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .monospacedDigit()
                    .contentTransition(.numericText())
                Button("Refresh") { refreshCount += 1 }
                    .buttonStyle(.borderless)
            }

            GroupBox {
                previewContent
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .padding(Theme.Spacing.xs)
            }
        }
    }

    @ViewBuilder
    private var previewContent: some View {
        if folderMissing {
            Label("Folder Not Found", systemImage: "questionmark.folder")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else if previewItems.isEmpty, isPreviewing {
            Text("Scanning \(folder.name)…")
                .font(.caption)
                .foregroundStyle(.secondary)
                .appearsAfterLoadingGrace()
        } else if previewItems.isEmpty {
            Text("No files in \(folder.name) currently match this rule.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                ForEach(previewItems.prefix(FolderRulesMetrics.previewLimit)) { item in
                    previewRow(item)
                }
                if previewItems.count > FolderRulesMetrics.previewLimit {
                    Text("Showing first 25 of \(previewItems.count) matches.")
                        .font(.caption2)
                        .foregroundStyle(.secondary)
                }
            }
        }
    }

    private func previewRow(_ item: RulePreviewItem) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: Theme.Spacing.sm) {
            Text(item.fileName)
                .font(.caption)
                .fontWeight(.medium)
                .lineLimit(1)
                .truncationMode(.middle)
            Image(systemName: "arrow.right")
                .font(.caption2)
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text(item.actionSummary)
                .font(.caption)
                .foregroundStyle(item.isWarning ? Color.orange : Color.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: 0)
            if let remaining = item.pendingDelaySeconds {
                Text("In \(RuleDelayPreset.formatRemaining(remaining))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.orange.opacity(0.14)))
            }
        }
        .contentShape(.rect)
        .contextMenu {
            Button("Test This File", systemImage: "checklist") {
                withAnimation(FolderRulesMotion.fade) { testFile = URL(filePath: item.filePath) }
            }
            Button("Reveal in Finder", systemImage: "folder") {
                NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: item.filePath)])
            }
        }
    }

    // MARK: Footer

    private var footer: some View {
        HStack(spacing: Theme.Spacing.md) {
            if let issue = currentIssue {
                Label {
                    Text(issue.message)
                } icon: {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                }
                .font(.callout)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .transition(.opacity)
            }
            Spacer()
            Button("Cancel") { dismiss() }
                .keyboardShortcut(.cancelAction)
            if let onSaveAndRun {
                Button("Save & Run Now") {
                    var trimmed = rule
                    trimmed.name = trimmed.name.trimmingCharacters(in: .whitespacesAndNewlines)
                    if trimmed.name.isEmpty { trimmed.name = String(localized: "Untitled Rule") }
                    onSaveAndRun(trimmed)
                    dismiss()
                }
                .disabled(currentIssue != nil)
            }
            Button("Save Rule") {
                var trimmed = rule
                trimmed.name = trimmed.name.trimmingCharacters(in: .whitespacesAndNewlines)
                if trimmed.name.isEmpty { trimmed.name = String(localized: "Untitled Rule") }
                onSave(trimmed)
                dismiss()
            }
            .keyboardShortcut(.defaultAction)
            .disabled(currentIssue != nil)
        }
        .animation(FolderRulesMotion.fade, value: currentIssue)
        .padding(.horizontal, Theme.Spacing.xxl)
        .padding(.vertical, Theme.Spacing.md)
    }

    private func refresh(rule draft: FolderRule, testFile: URL?) async {
        if hasPreviewed {
            try? await Task.sleep(for: FolderRulesMotion.previewDebounce)
            guard !Task.isCancelled else { return }
        }
        isPreviewing = true
        let target = folder
        let exists = FileManager.default.fileExists(atPath: target.expandedPath)
        async let matches = FolderRulesRunner.previewRule(draft, in: target)
        async let explanation = Task.detached(priority: .utility) {
            testFile.flatMap { FolderRulesRunner.explainRule(draft, fileURL: $0, in: target) }
        }.value
        let (items, found) = await (matches, explanation)
        guard !Task.isCancelled else { return }
        hasPreviewed = true
        withAnimation(FolderRulesMotion.fade) {
            folderMissing = !exists
            previewItems = items
            verdicts = found
            isPreviewing = false
        }
    }
}

private struct PreviewKey: Equatable {
    var rule: FolderRule
    var testFile: URL?
    var refreshCount: Int
}

/// A tested condition's verdict, in Hazel's green check and red cross.
private struct VerdictMark: View {
    let matched: Bool?

    var body: some View {
        Image(systemName: symbol)
            .foregroundStyle(tint)
            .contentTransition(.symbolEffect(.replace))
            .accessibilityLabel(label)
    }

    private var symbol: String {
        switch matched {
        case true?: "checkmark.circle.fill"
        case false?: "xmark.circle.fill"
        case nil: "circle.dashed"
        }
    }

    private var tint: Color {
        switch matched {
        case true?: .green
        case false?: .red
        case nil: .secondary
        }
    }

    private var label: Text {
        switch matched {
        case true?: Text("Matches")
        case false?: Text("Doesn’t match")
        case nil: Text("Not tested")
        }
    }
}

private struct IssueMark: View {
    let issue: RuleIssue

    var body: some View {
        Image(systemName: "exclamationmark.triangle.fill")
            .foregroundStyle(.orange)
            .help(issue.message)
            .accessibilityLabel(issue.message)
            .transition(.opacity)
    }
}

extension RuleActionKind {
    var symbolName: String {
        switch self {
        case .autoCategorize: "wand.and.stars"
        case .sortIntoSubfolder: "folder.badge.gearshape"
        case .sortWithAI: "sparkles"
        case .move: "folder"
        case .copy: "doc.on.doc"
        case .rename: "character.cursor.ibeam"
        case .addTags, .setTags: "tag"
        case .removeTags: "tag.slash"
        case .setColorLabel: "paintpalette"
        case .moveToTrash: "trash"
        case .deletePermanently: "xmark.bin"
        case .unarchive: "archivebox"
        case .archive: "doc.zipper"
        case .runShortcut: "square.stack.3d.up"
        case .runShellScript: "terminal"
        case .openFile: "arrow.up.forward.app"
        case .revealInFinder: "magnifyingglass"
        case .notify: "bell"
        }
    }
}

// MARK: - Recursive Condition Group Editor

private struct ConditionGroupEditorView: View {
    @Binding var group: RuleConditionGroup
    let depth: Int
    let verdicts: [UUID: Bool]?
    let onRemoveGroup: (() -> Void)?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                header
                ForEach($group.items) { $item in
                    itemRow($item)
                        .transition(.opacity)
                }
                if group.items.isEmpty {
                    Button("Add Condition", systemImage: "plus") { insert(after: nil) }
                        .buttonStyle(.borderless)
                }
            }
            .padding(Theme.Spacing.xs)
        }
    }

    private var header: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if let verdicts, depth > 0 {
                VerdictMark(matched: verdicts[group.id])
                    .transition(.opacity)
            }
            Text("If")
            Picker("Match Mode", selection: $group.matchMode) {
                ForEach(ConditionMatchMode.allCases, id: \.self) { mode in
                    Text(mode.title).tag(mode)
                }
            }
            .labelsHidden()
            .fixedSize()
            Text("of the following conditions are met:")
            Spacer(minLength: 0)
            if let onRemoveGroup {
                Button("Remove Group", systemImage: "minus.circle", action: onRemoveGroup)
                    .buttonStyle(FolderRulesIconButtonStyle())
                    .help("Remove Group")
            }
        }
    }

    @ViewBuilder
    private func itemRow(_ item: Binding<RuleConditionItem>) -> some View {
        let id = item.wrappedValue.id
        switch item.wrappedValue {
        case .condition(let condition):
            ConditionRowView(
                condition: Binding(
                    get: {
                        if case .condition(let current) = item.wrappedValue { return current }
                        return condition
                    },
                    set: { item.wrappedValue = .condition($0) }),
                isTesting: verdicts != nil,
                verdict: verdicts?[id],
                canRemove: onRemoveGroup != nil || group.items.count > 1,
                canAddGroup: depth + 1 < FolderRulesMetrics.maxGroupDepth,
                onAdd: { insert(after: id) },
                onAddGroup: { insert(after: id, asGroup: true) },
                onRemove: { remove(id: id) })
        case .group(let nested):
            ConditionGroupEditorView(
                group: Binding(
                    get: {
                        if case .group(let current) = item.wrappedValue { return current }
                        return nested
                    },
                    set: { item.wrappedValue = .group($0) }),
                depth: depth + 1,
                verdicts: verdicts,
                onRemoveGroup: { remove(id: id) })
        }
    }

    /// Option-click nests a group, as in Hazel; a plain click adds a sibling condition.
    private func insert(after id: UUID?, asGroup: Bool = false) {
        let wantsGroup = (asGroup || NSEvent.modifierFlags.contains(.option))
            && depth + 1 < FolderRulesMetrics.maxGroupDepth
        let item: RuleConditionItem = wantsGroup
            ? .group(RuleConditionGroup(matchMode: .any, items: [.condition(Self.newCondition())]))
            : .condition(Self.newCondition())
        let index = id.flatMap { id in group.items.firstIndex { $0.id == id } }.map { $0 + 1 }
            ?? group.items.endIndex
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            group.items.insert(item, at: index)
        }
    }

    private func remove(id: UUID) {
        if group.items.count == 1, let onRemoveGroup {
            onRemoveGroup()
            return
        }
        withAnimation(FolderRulesMotion.reflow(reduceMotion: reduceMotion)) {
            group.items.removeAll { $0.id == id }
        }
    }

    /// Starts blank so the row asks for a value instead of silently matching every file.
    private static func newCondition() -> RuleCondition {
        RuleCondition(attribute: .name, operator: .contains)
    }
}

private struct ConditionRowView: View {
    @Binding var condition: RuleCondition
    let isTesting: Bool
    let verdict: Bool?
    let canRemove: Bool
    let canAddGroup: Bool
    let onAdd: () -> Void
    let onAddGroup: () -> Void
    let onRemove: () -> Void

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if isTesting {
                VerdictMark(matched: verdict)
                    .transition(.opacity)
            }
            Picker("Attribute", selection: $condition.attribute) {
                ForEach(ConditionAttribute.allCases, id: \.self) { attr in
                    Text(attr.title).tag(attr)
                }
            }
            .labelsHidden()
            .frame(width: FolderRulesMetrics.attributeWidth)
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
            .frame(width: FolderRulesMetrics.operatorWidth)

            valueEditor

            Spacer(minLength: 0)

            if let issue = condition.issue {
                IssueMark(issue: issue)
            }
            Button("Remove Condition", systemImage: "minus.circle", action: onRemove)
                .buttonStyle(FolderRulesIconButtonStyle())
                .disabled(!canRemove)
                .help("Remove Condition")
            Button("Add Condition", systemImage: "plus.circle", action: onAdd)
                .buttonStyle(FolderRulesIconButtonStyle())
                .help("Add a condition. Option-click to add a group.")
                .contextMenu {
                    Button("Add Condition", systemImage: "plus", action: onAdd)
                    Button("Add Group", systemImage: "plus.square.on.square", action: onAddGroup)
                        .disabled(!canAddGroup)
                }
        }
        .animation(FolderRulesMotion.fade, value: condition.issue)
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
    let onMove: (Int) -> Void
    let onRemove: () -> Void

    var body: some View {
        let issue = action.kind.issue(allowPermanentDelete: allowPermanentDelete)
        GroupBox {
            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                HStack(spacing: Theme.Spacing.sm) {
                    Label(action.kind.actionTypeName, systemImage: action.kind.symbolName)
                        .font(.callout)
                        .fontWeight(.semibold)
                    if let issue {
                        IssueMark(issue: issue)
                    }
                    Spacer()
                    Button("Move Up", systemImage: "chevron.up") { onMove(-1) }
                        .buttonStyle(FolderRulesIconButtonStyle())
                        .disabled(!canMoveUp)
                        .help("Move Up")
                    Button("Move Down", systemImage: "chevron.down") { onMove(1) }
                        .buttonStyle(FolderRulesIconButtonStyle())
                        .disabled(!canMoveDown)
                        .help("Move Down")
                    Button("Remove", systemImage: "minus.circle", action: onRemove)
                        .buttonStyle(FolderRulesIconButtonStyle())
                        .help("Remove")
                }
                detailEditor
            }
            .padding(Theme.Spacing.xs)
        }
        .animation(FolderRulesMotion.fade, value: issue)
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
