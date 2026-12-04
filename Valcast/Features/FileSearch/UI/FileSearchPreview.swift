import AppKit
import ImageIO
import SwiftUI

struct FileSearchPreview: View {

    @Environment(\.metrics) private var metrics
    let result: FileSearchResult?
    var query: String = ""
    var onQuickLook: ((FileSearchResult) -> Void)?
    var onEnterFolder: ((URL) -> Void)?

    var body: some View {
        if let result {
            VStack(alignment: .leading, spacing: 0) {
                // Sized before the block below it, which then scrolls in whatever is left.
                FileSearchPreviewStage(
                    result: result,
                    onQuickLook: { onQuickLook?(result) },
                    onEnterFolder: onEnterFolder
                )
                .aspectRatio(Theme.Size.previewAspectRatio, contentMode: .fit)
                .frame(maxWidth: .infinity)
                .layoutPriority(1)
                ScrollView {
                    VStack(alignment: .leading, spacing: 0) {
                        if result.matchKind == .content, !query.isEmpty {
                            ContentSnippetSection(result: result, query: query)
                        }
                        FileSearchInfoSection(result: result)
                    }
                }
                .hideNativeScrollers()
                .thinScrollbar()
            }
            .padding(.horizontal, metrics.spacing.xl)
        } else {
            Color.clear
        }
    }
}

/// Highlighted excerpt showing where a Spotlight content match occurred.
private struct ContentSnippetSection: View {
    @Environment(\.metrics) private var metrics
    let result: FileSearchResult
    let query: String
    @State private var snippet: ContentMatchSnippet?

    var body: some View {
        Group {
            if let snippet {
                VStack(alignment: .leading, spacing: metrics.spacing.xs) {
                    HStack {
                        Text("Matched Snippet")
                            .font(metrics.typography.sectionHeader)
                            .foregroundStyle(.secondary)
                        Spacer()
                        if let location = snippet.locationLabel {
                            Text(location)
                                .font(.system(size: 10.5, weight: .medium))
                                .foregroundStyle(.tertiary)
                        }
                    }
                    Text(highlighted(snippet.text, token: snippet.matchedToken))
                        .font(.system(size: 11.5, design: .monospaced))
                        .lineLimit(4)
                        .textSelection(.enabled)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .padding(metrics.spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                                .fill(Theme.Colors.cardFill)
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                                .strokeBorder(Theme.Colors.cardStroke, lineWidth: 0.5)
                        )
                }
                .padding(.top, metrics.spacing.md)
            }
        }
        .task(id: "\(result.id)|\(query)") {
            snippet = nil
            let url = result.url
            let currentQuery = query
            let loaded = await Task.detached(priority: .userInitiated) {
                ContentMatchSnippet.extract(from: url, query: currentQuery)
            }.value
            guard !Task.isCancelled else { return }
            snippet = loaded
        }
    }

    private func highlighted(_ text: String, token: String) -> AttributedString {
        var attributed = AttributedString(text)
        var searchStart = attributed.startIndex
        while searchStart < attributed.endIndex,
              let range = attributed[searchStart...].range(of: token, options: .caseInsensitive)
        {
            attributed[range].backgroundColor = Color.accentColor.opacity(0.25)
            attributed[range].foregroundColor = .primary
            attributed[range].inlinePresentationIntent = .stronglyEmphasized
            searchStart = range.upperBound
        }
        return attributed
    }
}

/// Shared async metadata gathered off the main actor for both the side preview and Quick Look.
struct FileMetadataSnapshot: Equatable, Sendable {
    var typeName: String?
    var bytes: Int?
    var dimensions: String?
    var itemCount: Int?
    var created: Date?
    var modified: Date?

    @MainActor static let stampFormatter: DateFormatter = {
        let formatter = DateFormatter()
        formatter.dateStyle = .medium
        formatter.timeStyle = .short
        formatter.doesRelativeDateFormatting = true
        return formatter
    }()

    nonisolated static func load(for url: URL, isDirectory: Bool) -> Self {
        let values = try? url.resourceValues(forKeys: [
            .contentTypeKey, .fileSizeKey, .creationDateKey, .contentModificationDateKey
        ])
        let typeName = values?.contentType?.localizedDescription.map { name in
            name.prefix(1).localizedUppercase + name.dropFirst()
        }
        var dimensions: String?
        if !isDirectory,
           let contentType = values?.contentType,
           contentType.conforms(to: .image),
           let source = CGImageSourceCreateWithURL(url as CFURL, nil),
           let props = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any],
           let width = props[kCGImagePropertyPixelWidth] as? Int,
           let height = props[kCGImagePropertyPixelHeight] as? Int,
           width > 0, height > 0
        {
            dimensions = "\(width) × \(height)"
        }
        var itemCount: Int?
        if isDirectory {
            let contents = try? FileManager.default.contentsOfDirectory(
                at: url, includingPropertiesForKeys: nil, options: [.skipsHiddenFiles])
            itemCount = contents?.count
        }
        return Self(
            typeName: typeName,
            bytes: isDirectory ? nil : values?.fileSize,
            dimensions: dimensions,
            itemCount: itemCount,
            created: values?.creationDate,
            modified: values?.contentModificationDate)
    }

    /// Compact one-line summary for the Quick Look header (e.g. "PDF document · 1.4 MB · Today at 3:12 PM").
    @MainActor func summary(isDirectory: Bool) -> String {
        var parts: [String] = []
        if let typeName { parts.append(typeName) }
        if isDirectory, let itemCount {
            parts.append(itemCount == 1 ? String(localized: "1 item") : String(localized: "\(itemCount) items"))
        } else if let bytes {
            parts.append(Int64(bytes).formatted(.byteCount(style: .file)))
        }
        if let dimensions {
            parts.append(dimensions)
        }
        if let modified {
            parts.append(Self.stampFormatter.string(from: modified))
        }
        return parts.joined(separator: "  ·  ")
    }
}

