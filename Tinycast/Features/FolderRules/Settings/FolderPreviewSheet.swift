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
            if isLoading { ProgressView().controlSize(.small) }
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
            .frame(maxWidth: .infinity, maxHeight: .infinity)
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
            List(previewItems) { item in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(item.fileName).fontWeight(.medium)
                        Text(item.ruleName)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Text(item.proposedDestination ?? item.actionSummary)
                        .font(.caption)
                        .foregroundStyle(item.isWarning ? Color.orange : Color.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }
            }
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
                            .padding(.leading, 16)
                    }
                }
                .padding(.vertical, 2)
            }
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
                .disabled(isLoading || previewItems.isEmpty)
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
        switch mode {
        case .folderDryRun:
            previewItems = await Task.detached(priority: .utility) {
                await FolderRulesRunner.previewFolder(folder)
            }.value
        case .deduplicate:
            dedupeGroups = await Task.detached(priority: .utility) {
                FolderRulesRunner.scanDuplicates(
                    in: folder.url, strategy: folder.hygiene.deduplicateStrategy)
            }.value
        }
        isLoading = false
    }
}
