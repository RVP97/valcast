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

    @Environment(\.colorScheme) private var colorScheme
    @State private var isHovered = false
    @State private var copiedTarget: CopyTarget?
    @State private var copyResetTask: Task<Void, Never>?

    private enum CopyTarget {
        case path
        case value
    }

    private static let indentStep: CGFloat = 18

    private var isExpanded: Bool {
        forceExpand || expandedIDs.contains(node.id)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack(spacing: Theme.Spacing.sm) {
                if node.isContainer {
                    Button {
                        toggleExpansion()
                    } label: {
                        Image(systemName: isExpanded ? "chevron.down" : "chevron.right")
                            .font(.system(size: 9.5, weight: .bold))
                            .foregroundStyle(isHovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                            .frame(width: 14, height: 14)
                    }
                    .buttonStyle(.plain)
                } else {
                    Circle()
                        .fill(badgeColor.opacity(0.55))
                        .frame(width: 4.5, height: 4.5)
                        .frame(width: 14, height: 14)
                }

                Text(verbatim: node.key)
                    .font(.system(size: 12.5, weight: .semibold, design: .monospaced))
                    .foregroundStyle(Theme.Colors.textPrimary)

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

                if isHovered || copiedTarget != nil {
                    HStack(spacing: Theme.Spacing.xs) {
                        microCopyButton(
                            target: .path,
                            symbol: "point.topleft.down.curvedto.point.bottomright.up",
                            helpText: String(localized: "Copy Path")
                        ) {
                            triggerCopy(.path, value: node.path, message: String(localized: "Copied path"))
                        }

                        microCopyButton(
                            target: .value,
                            symbol: "doc.on.doc",
                            helpText: String(localized: "Copy Value")
                        ) {
                            triggerCopy(.value, value: node.copyableValue, message: String(localized: "Copied value"))
                        }
                    }
                }
            }
            .padding(.leading, CGFloat(depth) * Self.indentStep)
            .padding(.horizontal, Theme.Spacing.sm)
            .padding(.vertical, 4)
            .background(alignment: .leading) {
                ZStack(alignment: .leading) {
                    RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                        .fill(isHovered ? Theme.Colors.rowHover : Color.clear)
                    if depth > 0 {
                        indentGuides
                    }
                }
            }
            .contentShape(Rectangle())
            .onTapGesture {
                if node.isContainer { toggleExpansion() }
            }
            .onHover { isHovered = $0 }
            .onDisappear { copyResetTask?.cancel() }
            .contextMenu {
                Button("Copy Value") {
                    triggerCopy(.value, value: node.copyableValue, message: String(localized: "Copied value"))
                }
                Button("Copy Path") {
                    triggerCopy(.path, value: node.path, message: String(localized: "Copied path"))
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

    private var indentGuides: some View {
        HStack(spacing: 0) {
            ForEach(0..<depth, id: \.self) { _ in
                Rectangle()
                    .fill(Theme.Colors.separator.opacity(colorScheme == .dark ? 0.65 : 0.55))
                    .frame(width: Theme.Size.hairline)
                    .padding(.leading, Theme.Spacing.sm + 6)
                    .padding(.trailing, Self.indentStep - Theme.Spacing.sm - 7)
            }
        }
        .allowsHitTesting(false)
    }

    private func microCopyButton(
        target: CopyTarget,
        symbol: String,
        helpText: String,
        action: @escaping () -> Void
    ) -> some View {
        let isCopied = copiedTarget == target
        return Button(action: action) {
            Image(systemName: isCopied ? "checkmark" : symbol)
                .font(.system(size: 10, weight: .semibold))
                .foregroundStyle(isCopied ? Theme.Colors.success : Theme.Colors.textSecondary)
                .frame(width: 22, height: 18)
                .background(
                    isCopied ? Theme.Colors.success.opacity(0.16) : Theme.Colors.controlSurface,
                    in: Capsule()
                )
                .overlay(
                    Capsule().strokeBorder(
                        isCopied ? Theme.Colors.success.opacity(0.4) : Theme.Colors.cardStroke,
                        lineWidth: 0.5)
                )
        }
        .buttonStyle(.plain)
        .help(helpText)
    }

    private func triggerCopy(_ target: CopyTarget, value: String, message: String) {
        onCopyText(value, message)
        copiedTarget = target
        copyResetTask?.cancel()
        copyResetTask = Task {
            try? await Task.sleep(for: .milliseconds(900))
            guard !Task.isCancelled else { return }
            copiedTarget = nil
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
            .padding(.horizontal, 6)
            .padding(.vertical, 1.5)
            .background(
                Capsule(style: .continuous)
                    .fill(badgeColor.opacity(colorScheme == .dark ? 0.16 : 0.12))
            )
            .overlay(
                Capsule(style: .continuous)
                    .strokeBorder(badgeColor.opacity(colorScheme == .dark ? 0.32 : 0.24), lineWidth: 0.5)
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
        let isDark = colorScheme == .dark
        switch node.value {
        case .object, .array, .null:
            return Theme.Colors.textSecondary
        case .string:
            return isDark
                ? Color(red: 0.52, green: 0.88, blue: 0.62)
                : Color(red: 0.10, green: 0.48, blue: 0.24)
        case .number:
            return isDark
                ? Color(red: 0.94, green: 0.78, blue: 0.42)
                : Color(red: 0.66, green: 0.42, blue: 0.02)
        case .bool:
            return isDark
                ? Color(red: 0.99, green: 0.44, blue: 0.68)
                : Color(red: 0.72, green: 0.12, blue: 0.44)
        case .date:
            return .teal
        case .data:
            return .indigo
        }
    }
}