/// Immediate directory contents shown inside both the side preview and Quick Look for folders.
struct FolderContentsPreviewView: View {
    struct Entry: Identifiable, Sendable {
        let id: String
        let url: URL
        let name: String
        let isDirectory: Bool
        let size: Int?
    }

    @Environment(\.metrics) private var metrics
    let folderURL: URL
    let maxRows: Int
    var onOpenFolder: ((URL) -> Void)?
    var onOpenFile: ((URL) -> Void)?

    @State private var entries: [Entry] = []
    @State private var totalCount = 0
    @State private var loaded = false

    var body: some View {
        Group {
            if !loaded {
                ProgressView()
                    .controlSize(.small)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if entries.isEmpty {
                VStack(spacing: metrics.spacing.xs) {
                    Image(systemName: "folder")
                        .font(.system(size: 28))
                        .symbolRenderingMode(.hierarchical)
                        .foregroundStyle(.tertiary)
                    Text("Empty Folder")
                        .font(metrics.typography.keyCap)
                        .foregroundStyle(.secondary)
                }
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(spacing: 1) {
                        ForEach(entries) { entry in
                            Button {
                                if entry.isDirectory {
                                    onOpenFolder?(entry.url)
                                } else {
                                    onOpenFile?(entry.url)
                                }
                            } label: {
                                HStack(spacing: metrics.spacing.sm) {
                                    Image(nsImage: NSWorkspace.shared.icon(forFile: entry.id))
                                        .resizable()
                                        .interpolation(.high)
                                        .frame(width: 16, height: 16)
                                    Text(entry.name)
                                        .font(metrics.typography.keyCap)
                                        .lineLimit(1)
                                        .truncationMode(.middle)
                                    Spacer(minLength: metrics.spacing.sm)
                                    if entry.isDirectory {
                                        Text("Folder")
                                            .font(.system(size: 11))
                                            .foregroundStyle(.tertiary)
                                    } else if let size = entry.size {
                                        Text(Int64(size).formatted(.byteCount(style: .file)))
                                            .font(.system(size: 11).monospacedDigit())
                                            .foregroundStyle(.tertiary)
                                    }
                                }
                                .padding(.horizontal, metrics.spacing.sm)
                                .padding(.vertical, 4)
                                .contentShape(Rectangle())
                            }
                            .buttonStyle(.plain)
                        }
                        if totalCount > entries.count {
                            Text("+\(totalCount - entries.count) more items")
                                .font(.system(size: 11))
                                .foregroundStyle(.tertiary)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.horizontal, metrics.spacing.sm)
                                .padding(.top, 4)
                        }
                    }
                    .padding(metrics.spacing.sm)
                }
                .hideNativeScrollers()
                .thinScrollbar()
            }
        }
        .background(Theme.Colors.cardFill)
        .task(id: folderURL) {
            loaded = false
            let url = folderURL
            let limit = maxRows
            let result = await Task.detached(priority: .userInitiated) {
                Self.loadEntries(in: url, limit: limit)
            }.value
            guard !Task.isCancelled else { return }
            entries = result.entries
            totalCount = result.total
            loaded = true
        }
    }

    private nonisolated static func loadEntries(
        in folder: URL, limit: Int
    ) -> (entries: [Entry], total: Int) {
        let keys: [URLResourceKey] = [.isDirectoryKey, .isPackageKey, .fileSizeKey, .contentModificationDateKey]
        guard let urls = try? FileManager.default.contentsOfDirectory(
            at: folder, includingPropertiesForKeys: keys, options: [.skipsHiddenFiles])
        else { return ([], 0) }

        var raw: [(entry: Entry, modified: Date)] = []
        raw.reserveCapacity(urls.count)
        for url in urls {
            let values = try? url.resourceValues(forKeys: Set(keys))
            let isDir = (values?.isDirectory ?? false) && !(values?.isPackage ?? false)
            let modified = values?.contentModificationDate ?? .distantPast
            raw.append((
                Entry(
                    id: url.path,
                    url: url,
                    name: url.lastPathComponent,
                    isDirectory: isDir,
                    size: isDir ? nil : values?.fileSize),
                modified
            ))
        }
        raw.sort { lhs, rhs in
            if lhs.entry.isDirectory != rhs.entry.isDirectory {
                return lhs.entry.isDirectory
            }
            if lhs.modified != rhs.modified {
                return lhs.modified > rhs.modified
            }
            return lhs.entry.name.localizedStandardCompare(rhs.entry.name) == .orderedAscending
        }
        return (Array(raw.prefix(limit).map(\.entry)), raw.count)
    }
}

