import AppKit
import SwiftUI

enum FolderPreviewMode: Identifiable {
    case folderDryRun(WatchedFolder)
    case deduplicate(WatchedFolder)

    var id: String {
        switch self {
        case .folderDryRun(let folder): "dry-\(folder.id.uuidString)"
        case .deduplicate(let folder): "dedupe-\(folder.id.uuidString)"
        }
    }

    var folder: WatchedFolder {
        switch self {
        case .folderDryRun(let folder), .deduplicate(let folder): folder
        }
    }
}

/// Modal preview for full-folder dry runs and one-click deduplication inside Settings.
struct FolderPreviewSheet: View {
    @Environment(\.dismiss) private var dismiss

    let mode: FolderPreviewMode
    let onTrashDuplicates: (UUID?, String, [VerifiedDuplicateBatch]) -> Void
    let onRunFolder: (UUID) -> Void

    @State private var isLoading = true
    @State private var folderMissing = false
    @State private var previewItems: [RulePreviewItem] = []
    @State private var dedupeGroups: [DedupeGroup] = []

    var body: some View {
        VStack(spacing: 0) {
            header
            Divider()
            content
            Divider()
            footer
        }
        .frame(minWidth: 560, minHeight: 420)
        .task { await load() }
        .motionScope()
    }

    private var header: some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(titleText).font(.headline)
                Text(mode.folder.path)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
    }

    @ViewBuilder
    private var content: some View {
        if isLoading {
            VStack(spacing: Theme.Spacing.sm) {
                ProgressView()
                Text("Scanning \(mode.folder.name)…")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .appearsAfterLoadingGrace()
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .transition(.opacity)
        } else if folderMissing {
            ContentUnavailableView(
                "Folder Not Found",
                systemImage: "questionmark.folder",
                description: Text("This folder may have been moved, renamed or deleted."))
            .transition(.opacity)
        } else {
            switch mode {
            case .folderDryRun:
                dryRunList
            case .deduplicate:
                dedupeList
            }
        }
    }

    @ViewBuilder
    private var dryRunList: some View {
        if previewItems.isEmpty {
            ContentUnavailableView(
                "Nothing to Change",
                systemImage: "checkmark.circle",
                description: Text("No files in \(mode.folder.name) currently match your hygiene switches or rules."))
        } else {
            List {
                ForEach(groupedByRule, id: \.rule) { group in
                    Section(group.rule) {
                        ForEach(group.items) { item in
                            dryRunRow(item)
                        }
                    }
                }
            }
            .transition(.opacity)
        }
    }

    /// Hazel's Rule Status reads per rule, so the plan groups by rule in first-seen order.
    private var groupedByRule: [(rule: String, items: [RulePreviewItem])] {
        var order: [String] = []
        var buckets: [String: [RulePreviewItem]] = [:]
        for item in previewItems {
            if buckets[item.ruleName] == nil { order.append(item.ruleName) }
            buckets[item.ruleName, default: []].append(item)
        }
        return order.map { ($0, buckets[$0] ?? []) }
    }

    private func dryRunRow(_ item: RulePreviewItem) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            Text(item.fileName)
                .fontWeight(.medium)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer()
            Text(item.actionSummary)
                .font(.caption)
                .foregroundStyle(item.isWarning ? Color.orange : Color.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
            if let remaining = item.pendingDelaySeconds {
                Text("In \(RuleDelayPreset.formatRemaining(remaining))")
                    .font(.caption2.monospacedDigit())
                    .foregroundStyle(.orange)
                    .padding(.horizontal, 6)
                    .padding(.vertical, 1)
                    .background(Capsule().fill(Color.orange.opacity(0.14)))
            }
        }
        .contextMenu { revealButton(path: item.filePath) }
    }

    private func revealButton(path: String) -> some View {
        Button("Reveal in Finder", systemImage: "folder") {
            NSWorkspace.shared.activateFileViewerSelecting([URL(filePath: path)])
        }
    }

    @ViewBuilder
    private var dedupeList: some View {
        if dedupeGroups.isEmpty {
            ContentUnavailableView(
                "No Duplicates Found",
                systemImage: "checkmark.circle",
                description: Text("Every file in \(mode.folder.name) has unique content."))
        } else {
            List(dedupeGroups) { group in
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Label("Keep: \(group.keeper.fullName)", systemImage: "checkmark.circle.fill")
                            .fontWeight(.medium)
                            .foregroundStyle(.green)
                        Spacer()
                        Text(ByteCountFormatter.string(fromByteCount: group.reclaimableBytes, countStyle: .file))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    ForEach(group.duplicates, id: \.url) { duplicate in
                        Label("Trash: \(duplicate.fullName)", systemImage: "trash")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.leading, Theme.Spacing.xl)
                            .contextMenu { revealButton(path: duplicate.url.path) }
                    }
                }
                .padding(.vertical, Theme.Spacing.xxs)
                .contextMenu { revealButton(path: group.keeper.url.path) }
            }
            .transition(.opacity)
        }
    }

    private var footer: some View {
        HStack {
            summaryFooterText
            Spacer()
            Button("Close") { dismiss() }
                .keyboardShortcut(.cancelAction)
            switch mode {
            case .folderDryRun(let folder):
                Button("Run Folder Now") {
                    onRunFolder(folder.id)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isLoading || folderMissing || previewItems.isEmpty)
            case .deduplicate(let folder):
                let batches = dedupeGroups.map {
                    VerifiedDuplicateBatch(
                        keeperPath: $0.keeper.url.path,
                        expectedHash: $0.hash,
                        duplicatePaths: $0.duplicates.map(\.url.path))
                }
                let totalDuplicates = batches.reduce(0) { $0 + $1.duplicatePaths.count }
                Button("Move \(totalDuplicates) Duplicates to Trash") {
                    onTrashDuplicates(folder.id, folder.expandedPath, batches)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .disabled(isLoading || totalDuplicates == 0)
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
    }

    @ViewBuilder
    private var summaryFooterText: some View {
        switch mode {
        case .folderDryRun:
            Text("\(previewItems.count) planned actions")
                .font(.caption)
                .foregroundStyle(.secondary)
        case .deduplicate:
            let count = dedupeGroups.reduce(0) { $0 + $1.duplicates.count }
            let bytes = dedupeGroups.reduce(Int64(0)) { $0 + $1.reclaimableBytes }
            let formatted = ByteCountFormatter.string(fromByteCount: bytes, countStyle: .file)
            Text("\(count) duplicate files · \(formatted) reclaimable")
                .font(.caption)
                .foregroundStyle(.secondary)
        }
    }

    private var titleText: String {
        switch mode {
        case .folderDryRun(let folder): String(localized: "Preview — \(folder.name)")
        case .deduplicate(let folder): String(localized: "De-duplicate — \(folder.name)")
        }
    }

    private func load() async {
        isLoading = true
        let folder = mode.folder
        let exists = FileManager.default.fileExists(atPath: folder.expandedPath)
        var items: [RulePreviewItem] = []
        var groups: [DedupeGroup] = []
        switch mode {
        case .folderDryRun:
            items = await FolderRulesRunner.previewFolder(folder)
        case .deduplicate:
            groups = await Task.detached(priority: .utility) {
                FolderRulesRunner.scanDuplicates(
                    in: folder.url, strategy: folder.hygiene.deduplicateStrategy)
            }.value
        }
        guard !Task.isCancelled else { return }
        withAnimation(FolderRulesMotion.fade) {
            folderMissing = !exists
            previewItems = items
            dedupeGroups = groups
            isLoading = false
        }
    }
}
