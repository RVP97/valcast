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

    private var shape: RoundedRectangle {
        RoundedRectangle(cornerRadius: Theme.Radius.screenCaptureCard, style: .continuous)
    }

    var body: some View {
        ZStack {
            Image(decorative: card.thumbnail, scale: 1)
                .resizable()
                .interpolation(.high)
                .scaledToFit()
                .blur(radius: card.isHovered && !card.isDraggingOut ? 6 : 0)
            ScreenCaptureQuickAccessSurface(card: card, corner: corner, controller: controller)
            if card.isHovered, !card.isDraggingOut {
                controls.transition(.opacity)
            }
        }
        .frame(width: card.size.width, height: card.size.height)
        .background(Theme.Colors.screenCaptureCardBackdrop)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75) }
        .shadow(color: Color.black.opacity(0.38), radius: 18, y: 8)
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
            Color.black.opacity(0.34)
                .allowsHitTesting(false)
            VStack(spacing: 8) {
                centerPill("Copy") { controller.copy(card) }
                centerPill(
                    card.savedURL == nil
                        ? LocalizedStringKey("Save")
                        : LocalizedStringKey("Show in Finder")
                ) { controller.save(card) }
            }
            VStack {
                HStack {
                    cornerButton("xmark", label: "Close") { controller.close(card) }
                    Spacer(minLength: 0)
                    cornerButton("pin.fill", label: "Pin") { controller.togglePin(card) }
                }
                Spacer(minLength: 0)
                HStack {
                    cornerButton("pencil", label: "Annotate") { controller.annotate(card) }
                    Spacer(minLength: 0)
                    cornerButton("text.viewfinder", label: "Copy Text") { controller.copyText(card) }
                }
            }
            .padding(10)
        }
    }

    private func centerPill(
        _ title: LocalizedStringKey, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Text(title)
        }
        .buttonStyle(QuickAccessCenterPillStyle())
    }

    private func cornerButton(
        _ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(QuickAccessCornerCircleStyle())
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }
}

private struct QuickAccessCenterPillStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    private struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 13.5, weight: .semibold))
                .foregroundStyle(Color(white: 0.1))
                .lineLimit(1)
                .padding(.horizontal, 18)
                .frame(minWidth: 78, minHeight: 32)
                .background(
                    Capsule().fill(
                        Color.white.opacity(configuration.isPressed ? 0.78 : (hovered ? 0.98 : 0.88))
                    )
                )
                .shadow(color: Color.black.opacity(0.22), radius: 6, y: 2)
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.96 : (hovered ? 1.03 : 1))
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

private struct QuickAccessCornerCircleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    private struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .bold))
                .foregroundStyle(Color(white: 0.1))
                .frame(width: 28, height: 28)
                .background(
                    Circle().fill(
                        Color.white.opacity(configuration.isPressed ? 0.78 : (hovered ? 0.98 : 0.88))
                    )
                )
                .shadow(color: Color.black.opacity(0.22), radius: 5, y: 2)
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.94 : (hovered ? 1.06 : 1))
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}
