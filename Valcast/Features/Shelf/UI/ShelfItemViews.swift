import AppKit
import SwiftUI
import UniformTypeIdentifiers

enum ShelfChrome {
    static let panelRadius: CGFloat = 26
    static let dropBorderInset: CGFloat = 4
    static let compactThumbRadius: CGFloat = 10
    static let rowThumbRadius: CGFloat = 8
    static let gridCardRadius: CGFloat = 12
    static let instantPillRadius: CGFloat = 12

    static let rimTop = Theme.Colors.adaptive(
        dark: .srgbInk(1, alpha: 0.16), light: .srgbInk(1, alpha: 0.78))
    static let rimMid = Theme.Colors.adaptive(
        dark: .srgbInk(1, alpha: 0.10), light: .srgbInk(0, alpha: 0.08))
    static let rimBottom = Theme.Colors.adaptive(
        dark: .srgbInk(1, alpha: 0.05), light: .srgbInk(0, alpha: 0.14))

    static let thumbnailBorder = Theme.Colors.ramp(dark: 0.22, light: 0.14)
    static let pageBorder = Theme.Colors.adaptive(
        dark: .srgbInk(1, alpha: 0.30), light: .srgbInk(0, alpha: 0.12))
    static let thumbnailTileTop = Theme.Colors.ramp(dark: 0.14, light: 0.05)
    static let thumbnailTileBottom = Theme.Colors.ramp(dark: 0.07, light: 0.10)
    static let thumbnailShadow = Theme.Colors.adaptive(
        dark: .srgbInk(0, alpha: 0.44), light: .srgbInk(0, alpha: 0.18))
    static let rowThumbShadow = Theme.Colors.adaptive(
        dark: .srgbInk(0, alpha: 0.26), light: .srgbInk(0, alpha: 0.10))

    static let pillFill = Theme.Colors.ramp(dark: 0.11, light: 0.065)
    static let pillHoverFill = Theme.Colors.ramp(dark: 0.20, light: 0.13)
    static let pillStroke = Theme.Colors.ramp(dark: 0.18, light: 0.12)
    static let badgeFill = Theme.Colors.adaptive(
        dark: .srgbInk(0.10, alpha: 0.62), light: .srgbInk(1, alpha: 0.76))
    static let microHoverFill = Theme.Colors.ramp(dark: 0.16, light: 0.11)
    static let dragGrip = Theme.Colors.ramp(dark: 0.28, light: 0.22)
    /// Lighter than the palette's scrim so the desk shows through the glass, as Dropover's does.
    static let cardScrim = Theme.Colors.adaptive(
        dark: .srgbInk(0, alpha: 0.22), light: .srgbInk(1, alpha: 0.34))
    static let overlayScrim = Theme.Colors.adaptive(
        dark: .srgbInk(0, alpha: 0.42), light: .srgbInk(0, alpha: 0.24))

    @MainActor
    static func spring(reduceMotion: Bool) -> Animation? {
        guard Motion.isEnabled && !reduceMotion else { return nil }
        return .spring(response: 0.24, dampingFraction: 0.86)
    }

    /// List reflow and selection: settled, never wobbling.
    @MainActor
    static func reflow(reduceMotion: Bool) -> Animation? {
        guard Motion.isEnabled && !reduceMotion else { return nil }
        return .spring(duration: 0.3, bounce: 0)
    }

    /// Arrivals and the opening fan: a little overshoot, so a stack lands rather than slides.
    @MainActor
    static func bouncy(reduceMotion: Bool) -> Animation? {
        guard Motion.isEnabled && !reduceMotion else { return nil }
        return .spring(duration: 0.42, bounce: 0.28)
    }

    /// The card morphing between sizes: quick, settled, no wobble on a resizing window.
    @MainActor
    static func morph(reduceMotion: Bool) -> Animation? {
        guard Motion.isEnabled && !reduceMotion else { return nil }
        return .spring(duration: 0.32, bounce: 0)
    }

