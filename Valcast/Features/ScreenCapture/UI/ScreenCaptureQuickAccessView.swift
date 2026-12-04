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
        return .offset(x: stack.corner.outward * travel)
            .combined(with: .scale(scale: 0.94))
            .combined(with: .opacity)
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
                .blur(radius: card.isHovered && !card.isDraggingOut ? 3 : 0)
            ScreenCaptureQuickAccessSurface(card: card, corner: corner, controller: controller)
            if card.isHovered, !card.isDraggingOut {
                controls.transition(.opacity.combined(with: .scale(scale: 0.97)))
            }
        }
        .frame(width: card.size.width, height: card.size.height)
        .background(Theme.Colors.screenCaptureCardBackdrop)
        .clipShape(shape)
        .overlay { shape.strokeBorder(Color.white.opacity(0.18), lineWidth: 0.75) }
        .shadow(color: Color.black.opacity(0.42), radius: 20, y: 9)
        .opacity(card.isDraggingOut ? 0.45 : 1)
        .offset(x: card.swipeOffset)
        .onHover { controller.hover(card, $0) }
        .animation(.spring(duration: 0.22, bounce: 0), value: card.isHovered)
        .animation(.easeOut(duration: Theme.Duration.hover), value: card.isDraggingOut)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Screenshot preview"))
    }

    private var controls: some View {
        ZStack {
            Color.black.opacity(0.36)
                .allowsHitTesting(false)

            VStack {
                HStack {
                    closeButton { controller.close(card) }
                    Spacer(minLength: 0)
                }
                Spacer(minLength: 0)
            }
            .padding(9)

            HStack(spacing: 8) {
                centerPill("Copy", symbol: "doc.on.doc") { controller.copy(card) }
                centerPill(
                    card.savedURL == nil ? LocalizedStringKey("Save") : LocalizedStringKey("Reveal"),
                    symbol: card.savedURL == nil ? "square.and.arrow.down" : "folder"
                ) { controller.save(card) }
            }

            VStack {
                Spacer(minLength: 0)
                HStack(spacing: 2) {
                    toolbarButton("pencil", label: "Annotate") { controller.annotate(card) }
                    toolbarButton("pin.fill", label: "Pin") { controller.togglePin(card) }
                    toolbarButton("text.viewfinder", label: "Copy Text") { controller.copyText(card) }
                }
                .padding(.horizontal, 5)
                .padding(.vertical, 4)
                .background(Color(white: 0.10, opacity: 0.80), in: Capsule())
                .overlay(Capsule().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                .shadow(color: Color.black.opacity(0.32), radius: 8, y: 3)
            }
            .padding(.bottom, 9)
        }
    }

    private func centerPill(
        _ title: LocalizedStringKey, symbol: String, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            HStack(spacing: 5) {
                Image(systemName: symbol)
                    .font(.system(size: 11, weight: .semibold))
                Text(title)
            }
        }
        .buttonStyle(QuickAccessCenterPillStyle())
    }

    private func closeButton(action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Image(systemName: "xmark")
        }
        .buttonStyle(QuickAccessCloseCircleStyle())
        .help(Text("Close"))
        .accessibilityLabel(Text("Close"))
    }

    private func toolbarButton(
        _ symbol: String, label: LocalizedStringKey, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
        }
        .buttonStyle(QuickAccessToolbarIconStyle())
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
                .font(.system(size: 12.5, weight: .semibold))
                .foregroundStyle(Color(white: 0.1))
                .lineLimit(1)
                .padding(.horizontal, 13)
                .frame(minHeight: 30)
                .background(
                    Capsule().fill(
                        Color.white.opacity(configuration.isPressed ? 0.78 : (hovered ? 0.99 : 0.90))
                    )
                )
                .shadow(color: Color.black.opacity(0.24), radius: 6, y: 2)
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.95 : (hovered ? 1.04 : 1))
                .animation(.spring(duration: 0.2, bounce: 0.15), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

private struct QuickAccessCloseCircleStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    private struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 10.5, weight: .bold))
                .foregroundStyle(Color.white.opacity(hovered ? 1 : 0.88))
                .frame(width: 24, height: 24)
                .background(
                    Circle().fill(
                        hovered
                            ? Color.red.opacity(configuration.isPressed ? 0.72 : 0.86)
                            : Color(white: 0.12, opacity: 0.78)
                    )
                )
                .overlay(Circle().strokeBorder(Color.white.opacity(0.18), lineWidth: 0.5))
                .shadow(color: Color.black.opacity(0.26), radius: 4, y: 1.5)
                .contentShape(Circle())
                .scaleEffect(configuration.isPressed ? 0.92 : (hovered ? 1.08 : 1))
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}

private struct QuickAccessToolbarIconStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        StyleBody(configuration: configuration)
    }

    private struct StyleBody: View {
        let configuration: ButtonStyleConfiguration
        @State private var hovered = false

        var body: some View {
            configuration.label
                .font(.system(size: 12, weight: .semibold))
                .foregroundStyle(Color.white.opacity(hovered ? 1 : 0.82))
                .frame(width: 30, height: 26)
                .background(
                    Capsule().fill(
                        hovered ? Color.white.opacity(configuration.isPressed ? 0.14 : 0.22) : .clear
                    )
                )
                .contentShape(Capsule())
                .scaleEffect(configuration.isPressed ? 0.92 : 1)
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
                .onHover { hovered = $0 }
        }
    }
}
