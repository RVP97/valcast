import SwiftUI

/// The stack, anchored to its corner, so a card arriving or leaving reflows the rest in place.
struct ScreenCaptureQuickAccessView: View {
    let stack: ScreenCaptureQuickAccessStack
    let controller: ScreenCaptureQuickAccessController
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: ScreenCaptureQuickAccessController.spacing) {
            ForEach(ordered) { card in
                ScreenCaptureQuickAccessCardView(card: card, corner: stack.corner, controller: controller)
                    .transition(transition)
            }
        }
        .padding(ScreenCaptureQuickAccessController.margin)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: alignment)
        .animation(ScreenCaptureQuickAccessController.animation, value: stack.cards.map(\.id))
    }

    /// Newest nearest the corner, so the stack grows away from it.
    private var ordered: [ScreenCaptureQuickAccessCard] {
        stack.corner.isBottom ? stack.cards.reversed() : stack.cards
    }

    private var alignment: Alignment {
        switch stack.corner {
        case .bottomLeft: .bottomLeading
        case .bottomRight: .bottomTrailing
        case .topLeft: .topLeading
        case .topRight: .topTrailing
        }
    }

    /// In from behind the screen's edge and back out the same way; Reduce Motion only fades.
    private var transition: AnyTransition {
        guard !reduceMotion else { return .opacity }
        let travel = Theme.Size.screenCaptureCardWidth + ScreenCaptureQuickAccessController.margin * 2
        return .offset(x: stack.corner.outward * travel).combined(with: .opacity)
    }
}

private struct ScreenCaptureQuickAccessCardView: View {
    let card: ScreenCaptureQuickAccessCard
    let corner: ScreenCaptureQuickAccessCorner
    let controller: ScreenCaptureQuickAccessController
    @Environment(\.metrics) private var metrics

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.screenCaptureCard, style: .continuous)
    }

    var body: some View {
        ZStack {
            Image(decorative: card.thumbnail, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
            ScreenCaptureQuickAccessSurface(card: card, corner: corner, controller: controller)
            if card.isHovered, !card.isDraggingOut {
                controls.transition(.opacity)
            }
        }
        .frame(width: card.size.width, height: card.size.height)
        .background(Theme.Colors.screenCaptureCardBackdrop)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.Colors.screenCaptureCardStroke, lineWidth: Theme.Size.hairline) }
        .shadow(color: Theme.Colors.screenCaptureCardShadow, radius: 12, y: 4)
        .opacity(card.isDraggingOut ? 0.5 : 1)
        .offset(x: card.swipeOffset)
        .onHover { controller.hover(card, $0) }
        .animation(.easeOut(duration: Theme.Duration.hover), value: card.isHovered)
        .animation(.easeOut(duration: Theme.Duration.hover), value: card.isDraggingOut)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Screenshot preview"))
    }

    private var controls: some View {
        ZStack {
            Theme.Colors.screenCaptureCardScrim
                .allowsHitTesting(false)
            VStack(spacing: metrics.spacing.sm) {
                Button("Copy") { controller.copy(card) }
                Button(card.savedURL == nil ? LocalizedStringKey("Save") : LocalizedStringKey("Show in Finder")) {
                    controller.save(card)
                }
            }
            .buttonStyle(ScreenCaptureQuickAccessPillStyle())
        }
        .overlay(alignment: .topLeading) {
            glyph("xmark", label: "Close") { controller.close(card) }
        }
        .overlay(alignment: .topTrailing) {
            glyph("pencil.and.outline", label: "Open in Preview") { controller.open(card) }
        }
    }

    private func glyph(
        _ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(ScreenCaptureQuickAccessGlyphStyle())
        .help(Text(label))
        .accessibilityLabel(Text(label))
        .padding(metrics.spacing.sm)
    }
}

/// White over the dimmed capture; hover lifts it, a press darkens and shrinks it a touch.
private struct ScreenCaptureQuickAccessPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    private struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.metrics) private var metrics
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(metrics.typography.bar)
                .foregroundStyle(Theme.Colors.screenCaptureCardPillInk)
                .lineLimit(1)
                .padding(.horizontal, metrics.spacing.xl)
                .padding(.vertical, metrics.spacing.xs)
                .frame(minWidth: Theme.Size.screenCaptureCardWidth / 2)
                .background(Capsule().fill(fill))
                .contentShape(Capsule())
                .pressScale(configuration.isPressed)
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }

        private var fill: Color {
            if configuration.isPressed { return Theme.Colors.screenCaptureCardPillPressed }
            return hovered ? Theme.Colors.screenCaptureCardPillHover : Theme.Colors.screenCaptureCardPill
        }
    }
}

private struct ScreenCaptureQuickAccessGlyphStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    private struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @Environment(\.metrics) private var metrics
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(metrics.typography.menuIcon)
                .foregroundStyle(Theme.Colors.screenCaptureStroke)
                .frame(width: side, height: side)
                .background(Circle().fill(fill))
                .contentShape(Circle())
                .pressScale(configuration.isPressed)
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }

        private var side: CGFloat { metrics.size.menuIcon + metrics.spacing.md }

        private var fill: Color {
            if configuration.isPressed { return Theme.Colors.screenCaptureCardGlyphPressed }
            return hovered ? Theme.Colors.screenCaptureCardGlyphHover : Theme.Colors.screenCaptureCardGlyph
        }
    }
}
