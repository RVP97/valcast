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
            if card.isPinned, !card.isHovered, !card.isDraggingOut {
                pinnedBadge
                    .transition(.opacity)
            }
            if card.isHovered, !card.isDraggingOut {
                controls.transition(.opacity)
            }
        }
        .frame(width: card.size.width, height: card.size.height)
        .background(Theme.Colors.screenCaptureCardBackdrop)
        .background(GlassEffectView())
        .clipShape(shape)
        .overlay { shape.strokeBorder(Theme.Colors.screenCaptureCardStroke, lineWidth: 1) }
        .shadow(color: Theme.Colors.screenCaptureCardShadow, radius: 14, y: 5)
        .opacity(card.isDraggingOut ? 0.5 : 1)
        .offset(x: card.swipeOffset)
        .onHover { controller.hover(card, $0) }
        .animation(.easeOut(duration: Theme.Duration.hover), value: card.isHovered)
        .animation(.easeOut(duration: Theme.Duration.hover), value: card.isPinned)
        .animation(.easeOut(duration: Theme.Duration.hover), value: card.isDraggingOut)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Screenshot preview"))
    }

    private var pinnedBadge: some View {
        Image(systemName: "pin.fill")
            .font(.system(size: 10, weight: .semibold))
            .foregroundStyle(Theme.Colors.brand)
            .frame(width: 22, height: 22)
            .background(Circle().fill(Theme.Colors.screenCaptureCardGlyph))
            .overlay(Circle().strokeBorder(Theme.Colors.screenCaptureCardGlyphStroke, lineWidth: 0.5))
            .padding(8)
            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topTrailing)
            .allowsHitTesting(false)
    }

    private var controls: some View {
        ZStack {
            edgeScrims
                .allowsHitTesting(false)
            VStack(spacing: 0) {
                HStack(spacing: 6) {
                    glyph("xmark", label: "Close") { controller.close(card) }
                    Spacer(minLength: 0)
                    glyph("text.viewfinder", label: "Copy Text") { controller.copyText(card) }
                    glyph("pencil", label: "Open in Preview") { controller.open(card) }
                    glyph(
                        card.isPinned ? "pin.fill" : "pin",
                        label: card.isPinned ? "Unpin" : "Pin",
                        isActive: card.isPinned
                    ) { controller.togglePin(card) }
                }
                Spacer(minLength: 0)
                actionDock
            }
            .padding(8)
        }
    }

    /// Lightly shades only the top and bottom rails so the captured image stays readable.
    private var edgeScrims: some View {
        VStack(spacing: 0) {
            LinearGradient(
                colors: [Theme.Colors.screenCaptureCardScrim, .clear],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 44)
            Spacer(minLength: 0)
            LinearGradient(
                colors: [.clear, Theme.Colors.screenCaptureCardScrim],
                startPoint: .top,
                endPoint: .bottom
            )
            .frame(height: 52)
        }
    }

    private var actionDock: some View {
        HStack(spacing: 4) {
            dockButton("Copy", symbol: "doc.on.doc") { controller.copy(card) }
            dockButton(
                card.savedURL == nil ? LocalizedStringKey("Save") : LocalizedStringKey("Show in Finder"),
                symbol: card.savedURL == nil ? "square.and.arrow.down" : "folder"
            ) { controller.save(card) }
        }
        .padding(3)
        .background(Theme.Colors.screenCaptureCardDock)
        .background(GlassEffectView())
        .clipShape(Capsule())
        .overlay(Capsule().strokeBorder(Theme.Colors.screenCaptureCardGlyphStroke, lineWidth: 0.5))
        .shadow(color: Theme.Colors.screenCaptureStrokeShadow, radius: 6, y: 2)
    }

    private func dockButton(
        _ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .medium))
                Text(title)
            }
        }
        .buttonStyle(ScreenCaptureQuickAccessDockButtonStyle())
    }

    private func glyph(
        _ symbol: String, label: LocalizedStringKey, isActive: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(ScreenCaptureQuickAccessGlyphStyle(isActive: isActive))
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }
}

private struct ScreenCaptureQuickAccessDockButtonStyle: ButtonStyle {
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
                .foregroundStyle(Theme.Colors.screenCaptureStroke)
                .lineLimit(1)
                .padding(.horizontal, 11)
                .frame(height: 26)
                .background(Capsule().fill(fill))
                .contentShape(Capsule())
                .pressScale(configuration.isPressed)
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }

        private var fill: Color {
            if configuration.isPressed { return Theme.Colors.screenCaptureCardGlyphPressed }
            return hovered ? Theme.Colors.screenCaptureCardGlyphHover : .clear
        }
    }
}

private struct ScreenCaptureQuickAccessGlyphStyle: ButtonStyle {
    var isActive = false

    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration, isActive: isActive)
    }

    private struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        let isActive: Bool
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 11, weight: .semibold))
                .foregroundStyle(isActive ? Theme.Colors.brand : Theme.Colors.screenCaptureStroke)
                .frame(width: 26, height: 26)
                .background {
                    Circle()
                        .fill(Theme.Colors.screenCaptureCardGlyph)
                        .overlay(Circle().fill(hoverOverlay))
                }
                .overlay(
                    Circle().strokeBorder(
                        hovered || isActive
                            ? Theme.Colors.screenCaptureCardGlyphHoverStroke
                            : Theme.Colors.screenCaptureCardGlyphStroke,
                        lineWidth: 0.5
                    )
                )
                .contentShape(Circle())
                .pressScale(configuration.isPressed)
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }

        private var hoverOverlay: Color {
            if configuration.isPressed { return Theme.Colors.screenCaptureCardGlyphPressed }
            return hovered ? Theme.Colors.screenCaptureCardGlyphHover : .clear
        }
    }
}