    @MainActor
    static func quick(reduceMotion: Bool) -> Animation? {
        guard Motion.isEnabled && !reduceMotion else { return nil }
        return .easeOut(duration: 0.14)
    }
}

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

extension ShelfItem {
    var metadataLine: String {
        switch kind {
        case .url, .text, .richText, .folder:
            return subtitle
        case .image, .file:
            let sizeText = fileSize.flatMap { $0 >= 0
                ? ByteCountFormatter.string(fromByteCount: $0, countStyle: .file) : nil }
            let typeText = formattedTypeLabel
            switch (sizeText, typeText) {
            case let (size?, type?) where !type.isEmpty:
                return "\(size) · \(type)"
            case let (size?, _):
                return size
            case let (_, type?) where !type.isEmpty:
                return type
            default:
                return subtitle
            }
        }
    }

    private var formattedTypeLabel: String? {
        let ext = fileExtension
        guard !ext.isEmpty else { return nil }
        switch ext {
        case "md", "markdown": return "Markdown"
        case "pdf": return "PDF"
        case "png": return "PNG"
        case "jpg", "jpeg": return "JPEG"
        case "heic", "heif": return "HEIC"
        case "webp": return "WebP"
        case "gif": return "GIF"
        case "svg": return "SVG"
        case "zip": return "ZIP"
        case "json": return "JSON"
        case "swift": return "Swift"
        case "txt": return "Text"
        case "rtf": return "RTF"
        case "mp4", "mov": return ext.uppercased()
        default:
            if let type = UTType(filenameExtension: ext),
                let desc = type.localizedDescription,
                !desc.isEmpty
            {
                return desc.prefix(1).uppercased() + desc.dropFirst()
            }
            return ext.uppercased()
        }
    }
}

struct ShelfThumbnailView: View {
    let item: ShelfItem
    let size: CGFloat
    var cornerRadius: CGFloat = Theme.Radius.thumbnail
    /// Draws the file at its own aspect, like a page on a desk, instead of filling a square tile.
    var fitsContent = false

    @State private var loaded: NSImage?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    /// Two shared tiers, so every view of a file finds the bitmap another view already decoded.
    private var maxPixel: CGFloat { size <= 40 ? 96 : 224 }

    private var cachedImage: NSImage? {
        guard item.isFileBacked, let url = item.url else { return nil }
        return ShelfThumbnailCache.cached(url, maxPixel: maxPixel)
            ?? ShelfThumbnailCache.cached(url, maxPixel: maxPixel == 96 ? 224 : 96)
    }

    var body: some View {
        let image = loaded ?? cachedImage
        let shape = RoundedRectangle(cornerRadius: cornerRadius, style: .continuous)
        ZStack {
            if let image {
                if fitsContent {
                    fittedImage(image)
                } else {
                    Image(nsImage: image)
                        .resizable()
                        .scaledToFill()
                        .frame(width: size, height: size)
                        .clipShape(shape)
                        .overlay(shape.strokeBorder(ShelfChrome.thumbnailBorder, lineWidth: 0.5))
                }
            } else {
                placeholder(shape)
                    .transition(.opacity)
            }
        }
        .frame(width: size, height: size)
        .animation(ShelfChrome.quick(reduceMotion: reduceMotion), value: image == nil)
        .task(id: "\(item.id.uuidString)-\(item.url?.path ?? "")-\(Int(maxPixel))") {
            guard item.isFileBacked, let url = item.url else {
                loaded = nil
                return
            }
            if let cached = ShelfThumbnailCache.cached(url, maxPixel: maxPixel) {
                loaded = cached
                return
            }
            loaded = await ShelfThumbnailCache.loadAsync(url, maxPixel: maxPixel)
        }
    }