/// The file itself. One surface, held across selections: QuickLook renders a swap in about 8 ms.
private struct FileSearchPreviewStage: View {

    @Environment(\.metrics) private var metrics
    @Environment(PaletteState.self) private var palette
    let result: FileSearchResult
    let onQuickLook: () -> Void
    var onEnterFolder: ((URL) -> Void)?
    @State private var hovered = false

    private var card: RoundedRectangle {
        RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
    }

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            stage
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            if hovered {
                Button(action: onQuickLook) {
                    HStack(spacing: 4) {
                        Image(systemName: "eye")
                            .font(.system(size: 11, weight: .medium))
                        Text("Quick Look")
                            .font(.system(size: 11, weight: .medium))
                        KeyCapChip(text: "⌘Y", style: .outline, scale: .compact)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .glassEffect(.regular.interactive(), in: Capsule())
                }
                .buttonStyle(.plain)
                .padding(8)
                .transition(.opacity)
            }
        }
        .padding(.top, metrics.spacing.xl)
        .onHover { hovered = $0 }
        .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
    }

    /// Unmounting is the teardown: an ordered-out panel keeps its tree.
    @ViewBuilder private var stage: some View {
        if result.isDirectory {
            FolderContentsPreviewView(
                folderURL: result.url,
                maxRows: 12,
                onOpenFolder: onEnterFolder
            )
            .clipShape(card)
            .overlay(card.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        } else if palette.isVisible {
            FileSearchSurface(url: result.url)
                .clipShape(card)
                .overlay(card.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        } else {
            Color.clear
        }
    }
}

/// The "Information" block; every disk read is gathered once, off the main actor.
private struct FileSearchInfoSection: View {

    @Environment(\.metrics) private var metrics
    let result: FileSearchResult
    @State private var details = FileMetadataSnapshot()

    private struct InfoRow: Identifiable {
        let label: String
        let value: String
        var id: String { label }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: metrics.spacing.sm) {
            Text("Information")
                .font(metrics.typography.sectionHeader)
                .foregroundStyle(.secondary)
            VStack(spacing: 0) {
                let rows = self.rows
                ForEach(rows) { row in
                    if row.id != rows.first?.id { Divider() }
                    HStack(spacing: metrics.spacing.sm) {
                        Text(row.label).foregroundStyle(.secondary)
                        Spacer(minLength: metrics.spacing.lg)
                        Text(row.value)
                            .lineLimit(1)
                            .truncationMode(.middle)
                            .textSelection(.enabled)
                    }
                    .font(metrics.typography.keyCap)
                    .padding(.vertical, metrics.spacing.xs)
                }
            }
        }
        .padding(.vertical, metrics.spacing.md)
        .task(id: result.id) { await loadDetails() }
    }

    private var rows: [InfoRow] {
        var rows = [
            InfoRow(label: String(localized: "Name"), value: result.name),
            InfoRow(label: String(localized: "Where"), value: result.parentPath),
            InfoRow(
                label: String(localized: "Type"),
                value: details.typeName
                    ?? (result.isDirectory ? String(localized: "Folder") : String(localized: "File")))
        ]
        if result.matchKind == .content {
            rows.append(
                InfoRow(
                    label: String(localized: "Matched"),
                    value: String(localized: "File Content")))
        }
        if let itemCount = details.itemCount {
            rows.append(
                InfoRow(
                    label: String(localized: "Items"),
                    value: itemCount == 1
                        ? String(localized: "1 item")
                        : String(localized: "\(itemCount) items")))
        }
        if let bytes = details.bytes {
            rows.append(
                InfoRow(
                    label: String(localized: "Size"),
                    value: Int64(bytes).formatted(.byteCount(style: .file))))
        }
        if let dimensions = details.dimensions {
            rows.append(InfoRow(label: String(localized: "Dimensions"), value: dimensions))
        }
        if let created = details.created {
            rows.append(
                InfoRow(
                    label: String(localized: "Created"),
                    value: FileMetadataSnapshot.stampFormatter.string(from: created)))
        }
        if let modified = details.modified {
            rows.append(
                InfoRow(
                    label: String(localized: "Modified"),
                    value: FileMetadataSnapshot.stampFormatter.string(from: modified)))
        }
        return rows
    }

    private func loadDetails() async {
        // Cleared first: the previous file's size must not sit under this one's name.
        details = FileMetadataSnapshot()
        let url = result.url
        let isDirectory = result.isDirectory
        let loaded = await Task.detached(priority: .userInitiated) {
            FileMetadataSnapshot.load(for: url, isDirectory: isDirectory)
        }.value
        guard !Task.isCancelled else { return }
        details = loaded
    }
}
