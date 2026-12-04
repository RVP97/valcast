import AppKit
import QuartzCore
import SwiftUI

struct OnboardingFeatureCarousel: View {
    let animates: Bool

    private static let symbols =
        (SettingsSection.features.tabs + SettingsSection.launcher.tabs).map(\.systemImage)
        + [
            CommandID.calculatorHistory.sfSymbol, CommandID.openCamera.sfSymbol,
            CommandID.define.sfSymbol, "keyboard", SettingsTab.backup.systemImage
        ]

    var body: some View {
        let middle = Self.symbols.count / 2
        VStack(spacing: Theme.Spacing.sm) {
            Row(
                symbols: Array(Self.symbols[..<middle]), speed: Theme.Onboarding.carouselSpeed,
                reversed: false, animates: animates)
            Row(
                symbols: Array(Self.symbols[middle...]), speed: Theme.Onboarding.carouselSpeed * 0.85,
                reversed: true, animates: animates)
        }
        .frame(maxWidth: Theme.Onboarding.carouselWidth)
        .mask {
            LinearGradient(gradient: Theme.Onboarding.carouselFade, startPoint: .leading, endPoint: .trailing)
        }
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private struct Row: View {
        let symbols: [String]
        let speed: CGFloat
        let reversed: Bool
        let animates: Bool

        var body: some View {
            let step = Theme.Onboarding.featureIconSize + Theme.Spacing.md
            let loopWidth = step * CGFloat(symbols.count)
            let stagger = reversed ? step / 2 : 0
            MarqueeTrack(
                loopWidth: loopWidth, stagger: stagger, speed: speed,
                reversed: reversed, animates: animates
            ) {
                HStack(spacing: Theme.Spacing.md) {
                    ForEach(0...(symbols.count * 2), id: \.self) { index in
                        tile(symbols[index % symbols.count])
                    }
                }
                .fixedSize()
            }
            .frame(height: Theme.Onboarding.featureIconSize)
        }

        private func tile(_ symbol: String) -> some View {
            let shape = RoundedRectangle(cornerRadius: Theme.Radius.formField)
            return Image(systemName: symbol)
                .font(.system(size: Theme.Onboarding.featureSymbolSize, weight: .medium))
                .foregroundStyle(Theme.Colors.brand)
                .frame(width: Theme.Onboarding.featureIconSize, height: Theme.Onboarding.featureIconSize)
                .background {
                    shape.fill(Theme.Onboarding.featureIconFill)
                        .overlay {
                            shape.strokeBorder(
                                Theme.Onboarding.featureIconTopEdge, lineWidth: Theme.Size.hairline)
                            shape.strokeBorder(
                                Theme.Onboarding.featureIconBottomEdge, lineWidth: Theme.Size.hairline)
                        }
                        .padding(Theme.Spacing.xxs)
                }
        }
    }

    /// Drives the marquee via Core Animation so the app process does zero per-frame redraw work.
    private struct MarqueeTrack<Content: View>: NSViewRepresentable {
        let loopWidth: CGFloat
        let stagger: CGFloat
        let speed: CGFloat
        let reversed: Bool
        let animates: Bool
        let content: () -> Content

        func makeNSView(context: Context) -> TrackView<Content> {
            TrackView(rootView: content())
        }

        func updateNSView(_ view: TrackView<Content>, context: Context) {
            view.configure(
                loopWidth: loopWidth, stagger: stagger, speed: speed,
                reversed: reversed, animates: animates)
        }
    }

    @MainActor
    private final class TrackView<Content: View>: NSView {
        private static var animationKey: String { "marquee" }
        private let hosting: NSHostingView<Content>
        private var configured: (CGFloat, CGFloat, CGFloat, Bool, Bool)?

        init(rootView: Content) {
            hosting = NSHostingView(rootView: rootView)
            super.init(frame: .zero)
            wantsLayer = true
            layer?.masksToBounds = true
            hosting.wantsLayer = true
            hosting.sizingOptions = []
            addSubview(hosting)
        }

        @available(*, unavailable)
        required init?(coder: NSCoder) { fatalError() }

        override func layout() {
            super.layout()
            let size = hosting.fittingSize
            hosting.frame = CGRect(
                x: 0, y: (bounds.height - size.height) / 2, width: size.width, height: size.height)
        }

        func configure(
            loopWidth: CGFloat, stagger: CGFloat, speed: CGFloat, reversed: Bool, animates: Bool
        ) {
            let next = (loopWidth, stagger, speed, reversed, animates)
            if let current = configured, current == next { return }
            configured = next
            needsLayout = true
            guard let layer = hosting.layer else { return }
            layer.removeAnimation(forKey: Self.animationKey)
            let fromX = -stagger + (reversed ? -loopWidth : 0)
            let toX = -stagger + (reversed ? 0 : -loopWidth)
            layer.transform = CATransform3DMakeTranslation(fromX, 0, 0)
            guard animates, loopWidth > 0, speed > 0 else { return }
            let anim = CABasicAnimation(keyPath: "transform.translation.x")
            anim.fromValue = fromX
            anim.toValue = toX
            anim.duration = Double(loopWidth / speed)
            anim.repeatCount = .infinity
            anim.isRemovedOnCompletion = false
            layer.add(anim, forKey: Self.animationKey)
        }
    }
}
