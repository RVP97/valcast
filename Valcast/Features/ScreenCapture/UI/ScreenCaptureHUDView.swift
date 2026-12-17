import SwiftUI

/// The message pill's shape, leading with what was captured instead of a tone.
struct ScreenCaptureHUDView: View {
    struct Action {
        let title: String
        let symbol: String
        let perform: () -> Void
    }

    let title: String
    let detail: String?
    let thumbnail: CGImage?
    var action: Action?
    @Environment(\.metrics) private var metrics

    var body: some View {
        HStack(spacing: metrics.spacing.md) {
            mark
            Text(title)
                .font(metrics.typography.bar)
                .foregroundStyle(Color.primary)
                .lineLimit(1)
                .layoutPriority(1)
            if let detail, !detail.isEmpty {
                Text(verbatim: detail)
                    .font(metrics.typography.bar)
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.tail)
            }
            if let action {
                HUDActionButton(action: action)
                    .layoutPriority(1)
            }
        }
        .padding(.leading, metrics.spacing.xl)
        .padding(.trailing, action == nil ? metrics.spacing.xl : metrics.spacing.sm)
        .padding(.vertical, action == nil ? metrics.spacing.lg : metrics.spacing.sm)
        .frame(maxWidth: metrics.size.hudMaxWidth, alignment: .leading)
        .fixedSize()
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(Capsule())
        .accessibilityElement(children: action == nil ? .combine : .contain)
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

private struct HUDActionButton: View {
    let action: ScreenCaptureHUDView.Action
    @State private var hovered = false
    @Environment(\.metrics) private var metrics

    var body: some View {
        Button(action: action.perform) {
            HStack(spacing: metrics.spacing.xs) {
                Text(action.title)
                    .font(metrics.typography.bar)
                    .lineLimit(1)
                Image(systemName: action.symbol)
                    .font(metrics.typography.disclosure)
                    .accessibilityHidden(true)
            }
            .foregroundStyle(Color.primary)
            .padding(.horizontal, metrics.spacing.md)
            .frame(height: metrics.size.barButtonHeight)
        }
        .buttonStyle(HUDActionButtonStyle(hovered: hovered))
        .onHover { hovered = $0 }
    }
}

private struct HUDActionButtonStyle: ButtonStyle {
    let hovered: Bool

    func makeBody(configuration: Configuration) -> some View {
        let fill =
            configuration.isPressed
            ? Theme.Colors.controlPressed
            : hovered ? Theme.Colors.controlHover : Theme.Colors.controlSurface
        configuration.label
            .contentShape(Capsule())
            .background(Capsule().fill(fill))
            .overlay { Capsule().strokeBorder(Theme.Colors.cardStroke, lineWidth: Theme.Size.hairline) }
            .pressScale(configuration.isPressed)
    }
}
