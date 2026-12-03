import SwiftUI

struct StructuredDataPreviewView: View {
    let document: StructuredDataDocument
    let onCopyText: (String, String) -> Void

    @State private var query = ""
    @State private var expandedIDs: Set<String> = ["$"]

    var body: some View {
        VStack(spacing: 0) {
            filterToolbar
            Divider()

            if let error = document.parseError {
                VStack(spacing: Theme.Spacing.md) {
                    Image(systemName: "exclamationmark.triangle")
                        .font(.largeTitle)
                        .foregroundStyle(.orange)
                    Text("Unable to parse \(document.format.displayName)")
                        .font(.headline)
                    Text(verbatim: error)
                        .font(.callout.monospaced())
                        .foregroundStyle(.secondary)
                        .multilineTextAlignment(.center)
                        .textSelection(.enabled)
                }
                .padding(Theme.Spacing.xxxl)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let root = document.root,
                      let displayed = StructuredDataTree.filter(root, query: query)
            {
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 2) {
                        StructuredNodeRow(
                            node: displayed,
                            depth: 0,
                            expandedIDs: $expandedIDs,
                            forceExpand: !query.trimmingCharacters(in: .whitespaces).isEmpty,
                            onCopyText: onCopyText
                        )
                    }
                    .padding(Theme.Spacing.xl)
                }
            } else {
                ContentUnavailableView(
                    String(localized: "No matching nodes"),
                    systemImage: "magnifyingglass",
                    description: Text("Try a different key or value filter.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
        .onAppear {
            seedInitialExpansion()
        }
        .onChange(of: document.root?.id) { _, _ in
            seedInitialExpansion()
        }
    }

    private var filterToolbar: some View {
        HStack(spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Filter keys or values…"), text: $query)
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
            .frame(maxWidth: 320)

            Spacer()

            Text("\(document.nodeCount) nodes")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            Button("Expand All") {
                if let root = document.root {
                    expandedIDs = collectContainerIDs(root, limit: 2000)
                }
            }
            .buttonStyle(.borderless)
            .font(.caption)

            Button("Collapse All") {
                expandedIDs = ["$"]
            }
            .buttonStyle(.borderless)
            .font(.caption)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private func seedInitialExpansion() {
        var ids: Set<String> = ["$"]
        if let root = document.root {
            ids.insert(root.id)
            for child in root.value.children ?? [] where child.isContainer {
                ids.insert(child.id)
            }
        }
        expandedIDs = ids
    }

    private func collectContainerIDs(_ node: StructuredNode, limit: Int) -> Set<String> {
        var ids: Set<String> = []
        var stack: [StructuredNode] = [node]
        while let current = stack.popLast(), ids.count < limit {
            if let children = current.value.children {
                ids.insert(current.id)
                stack.append(contentsOf: children)
            }
        }
        return ids
    }
}

private struct StructuredNodeRow: View {
    let node: StructuredNode
    let depth: Int
    @Binding var expandedIDs: Set<String>
    let forceExpand: Bool
    let onCopyText: (String, String) -> Void

    @State private var isHovered = false

    private var isExpanded: Bool {
        forceExpand || expandedIDs.contains(node.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: Theme.Spacing.sm) {
                if node.isContainer {
                    Button {
                        toggleExpansion()
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(.secondary)
                            .frame(width: 14)
                    }
                    .buttonStyle(.plain)
                } else {
                    Color.clear.frame(width: 14, height: 1)
                }

                Text(verbatim: node.key)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(.primary)

                typeBadge

                if !node.isContainer || !isExpanded {
                    Text(verbatim: node.value.scalarPreview)
                        .font(.system(size: 12.5, design: .monospaced))
                        .foregroundStyle(valueColor)
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .textSelection(.enabled)
                }

                Spacer(minLength: Theme.Spacing.sm)

                if isHovered {
                    HStack(spacing: Theme.Spacing.xs) {
                        Button {
                            onCopyText(node.path, String(localized: "Copied path"))
                        } label: {
                            Image(systemName: "point.topleft.down.curvedto.point.bottomright.up")
                                .font(.caption2)
                        }
                        .buttonStyle(.borderless)
                        .help("Copy JSON Path")

                        Button {
                            onCopyText(node.copyableValue, String(localized: "Copied value"))
                        } label: {
                            Image(systemName: "doc.on.doc")
                                .font(.caption2)
                        }
                        .buttonStyle(.borderless)
                        .help("Copy Value")
                    }
                    .foregroundStyle(.secondary)
                }
            }
            .padding(.leading, CGFloat(depth) * 16)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, 3)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                    .fill(isHovered ? Theme.Colors.rowHover : Color.clear)
            )
            .contentShape(Rectangle())
            .onTapGesture {
                if node.isContainer { toggleExpansion() }
            }
            .onHover { isHovered = $0 }
            .contextMenu {
                Button("Copy Value") {
                    onCopyText(node.copyableValue, String(localized: "Copied value"))
                }
                Button("Copy Path") {
                    onCopyText(node.path, String(localized: "Copied path"))
                }
            }

            if isExpanded, let children = node.value.children {
                ForEach(children) { child in
                    StructuredNodeRow(
                        node: child,
                        depth: depth + 1,
                        expandedIDs: $expandedIDs,
                        forceExpand: forceExpand,
                        onCopyText: onCopyText
                    )
                }
            }
        }
    }

    private func toggleExpansion() {
        if expandedIDs.contains(node.id) {
            expandedIDs.remove(node.id)
        } else {
            expandedIDs.insert(node.id)
        }
    }

    private var typeBadge: some View {
        Text(verbatim: node.value.typeBadge)
            .font(.system(size: 9.5, weight: .semibold, design: .rounded))
            .foregroundStyle(badgeColor)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(
                Capsule(style: .continuous)
                    .fill(badgeColor.opacity(0.14))
            )
    }

    private var badgeColor: Color {
        switch node.value {
        case .object: .purple
        case .array: .blue
        case .string: .green
        case .number: .orange
        case .bool: .pink
        case .date: .teal
        case .data: .indigo
        case .null: .secondary
        }
    }

    private var valueColor: Color {
        switch node.value {
        case .object, .array, .null: .secondary
        case .string: .primary
        case .number: .orange
        case .bool: .pink
        case .date: .teal
        case .data: .indigo
        }
    }
}