    @ViewBuilder
    private func fittedImage(_ image: NSImage) -> some View {
        if let url = item.url, ShelfThumbnailCache.isIcon(url) {
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .shadow(color: ShelfChrome.rowThumbShadow, radius: 3, y: 1)
        } else {
            let page = RoundedRectangle(cornerRadius: max(3, size * 0.045), style: .continuous)
            Image(nsImage: image)
                .resizable()
                .scaledToFit()
                .clipShape(page)
                .overlay(page.strokeBorder(ShelfChrome.pageBorder, lineWidth: 0.5))
                .shadow(color: ShelfChrome.thumbnailShadow, radius: size * 0.08, y: size * 0.04)
        }
    }

    private func placeholder(_ shape: RoundedRectangle) -> some View {
        ZStack {
            shape.fill(
                LinearGradient(
                    colors: [ShelfChrome.thumbnailTileTop, ShelfChrome.thumbnailTileBottom],
                    startPoint: .top,
                    endPoint: .bottom
                )
            )
            .overlay(shape.strokeBorder(ShelfChrome.thumbnailBorder, lineWidth: 0.5))
            SymbolImage(name: item.symbolName, size: max(size * 0.42, 13))
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }
}

struct ShelfStackPreviewView: View {
    let shelf: ShelfRecord
    let stagingDirectory: URL
    let isCardHovered: Bool
    var isReceivingDrop = false
    var startsFanned = false
    let onExpand: () -> Void

    @State private var isFannedOut = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private struct FanPose {
        let angle: Double
        let offsetX: CGFloat
        let offsetY: CGFloat
    }

