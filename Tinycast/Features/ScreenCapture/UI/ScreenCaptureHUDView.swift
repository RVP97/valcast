import SwiftUI

/// The message pill's shape, leading with what was captured instead of a tone.
struct ScreenCaptureHUDView: View {
    let title: String
    let detail: String?
    let thumbnail: CGImage?
    @Environment(\.metrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.spacing.md) {
            mark
            Text(title)
                .font(metrics.typography.bar)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
            if let detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .font(metrics.typography.bar)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
        }
        .padding(.horizontal, metrics.spacing.xl)
        .padding(.vertical, metrics.spacing.lg)
        .frame(maxWidth: metrics.size.hudMaxWidth, alignment: .leading)
        .fixedSize()
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(Capsule())
        .accessibilityElement(children: .combine)
    }

    @ViewBuilder
    private var mark: some View {
        if let thumbnail {
            Image(decorative: thumbnail, scale: 1)
                .resizable()
                .scaledToFit()
                .frame(
                    maxWidth: Theme.Size.screenCaptureThumbnail * 2,
                    maxHeight: Theme.Size.screenCaptureThumbnail)
                .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.thumbnail, style: .continuous))
                .overlay {
                    RoundedRectangle(cornerRadius: Theme.Radius.thumbnail, style: .continuous)
                        .strokeBorder(Theme.Colors.border, lineWidth: Theme.Size.hairline)
                }
                .accessibilityHidden(true)
        } else {
            Image(systemName: "checkmark")
                .font(metrics.typography.menuIcon)
                .foregroundStyle(Theme.Colors.success)
                .frame(width: metrics.size.menuIcon, height: metrics.size.menuIcon)
                .accessibilityHidden(true)
        }
    }
}
