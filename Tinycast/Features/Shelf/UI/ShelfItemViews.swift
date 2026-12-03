import AppKit
import SwiftUI

extension ShelfColorTag {
    var swiftUIColor: Color? {
        switch self {
        case .none: return nil
        case .blue: return .blue
        case .purple: return .purple
        case .pink: return .pink
        case .red: return .red
        case .orange: return .orange
        case .yellow: return .yellow
        case .green: return .green
        }
    }
}

struct ShelfThumbnailView: View {
    let item: ShelfItem
    let size: CGFloat

    @State private var thumbnail: NSImage?

    var body: some View {
        Group {
            if let thumbnail {
                Image(nsImage: thumbnail)
                    .resizable()
                    .scaledToFill()
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: Theme.Radius.thumbnail, style: .continuous)
                        .fill(Theme.Colors.controlSurface)
                    SymbolImage(item.symbolName)
                        .font(.system(size: max(size * 0.42, 13), weight: .medium))
                        .foregroundStyle(Theme.Colors.textSecondary)
                }
            }
        }
        .frame(width: size, height: size)
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.thumbnail, style: .continuous))
        .task(id: "\(item.id.uuidString)-\(item.url?.path ?? "")-\(Int(size))") {
            guard item.isFileBacked, let url = item.url else {
                thumbnail = nil
                return
            }
            if let cached = ShelfThumbnailCache.cached(url, maxPixel: size * 2) {
                thumbnail = cached
                return
            }
            thumbnail = await ShelfThumbnailCache.loadAsync(url, maxPixel: size * 2)
        }
    }
}

struct ShelfStackPreviewView: View {
    let shelf: ShelfRecord
    let stagingDirectory: URL
    let onExpand: () -> Void