    var body: some View {
        let previewItems = Array(shelf.items.prefix(4).reversed())
        let poses = fanPoses(for: previewItems.count)
        let thumbSize: CGFloat = previewItems.count == 1 ? 88 : 82
        let spread: CGFloat = isFannedOut
            ? (isReceivingDrop ? 1.25 : isCardHovered ? 1.06 : 1.0) : 0.15
        let topLift: CGFloat = isReceivingDrop ? -5 : isCardHovered ? -1.5 : 0

        ZStack {
            ForEach(Array(previewItems.enumerated()), id: \.element.id) { index, item in
                let pose = poses[index]
                let isTop = index == previewItems.count - 1
                ShelfThumbnailView(item: item, size: thumbSize, fitsContent: true)
                    .scaleEffect(isTop && isReceivingDrop ? 1.03 : 1.0)
                    .rotationEffect(.degrees(pose.angle * Double(spread)))
                    .offset(
                        x: pose.offsetX * spread,
                        y: pose.offsetY * spread + (isTop ? topLift : 0))
                    .zIndex(Double(index))
                    .transition(
                        .asymmetric(
                            insertion: .scale(scale: 1.3).combined(with: .opacity)
                                .combined(with: .offset(y: -14)),
                            removal: .scale(scale: 0.8).combined(with: .opacity)))
            }
        }
        .frame(width: 150, height: thumbSize + 8)
        .animation(ShelfChrome.spring(reduceMotion: reduceMotion), value: isCardHovered)
        .animation(ShelfChrome.bouncy(reduceMotion: reduceMotion), value: isReceivingDrop)
        .animation(ShelfChrome.bouncy(reduceMotion: reduceMotion), value: shelf.items.map(\.id))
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
        .onAppear {
            guard !startsFanned else {
                var settled = Transaction()
                settled.disablesAnimations = true
                withTransaction(settled) { isFannedOut = true }
                return
            }
            withAnimation(ShelfChrome.bouncy(reduceMotion: reduceMotion)?.delay(0.06)) {
                isFannedOut = true
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(shelf.displayTitle)
        .accessibilityAddTraits(.isButton)
    }

    private func fanPoses(for count: Int) -> [FanPose] {
        switch count {
        case 1:
            return [FanPose(angle: 0, offsetX: 0, offsetY: 0)]
        case 2:
            return [
                FanPose(angle: -6, offsetX: -6, offsetY: 2),
                FanPose(angle: 4, offsetX: 5, offsetY: -1)
            ]
        case 3:
            return [
                FanPose(angle: -6, offsetX: -8, offsetY: 3),
                FanPose(angle: 5, offsetX: 7, offsetY: 2),
                FanPose(angle: -1, offsetX: 0, offsetY: -1)
            ]
        default:
            return [
                FanPose(angle: -6, offsetX: -8, offsetY: 3),
                FanPose(angle: 5, offsetX: 8, offsetY: 2),
                FanPose(angle: -3, offsetX: -3, offsetY: 1),
                FanPose(angle: 1, offsetX: 1, offsetY: -1)
            ]
        }
    }
}

struct ShelfListRowView: View {
    let item: ShelfItem
    let isSelected: Bool
    let dragItems: () -> [ShelfItem]
    let stagingDirectory: URL
    let onClick: (NSEvent) -> Void
    let onDoubleClick: () -> Void
    let onQuickLook: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void

    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.row, style: .continuous)
        HStack(spacing: Theme.Spacing.xs) {
            HStack(spacing: Theme.Spacing.md) {
                ShelfThumbnailView(item: item, size: 36, cornerRadius: ShelfChrome.rowThumbRadius)
                    .shadow(color: ShelfChrome.rowThumbShadow, radius: 2, y: 1)

                VStack(alignment: .leading, spacing: 2) {
                    Text(item.title)
                        .font(Theme.Typography.rowTitle)
                        .foregroundStyle(Theme.Colors.textPrimary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                    HStack(spacing: Theme.Spacing.xs) {
                        Text(item.metadataLine)
                            .font(Theme.Typography.rowTrailing)
                            .foregroundStyle(Theme.Colors.textTertiary)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if item.wasDraggedOut {
                            SymbolImage(name: "checkmark.circle.fill", size: 11)
                                .foregroundStyle(Theme.Colors.success)
                        }
                    }
                }
                Spacer(minLength: 0)
            }
            .contentShape(Rectangle())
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

            if isHovering {
                HStack(spacing: 2) {
                    if item.canQuickLook {
                        ShelfMicroIconButton(
                            symbol: "eye",
                            label: String(localized: "Quick Look"),
                            size: 22,
                            glyphSize: 11,
                            usesNativeTooltip: true,
                            action: onQuickLook
                        )
                    }
                    if item.isFileBacked {
                        ShelfMicroIconButton(
                            symbol: "folder",
                            label: String(localized: "Reveal in Finder"),
                            size: 22,
                            glyphSize: 11,
                            usesNativeTooltip: true,
                            action: onReveal
                        )
                    }
                    ShelfMicroIconButton(
                        symbol: "xmark",
                        label: String(localized: "Remove from Shelf"),
                        size: 22,
                        glyphSize: 10,
                        tooltipAlignment: .trailing,
                        usesNativeTooltip: true,
                        action: onRemove
                    )
                }
                .transition(.opacity)
            }
        }
        .padding(.horizontal, Theme.Spacing.md)
        .padding(.vertical, 7)
        .frame(height: 50)
        .background(
            shape.fill(isSelected ? Theme.Colors.selection : (isHovering ? Theme.Colors.rowHover : .clear))
        )
        .overlay(
            shape.strokeBorder(isSelected ? ShelfChrome.pillStroke : .clear, lineWidth: 0.5)
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(ShelfChrome.quick(reduceMotion: reduceMotion)) {
                isHovering = hovering
            }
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
    let onQuickLook: () -> Void
    let onRemove: () -> Void

    @State private var isHovering = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: ShelfChrome.gridCardRadius, style: .continuous)
        let excludedSize: CGSize = isHovering
            ? CGSize(width: item.canQuickLook ? 48 : 26, height: 24)
            : .zero

        VStack(spacing: Theme.Spacing.xxs) {
            ZStack(alignment: .bottomTrailing) {
                ShelfThumbnailView(item: item, size: 64, fitsContent: true)
                if item.wasDraggedOut {
                    SymbolImage(name: "checkmark.circle.fill", size: 12)
                        .foregroundStyle(Theme.Colors.success)
                        .background(Circle().fill(ShelfChrome.badgeFill))
                        .offset(x: 3, y: 3)
                        .transition(.scale(scale: 0.2).combined(with: .opacity))
                }
            }
            .animation(ShelfChrome.bouncy(reduceMotion: reduceMotion), value: item.wasDraggedOut)
            .padding(.bottom, Theme.Spacing.xs)
            Text(item.title)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textPrimary)
                .lineLimit(1)
                .truncationMode(.middle)
            Text(item.subtitle)
                .font(.caption2)
                .foregroundStyle(Theme.Colors.textTertiary)
                .lineLimit(1)
        }
        .padding(.horizontal, Theme.Spacing.sm)
        .padding(.vertical, Theme.Spacing.sm)
        .frame(maxWidth: .infinity, minHeight: 108, maxHeight: 108)
        .background(
            shape.fill(isSelected ? Theme.Colors.selection : (isHovering ? Theme.Colors.rowHover : .clear))
        )
        .overlay(
            shape.strokeBorder(
                isSelected ? ShelfChrome.pillStroke : (isHovering ? Theme.Colors.cardStroke : .clear),
                lineWidth: 0.5
            )
        )
        .contentShape(Rectangle())
        .onHover { hovering in
            withAnimation(ShelfChrome.quick(reduceMotion: reduceMotion)) {
                isHovering = hovering
            }
        }
        .overlay {
            ShelfDragGestureOverlay(
                excludedTopRight: excludedSize,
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
        .overlay(alignment: .topTrailing) {
            if isHovering {
                HStack(spacing: 2) {
                    if item.canQuickLook {
                        ShelfMicroIconButton(
                            symbol: "eye",
                            label: String(localized: "Quick Look"),
                            size: 18,
                            glyphSize: 9,
                            tooltipAlignment: .trailing,
                            usesNativeTooltip: true,
                            action: onQuickLook
                        )
                    }
                    ShelfMicroIconButton(
                        symbol: "xmark",
                        label: String(localized: "Remove from Shelf"),
                        size: 18,
                        glyphSize: 9,
                        tooltipAlignment: .trailing,
                        usesNativeTooltip: true,
                        action: onRemove
                    )
                }
                .padding(2)
                .background(ShelfChrome.badgeFill, in: Capsule())
                .overlay(Capsule().strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
                .padding(4)
                .transition(.opacity)
            }
        }
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.title)
    }
}

/// The shared press with a lighter dim, since the shelf's glass already lifts its glyphs.
struct ShelfPressableStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? 0.78 : 1)
            .pressScale(configuration.isPressed)
    }
}

