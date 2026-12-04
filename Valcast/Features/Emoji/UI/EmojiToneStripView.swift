import SwiftUI

/// The selected cell's bounds, for the strip drawn above the scroll view rather than inside it.
struct EmojiToneAnchorKey: PreferenceKey {
    static let defaultValue: Anchor<CGRect>? = nil

    static func reduce(value: inout Anchor<CGRect>?, nextValue: () -> Anchor<CGRect>?) {
        value = value ?? nextValue()
    }
}

enum EmojiToneStripMotion {
    static let appearScale: CGFloat = 0.92
    static let appear = Animation.spring(duration: 0.2, bounce: 0)
}

/// Six variants of one emoji; the highlight follows ←/→ at once, a click picks.
struct EmojiToneStripView: View {
    @Environment(\.metrics) private var metrics
    let entry: EmojiEntry
    let selectedIndex: Int
    let onPick: (Int) -> Void

    @State private var hovered: Int?
    @State private var pressed: Int?

    static let cellSize: CGFloat = 40
    static let spacing: CGFloat = 4
    static let padding: CGFloat = 6

    static var size: CGSize {
        let count = CGFloat(EmojiToneStrip.tones.count)
        let width = cellSize * count + spacing * (count - 1) + padding * 2
        return CGSize(width: width, height: cellSize + padding * 2)
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.menuPanel, style: .continuous)
        HStack(spacing: Self.spacing) {
            ForEach(EmojiToneStrip.tones.indices, id: \.self) { index in
                cell(index)
            }
        }
        .padding(Self.padding)
        .glassEffect(.regular, in: shape)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Emoji skin tone"))
    }

    private func cell(_ index: Int) -> some View {
        let tone = EmojiToneStrip.tones[index]
        let shape = RoundedRectangle(cornerRadius: metrics.radius.menuRow, style: .continuous)
        let isPressed = pressed == index
        return Text(entry.display(tone: tone))
            .font(.system(size: Self.cellSize * 0.6))
            .frame(width: Self.cellSize, height: Self.cellSize)
            .background(shape.fill(fill(index)))
            .contentShape(shape)
            .pressScale(isPressed)
            .animation(.easeOut(duration: Theme.Duration.hover), value: hovered == index)
            .onHover { inside in
                if inside {
                    hovered = index
                } else if hovered == index {
                    hovered = nil
                }
            }
            .gesture(
                DragGesture(minimumDistance: 0)
                    .onChanged { value in
                        let inside = CGRect(origin: .zero, size: CGSize(
                            width: Self.cellSize, height: Self.cellSize)).contains(value.location)
                        pressed = inside ? index : nil
                    }
                    .onEnded { _ in
                        let picked = pressed == index
                        pressed = nil
                        if picked { onPick(index) }
                    }
            )
            .accessibilityElement()
            .accessibilityLabel(Text(tone.title))
            .accessibilityAddTraits(index == selectedIndex ? [.isButton, .isSelected] : .isButton)
            .accessibilityAction { onPick(index) }
    }

    /// The keyboard highlight is the selection fill; a press darkens to it, hover stays fainter.
    private func fill(_ index: Int) -> Color {
        if index == selectedIndex || pressed == index { return Theme.Colors.selection }
        if hovered == index { return Theme.Colors.rowHover }
        return .clear
    }
}
