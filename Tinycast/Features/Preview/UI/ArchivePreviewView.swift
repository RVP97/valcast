import SwiftUI

struct ArchivePreviewView: View {
    let document: ArchiveInspectionDocument

    @State private var query = ""
    @State private var expandedIDs: Set<String> = []

    private var visibleNodes: [ArchiveTreeNode] {
        ArchiveInspectorModel.filterTree(document.rootNodes, query: query)
    }

    var body: some View {
        VStack(spacing: 0) {
            summaryToolbar
            Divider()

            if let error = document.errorMessage {
                ContentUnavailableView(
                    String(localized: "Unable to Inspect Archive"),
                    systemImage: "archivebox",
                    description: Text(verbatim: error)
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if visibleNodes.isEmpty {
                ContentUnavailableView(
                    String(localized: "No Matching Entries"),
                    systemImage: "magnifyingglass",
                    description: Text("No files inside this archive match your search.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        ForEach(visibleNodes) { node in
                            ArchiveNodeRow(
                                node: node,
                                depth: 0,
                                expandedIDs: $expandedIDs,
                                forceExpand: !query.trimmingCharacters(in: .whitespaces).isEmpty
                            )
                        }
                    }
                    .padding(Theme.Spacing.xl)
                }
            }
        }
        .onAppear {
            if document.rootNodes.count <= 3 {
                expandedIDs = Set(document.rootNodes.filter(\.isDirectory).map(\.id))
            }
        }
    }

    private var summaryToolbar: some View {
        HStack(spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Search archive contents…"), text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                    .fill(Theme.Colors.cardFill)
            )
            .frame(maxWidth: 300)

            Spacer()

            HStack(spacing: Theme.Spacing.sm) {
                Text("\(document.fileCount) files")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                Text(verbatim: "·")
                    .foregroundStyle(.quaternary)
                Text(verbatim: HexDumpModel.formatByteCount(document.totalUncompressedBytes))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                if let saved = document.compressionRatioPercent {
                    Text("\(saved)% saved")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.green)
                        .padding(.horizontal, Theme.Spacing.sm)
                        .padding(.vertical, 2)
                        .background(Capsule().fill(Color.green.opacity(0.14)))
                }
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }
}

private struct ArchiveNodeRow: View {
    let node: ArchiveTreeNode
    let depth: Int
    @Binding var expandedIDs: Set<String>
    let forceExpand: Bool

    @State private var isHovered = false

    private var isExpanded: Bool {
        forceExpand || expandedIDs.contains(node.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Theme.Spacing.sm) {
                if node.isDirectory {
                    Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                        .font(.caption2.weight(.semibold))
                        .foregroundStyle(.secondary)
                        .frame(width: 12)
                } else {
                    Color.clear.frame(width: 12, height: 1)
                }

                Image(systemName: node.isDirectory ? "folder.fill" : fileSymbol(for: node.name))
                    .foregroundStyle(node.isDirectory ? Color.accentColor : Color.secondary)
                    .frame(width: 16)

                Text(verbatim: node.name)
                    .font(.system(size: 13))
                    .lineLimit(1)
                    .truncationMode(.middle)

                if node.isDirectory {
                    Text(verbatim: "(\(node.fileCount))")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                }

                Spacer(minLength: Theme.Spacing.md)

                if let compressed = node.compressedSize, !node.isDirectory, compressed > 0 {
                    Text(verbatim: HexDumpModel.formatByteCount(compressed))
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.tertiary)
                        .frame(width: 72, alignment: .trailing)
                    Image(systemName: "arrow.right")
                        .font(.caption2)
                        .foregroundStyle(.quaternary)
                }

                Text(verbatim: HexDumpModel.formatByteCount(node.uncompressedSize))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .frame(width: 76, alignment: .trailing)
            }
            .padding(.leading, CGFloat(depth) * 18)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, 4)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                    .fill(isHovered ? Theme.Colors.rowHover : Color.clear)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                guard node.isDirectory else { return }
                if expandedIDs.contains(node.id) {
                    expandedIDs.remove(node.id)
                } else {
                    expandedIDs.insert(node.id)
                }
            }
            .onHover { isHovered = $0 }

            if isExpanded {
                ForEach(node.children) { child in
                    ArchiveNodeRow(
                        node: child,
                        depth: depth + 1,
                        expandedIDs: $expandedIDs,
                        forceExpand: forceExpand
                    )
                }
            }
        }
    }

    private func fileSymbol(for name: String) -> String {
        PreviewFileKind.classify(fileName: name).symbolName
    }
}