struct ShelfMicroIconButton: View {
    let symbol: String
    let label: String
    var size: CGFloat = 22
    var glyphSize: CGFloat = 11
    var isActive = false
    var usesRestingCircle = false
    var tooltipEdge: VerticalEdge = .top
    var tooltipAlignment: HorizontalAlignment = .center
    var usesNativeTooltip = false
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            SymbolImage(name: symbol, size: glyphSize)
                .contentTransition(.symbolEffect(.replace.downUp))
                .foregroundStyle(
                    isActive
                        ? Theme.Colors.brand
                        : (isHovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                )
                .frame(width: size, height: size)
                .background(
                    Circle().fill(
                        isActive
                            ? Theme.Colors.selection
                            : (isHovered
                                ? ShelfChrome.pillHoverFill
                                : (usesRestingCircle ? ShelfChrome.pillFill : .clear))
                    )
                )
                .contentShape(Circle())
        }
        .buttonStyle(ShelfPressableStyle())
        .animation(ShelfChrome.quick(reduceMotion: reduceMotion), value: isHovered)
        .animation(ShelfChrome.bouncy(reduceMotion: reduceMotion), value: symbol)
        .onHover { isHovered = $0 }
        .tooltip(usesNativeTooltip ? nil : label, alignment: tooltipAlignment, edge: tooltipEdge)
        .help(usesNativeTooltip ? label : "")
        .accessibilityLabel(label)
    }
}

