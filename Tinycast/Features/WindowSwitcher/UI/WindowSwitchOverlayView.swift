import SwiftUI

@MainActor
@Observable
final class WindowSwitchOverlayModel {
    var selection = 0
    /// Bumped by the keys and a show; hover leaves it, so the grid scrolls only for the keyboard.
    var reveal = 0
    var columns = 1
    var thumbnails: [Int: CGImage] = [:]
    var showsPermissionHint = false
}

/// The overlay's fixed geometry: the panel is sized from it before it is shown, never measured.
enum WindowSwitchOverlayMetrics {
    static let thumbnail = CGSize(width: 192, height: 120)
    static let tilePadding: CGFloat = 8
    static let labelGap: CGFloat = 6
    static let labelHeight: CGFloat = 18
    static let spacing: CGFloat = 8
    static let padding: CGFloat = 16
    static let hintHeight: CGFloat = 40
    static let maxColumns = 6
    static let largeIcon: CGFloat = 56
    static let smallIcon: CGFloat = 16

    static var tileSize: CGSize {
        CGSize(
            width: thumbnail.width + tilePadding * 2,
            height: thumbnail.height + labelGap + labelHeight + tilePadding * 2)
    }

    static let thumbnailFade = Animation.easeOut(duration: Theme.Duration.enter)
}

struct WindowSwitchOverlayView: View {
    private typealias Metrics = WindowSwitchOverlayMetrics

    let session: WindowSwitchSession
    let model: WindowSwitchOverlayModel
    let onActivate: (Int) -> Void
    let onHover: (Int) -> Void
    let onAllowPreviews: () -> Void

    @Namespace private var ring

    private var entries: [WindowSwitchEntry] { session.snapshot }

    private var selection: Int { min(model.selection, max(0, entries.count - 1)) }

    var body: some View {
        VStack(spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView(.vertical) {
                    LazyVGrid(columns: gridColumns, spacing: Metrics.spacing) {
                        ForEach(Array(entries.enumerated()), id: \.element.id) { index, entry in
                            WindowSwitchTile(
                                entry: entry, thumbnail: model.thumbnails[entry.handle],
                                isSelected: index == selection, ring: ring
                            )
                            .id(entry.id)
                            .onContinuousHover { phase in
                                if case .active = phase { onHover(index) }
                            }
                            .onTapGesture { onActivate(index) }
                        }
                    }
                    .padding(Metrics.padding)
                }
                .scrollIndicators(.hidden)
                .onChange(of: model.reveal) {
                    guard entries.indices.contains(selection) else { return }
                    proxy.scrollTo(entries[selection].id)
                }
            }
            if model.showsPermissionHint {
                permissionHint
            }
        }
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.panel, style: .continuous))
    }

    private var gridColumns: [GridItem] {
        Array(
            repeating: GridItem(.fixed(Metrics.tileSize.width), spacing: Metrics.spacing),
            count: model.columns)
    }

    private var permissionHint: some View {
        HStack(spacing: Theme.Spacing.md) {
            Image(systemName: "rectangle.dashed.badge.record")
                .foregroundStyle(.secondary)
                .accessibilityHidden(true)
            Text("Allow Screen Recording to see window previews.")
                .foregroundStyle(.secondary)
                .lineLimit(1)
            Spacer(minLength: Theme.Spacing.md)
            Button("Open System Settings", action: onAllowPreviews)
                .buttonStyle(.link)
        }
        .font(.callout)
        .padding(.horizontal, Metrics.padding + Metrics.tilePadding)
        .frame(height: Metrics.hintHeight)
    }
}

private struct WindowSwitchTile: View {
    private typealias Metrics = WindowSwitchOverlayMetrics

    @Environment(\.metrics) private var metrics
    let entry: WindowSwitchEntry
    let thumbnail: CGImage?
    let isSelected: Bool
    let ring: Namespace.ID

    var body: some View {
        VStack(spacing: Metrics.labelGap) {
            preview
                .frame(width: Metrics.thumbnail.width, height: Metrics.thumbnail.height)
            HStack(spacing: Theme.Spacing.sm) {
                icon.frame(width: Metrics.smallIcon, height: Metrics.smallIcon)
                Text(entry.displayTitle)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(entry.isMinimized ? AnyShapeStyle(.secondary) : AnyShapeStyle(.primary))
                    .lineLimit(1)
                    .truncationMode(.middle)
            }
            .frame(width: Metrics.thumbnail.width, height: Metrics.labelHeight)
        }
        .padding(Metrics.tilePadding)
        .background {
            if isSelected {
                RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                    .fill(Theme.Colors.selection)
                    .strokeBorder(Color.accentColor, lineWidth: 2)
                    .matchedGeometryEffect(id: "ring", in: ring)
            }
        }
        .animation(nil, value: isSelected)
        .contentShape(Rectangle())
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(entry.displayTitle)
        .accessibilityValue(
            entry.isMinimized ? String(localized: "\(entry.appName) · Minimized") : entry.appName)
        .accessibilityAddTraits(isSelected ? [.isSelected, .isButton] : .isButton)
    }

    private var preview: some View {
        ZStack {
            RoundedRectangle(cornerRadius: Theme.Radius.thumbnail, style: .continuous)
                .fill(Theme.Colors.rowHover)
            if let thumbnail {
                Image(decorative: thumbnail, scale: 2)
                    .resizable()
                    .scaledToFit()
                    .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.thumbnail, style: .continuous))
                    .transition(.opacity)
            } else {
                icon
                    .frame(width: Metrics.largeIcon, height: Metrics.largeIcon)
                    .opacity(entry.isMinimized ? 0.5 : 1)
                    .transition(.opacity)
            }
        }
    }

    @ViewBuilder
    private var icon: some View {
        if let iconURL = entry.iconURL {
            EntryIconView(source: .file(stamp: entry.iconStamp), fileURL: iconURL)
        } else {
            EntryIconView(source: .symbol("macwindow"))
        }
    }
}