    var body: some View {
        VStack(spacing: Theme.Spacing.md) {
            ZStack {
                let previewItems = Array(shelf.items.prefix(3).reversed())
                ForEach(Array(previewItems.enumerated()), id: \.element.id) { index, item in
                    let offsetFromTop = previewItems.count - 1 - index
                    let angle = Double(offsetFromTop) * (offsetFromTop % 2 == 1 ? -7 : 7)
                    let shiftX = CGFloat(offsetFromTop) * (offsetFromTop % 2 == 1 ? -6 : 6)
                    let shiftY = CGFloat(offsetFromTop) * -3
                    ShelfThumbnailView(item: item, size: 78)
                        .overlay(
                            RoundedRectangle(cornerRadius: Theme.Radius.thumbnail, style: .continuous)
                                .stroke(Theme.Colors.border, lineWidth: Theme.Size.hairline)
                        )
                        .shadow(color: Color.black.opacity(0.24), radius: 6, y: 3)
                        .rotationEffect(.degrees(angle))
                        .offset(x: shiftX, y: shiftY)
                }

                if shelf.items.count > 1 {
                    Text(verbatim: "\(shelf.items.count)")
                        .font(.caption.weight(.bold).monospacedDigit())
                        .foregroundStyle(.white)
                        .padding(.horizontal, 7)
                        .padding(.vertical, 2)
                        .background(Theme.Colors.brand, in: Capsule())
                        .offset(x: 34, y: -34)
                }
            }
            .frame(width: 112, height: 96)

            VStack(spacing: 2) {
                Text(shelf.displayTitle)
                    .font(Theme.Typography.rowTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let totalSize = shelf.totalFileSize {
                    Text(ByteCountFormatter.string(fromByteCount: totalSize, countStyle: .file))
                        .font(Theme.Typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textTertiary)
                } else {
                    Text("Drag out or click to inspect")
                        .font(Theme.Typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textTertiary)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
        .overlay {
            ShelfDragGestureOverlay(
                onClick: { _ in onExpand() },
                onDoubleClick: onExpand,
                onBeginDrag: { event, rect, container in
                    container.beginItemDrag(
                        items: shelf.items,
                        stagingDirectory: stagingDirectory,
                        event: event,
                        sourceRect: rect
                    )
                }
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(shelf.displayTitle)
        .accessibilityAddTraits(.isButton)
    }
}

struct ShelfListRowView: View {
    let item: ShelfItem
    let isSelected: Bool
    let dragItems: () -> [ShelfItem]
    let stagingDirectory: URL
    let onClick: (NSEvent) -> Void
    let onDoubleClick: () -> Void

    @State private var isHovering = false

    var body: some View {
        HStack(spacing: Theme.Spacing.md) {
            ShelfThumbnailView(item: item, size: 32)
            VStack(alignment: .leading, spacing: 1) {
                Text(item.title)
                    .font(Theme.Typography.rowTitle)
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                HStack(spacing: Theme.Spacing.xs) {
                    Text(item.subtitle)
                        .font(Theme.Typography.rowTrailing)
                        .foregroundStyle(Theme.Colors.textTertiary)
                        .lineLimit(1)
                    if item.wasDraggedOut {
                        SymbolImage("checkmark.circle.fill")
                            .font(.caption2)
                            .foregroundStyle(Theme.Colors.success)
                    }
                }
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, Theme.Spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(isSelected ? Theme.Colors.selection : (isHovering ? Theme.Colors.rowHover : .clear))
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .overlay {
            ShelfDragGestureOverlay(
                onClick: onClick,
                onDoubleClick: onDoubleClick,
                onBeginDrag: { event, rect, container in
                    container.beginItemDrag(
                        items: dragItems(),
                        stagingDirectory: stagingDirectory,
                        event: event,
                        sourceRect: rect
                    )
                }
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.title)
    }
}

struct ShelfGridCellView: View {
    let item: ShelfItem
    let isSelected: Bool
    let dragItems: () -> [ShelfItem]
    let stagingDirectory: URL
    let onClick: (NSEvent) -> Void
    let onDoubleClick: () -> Void

    @State private var isHovering = false

    var body: some View {
        VStack(spacing: Theme.Spacing.xs) {
            ZStack(alignment: .topTrailing) {
                ShelfThumbnailView(item: item, size: 58)
                if item.wasDraggedOut {
                    SymbolImage("checkmark.circle.fill")
                        .font(.caption2)
                        .foregroundStyle(Theme.Colors.success)
                        .padding(3)
                }
            }
            Text(item.title)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(2)
                .multilineTextAlignment(.center)
                .truncationMode(.middle)
                .frame(height: 28, alignment: .top)
        }
        .padding(Theme.Spacing.sm)
        .frame(maxWidth: .infinity)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                .fill(isSelected ? Theme.Colors.selection : (isHovering ? Theme.Colors.rowHover : .clear))
        )
        .contentShape(Rectangle())
        .onHover { isHovering = $0 }
        .overlay {
            ShelfDragGestureOverlay(
                onClick: onClick,
                onDoubleClick: onDoubleClick,
                onBeginDrag: { event, rect, container in
                    container.beginItemDrag(
                        items: dragItems(),
                        stagingDirectory: stagingDirectory,
                        event: event,
                        sourceRect: rect
                    )
                }
            )
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.title)
    }
}

struct ShelfInstantActionsBar: View {
    let actions: [ShelfInstantActionID]
    let hoveredAction: ShelfInstantActionID?

    var body: some View {
        HStack(spacing: Theme.Spacing.sm) {
            ForEach(actions) { action in
                let active = hoveredAction == action
                VStack(spacing: 3) {
                    SymbolImage(action.systemImage)
                        .font(.system(size: 13, weight: .semibold))
                        .foregroundStyle(
                            active
                                ? .white
                                : (action.isDestructive ? Theme.Colors.destructive : Theme.Colors.textPrimary)
                        )
                    Text(action.shortTitle)
                        .font(.caption2.weight(.medium))
                        .foregroundStyle(active ? .white : Theme.Colors.textSecondary)
                        .lineLimit(1)
                }
                .frame(maxWidth: .infinity, minHeight: 42)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                        .fill(
                            active
                                ? (action.isDestructive ? Theme.Colors.destructive : Theme.Colors.dropGuideArmed)
                                : Theme.Colors.controlSurface
                        )
                )
                .overlay(
                    RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                        .stroke(
                            active ? Theme.Colors.border : Theme.Colors.cardStroke,
                            lineWidth: Theme.Size.hairline
                        )
                )
            }
        }
        .padding(.horizontal, Theme.Spacing.lg)
        .padding(.vertical, Theme.Spacing.md)
        .frame(height: ShelfDropContainerView.instantActionsStripHeight)
    }
}

struct ShelfRenameOverlay: View {
    let item: ShelfItem
    let onCommit: (String) -> Void
    let onCancel: () -> Void

    @State private var draft: String
    @FocusState private var isFocused: Bool

    init(item: ShelfItem, onCommit: @escaping (String) -> Void, onCancel: @escaping () -> Void) {
        self.item = item
        self.onCommit = onCommit
        self.onCancel = onCancel
        _draft = State(initialValue: item.title)
    }

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Rename Item")
                .font(Theme.Typography.sectionHeader)
                .foregroundStyle(Theme.Colors.textPrimary)
            TextField("Name", text: $draft)
                .textFieldStyle(.plain)
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.sm)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.formField, style: .continuous)
                        .fill(Theme.Colors.controlSurface)
                )
                .focused($isFocused)
                .onSubmit { commit() }
            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Button("Rename", action: commit)
                    .buttonStyle(.borderedProminent)
                    .disabled(draft.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
            }
        }
        .padding(Theme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
                .fill(Theme.Colors.panelScrim)
                .background(GlassEffectView().clipShape(RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
                .stroke(Theme.Colors.border, lineWidth: Theme.Size.hairline)
        )
        .padding(Theme.Spacing.xl)
        .onAppear { isFocused = true }
    }

    private func commit() {
        let trimmed = draft.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }
        onCommit(trimmed)
    }
}

struct ShelfResizeOverlay: View {
    let items: [ShelfItem]
    let onResizePreset: (ShelfImageResizePreset) -> Void
    let onResizeCustom: (Int?, Int?, Bool) -> Void
    let onCancel: () -> Void

    @State private var widthText = ""
    @State private var heightText = ""
    @State private var keepAspect = true

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            Text("Resize Images")
                .font(Theme.Typography.sectionHeader)
                .foregroundStyle(Theme.Colors.textPrimary)

            VStack(spacing: Theme.Spacing.xs) {
                ForEach(ShelfImageResizePreset.allCases) { preset in
                    Button {
                        onResizePreset(preset)
                    } label: {
                        HStack {
                            Text(preset.title)
                                .foregroundStyle(Theme.Colors.textPrimary)
                            Spacer()
                            SymbolImage("chevron.right")
                                .font(.caption)
                                .foregroundStyle(Theme.Colors.textTertiary)
                        }
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, Theme.Spacing.sm)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
                                .fill(Theme.Colors.controlSurface)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }

            VStack(alignment: .leading, spacing: Theme.Spacing.sm) {
                Text("Custom Dimensions (px)")
                    .font(Theme.Typography.rowTrailing)
                    .foregroundStyle(Theme.Colors.textSecondary)
                HStack(spacing: Theme.Spacing.sm) {
                    TextField("Width", text: $widthText)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, Theme.Spacing.xs)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.formField, style: .continuous)
                                .fill(Theme.Colors.controlSurface)
                        )
                    Text(verbatim: "×")
                        .foregroundStyle(Theme.Colors.textTertiary)
                    TextField("Height", text: $heightText)
                        .textFieldStyle(.plain)
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, Theme.Spacing.xs)
                        .background(
                            RoundedRectangle(cornerRadius: Theme.Radius.formField, style: .continuous)
                                .fill(Theme.Colors.controlSurface)
                        )
                }
                Toggle("Preserve aspect ratio", isOn: $keepAspect)
                    .toggleStyle(.checkbox)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            HStack {
                Spacer()
                Button("Cancel", action: onCancel)
                    .buttonStyle(.plain)
                    .foregroundStyle(Theme.Colors.textSecondary)
                Button("Apply") {
                    let w = Int(widthText.trimmingCharacters(in: .whitespaces))
                    let h = Int(heightText.trimmingCharacters(in: .whitespaces))
                    onResizeCustom(w, h, keepAspect)
                }
                .buttonStyle(.borderedProminent)
                .disabled(Int(widthText.trimmingCharacters(in: .whitespaces)) == nil
                    && Int(heightText.trimmingCharacters(in: .whitespaces)) == nil)
            }
        }
        .padding(Theme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
                .fill(Theme.Colors.panelScrim)
                .background(GlassEffectView().clipShape(RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
                .stroke(Theme.Colors.border, lineWidth: Theme.Size.hairline)
        )
        .padding(Theme.Spacing.md)
    }
}