struct ShelfMicroMenuButton<MenuContent: View>: View {
    let symbol: String
    let label: String
    var size: CGFloat = 26
    var glyphSize: CGFloat = 11
    var usesRestingCircle = false
    @ViewBuilder let menuContent: MenuContent

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Menu {
            menuContent
                .labelStyle(.titleAndIcon)
        } label: {
            SymbolImage(name: symbol, size: glyphSize)
                .foregroundStyle(isHovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .frame(width: size, height: size)
                .background(
                    Circle().fill(
                        isHovered
                            ? ShelfChrome.pillHoverFill
                            : (usesRestingCircle ? ShelfChrome.pillFill : .clear)
                    )
                )
                .contentShape(Circle())
        }
        .menuStyle(.button)
        .buttonStyle(ShelfPressableStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .animation(ShelfChrome.quick(reduceMotion: reduceMotion), value: isHovered)
        .onHover { isHovered = $0 }
        .help(label)
        .accessibilityLabel(label)
    }
}

struct ShelfGlassCapsuleButton: View {
    let symbol: String
    let label: String
    var isDisabled = false
    var tooltipAlignment: HorizontalAlignment = .center
    let action: () -> Void

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Button(action: action) {
            SymbolImage(name: symbol, size: 13)
                .foregroundStyle(isHovered && !isDisabled ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .frame(width: 30, height: 28)
                .background {
                    Capsule().fill(isHovered && !isDisabled ? ShelfChrome.microHoverFill : .clear)
                }
                .contentShape(Capsule())
        }
        .buttonStyle(ShelfPressableStyle())
        .animation(ShelfChrome.quick(reduceMotion: reduceMotion), value: isHovered)
        .disabled(isDisabled)
        .opacity(isDisabled ? 0.38 : 1)
        .onHover { isHovered = $0 }
        .tooltip(label, alignment: tooltipAlignment, edge: .top)
        .accessibilityLabel(label)
    }
}

struct ShelfGlassCapsuleMenu<MenuContent: View>: View {
    let title: String
    @ViewBuilder let menuContent: MenuContent

    @State private var isHovered = false
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        Menu {
            menuContent
                .labelStyle(.titleAndIcon)
        } label: {
            HStack(spacing: Theme.Spacing.xs) {
                Text(title)
                    .font(.caption.weight(.medium))
                SymbolImage(name: "chevron.up.chevron.down", size: 9)
            }
            .foregroundStyle(Theme.Colors.textPrimary)
            .padding(.horizontal, 11)
            .frame(height: Theme.Size.barButtonHeight)
            .background {
                Capsule().fill(isHovered ? ShelfChrome.pillHoverFill : ShelfChrome.pillFill)
            }
            .frosted(in: Capsule())
            .overlay(Capsule().strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
            .contentShape(Capsule())
        }
        .menuStyle(.button)
        .buttonStyle(ShelfPressableStyle())
        .menuIndicator(.hidden)
        .fixedSize()
        .animation(ShelfChrome.quick(reduceMotion: reduceMotion), value: isHovered)
        .onHover { isHovered = $0 }
    }
}

/// Dropover-style floating lightning pill below the card that fans out Instant Actions on hover.
struct ShelfInstantTriggerBadge: View {
    var body: some View {
        VStack(spacing: 0) {
            Spacer(minLength: 8)
            ZStack {
                Circle()
                    .fill(ShelfChrome.cardScrim)
                    .background(GlassEffectView().clipShape(Circle()))
                Circle()
                    .strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5)
                SymbolImage(name: "bolt.fill", size: 14)
                    .foregroundStyle(Theme.Colors.textPrimary)
            }
            .frame(width: 34, height: 34)
            .shadow(color: Color.black.opacity(0.32), radius: 8, y: 3)
            Spacer(minLength: 2)
        }
        .allowsHitTesting(false)
    }
}

/// Spacious floating grid of Instant Action targets revealed when dragging over the ⚡ trigger.
struct ShelfInstantActionsTray: View {
    let actions: [ShelfInstantActionID]
    let hoveredAction: ShelfInstantActionID?

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let trayShape = RoundedRectangle(cornerRadius: 18, style: .continuous)
        let tileShape = RoundedRectangle(cornerRadius: ShelfChrome.instantPillRadius, style: .continuous)
        let colCount = ShelfDropContainerView.instantTrayColumns(for: actions.count)
        let columns = Array(
            repeating: GridItem(.flexible(), spacing: ShelfDropContainerView.instantTraySpacing),
            count: colCount
        )

        VStack(spacing: 0) {
            Spacer(minLength: ShelfDropContainerView.instantTrayTopGap)
            LazyVGrid(columns: columns, spacing: ShelfDropContainerView.instantTraySpacing) {
                ForEach(actions) { action in
                    let active = hoveredAction == action
                    let accent = action.isDestructive ? Theme.Colors.destructive : Color.accentColor
                    VStack(spacing: 4) {
                        SymbolImage(name: action.systemImage, size: 15)
                            .foregroundStyle(
                                active
                                    ? .white
                                    : (action.isDestructive ? Theme.Colors.destructive : Theme.Colors.textPrimary)
                            )
                        Text(action.shortTitle)
                            .font(.system(size: 11, weight: .medium))
                            .foregroundStyle(active ? .white : Theme.Colors.textSecondary)
                            .lineLimit(1)
                            .minimumScaleFactor(0.85)
                    }
                    .padding(.horizontal, 6)
                    .frame(maxWidth: .infinity, minHeight: ShelfDropContainerView.instantTrayTileHeight)
                    .background {
                        if active {
                            tileShape.fill(accent)
                        } else {
                            tileShape.fill(ShelfChrome.pillFill)
                        }
                    }
                    .overlay(
                        tileShape.strokeBorder(
                            active ? Color.white.opacity(0.38) : ShelfChrome.pillStroke,
                            lineWidth: active ? 1 : 0.5
                        )
                    )
                    .shadow(color: active ? accent.opacity(0.38) : .clear, radius: 6, y: 2)
                    .scaleEffect(active ? 1.03 : 1.0)
                    .animation(ShelfChrome.spring(reduceMotion: reduceMotion), value: active)
                }
            }
            .padding(ShelfDropContainerView.instantTrayPadding)
            .background(ShelfChrome.cardScrim, in: trayShape)
            .background(GlassEffectView().clipShape(trayShape))
            .overlay(trayShape.strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
            .shadow(color: Color.black.opacity(0.34), radius: 14, y: 6)
        }
        .allowsHitTesting(false)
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
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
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
        .background(shape.fill(Theme.Colors.panelScrim))
        .background(GlassEffectView().clipShape(shape))
        .overlay(shape.strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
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
        let shape = RoundedRectangle(cornerRadius: Theme.Radius.menuPanel, style: .continuous)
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
                            SymbolImage(name: "chevron.right", size: 11)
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
        .background(shape.fill(Theme.Colors.panelScrim))
        .background(GlassEffectView().clipShape(shape))
        .overlay(shape.strokeBorder(ShelfChrome.pillStroke, lineWidth: 0.5))
        .padding(Theme.Spacing.md)
    }
}

extension View {
    /// Hover-revealed chrome settles in like window chrome: a fade with the barest scale.
    func shelfRevealed(_ isShown: Bool) -> some View {
        opacity(isShown ? 1 : 0).scaleEffect(isShown ? 1 : 0.96)
    }
}
