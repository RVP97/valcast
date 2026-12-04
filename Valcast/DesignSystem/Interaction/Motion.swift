import SwiftUI

/// `AppCore` projects `AppSettings.animationsEnabled` here; global, so no surface can miss it.
@MainActor
enum Motion {
    static var isEnabled = true

    /// Zero while animations are off, so an AppKit animation group lands at once.
    static func duration(_ duration: TimeInterval) -> TimeInterval {
        isEnabled ? duration : 0
    }
}

extension View {
    /// Every hosting root applies this; the flag is read per transaction, so a toggle lands live.
    func motionScope() -> some View {
        transaction { transaction in
            guard !Motion.isEnabled else { return }
            transaction.animation = nil
            // Without it, a descendant's `.animation(_:value:)` would insert its own again.
            transaction.disablesAnimations = true
        }
    }
}

extension View {
    /// Settles a held control slightly inward; Reduce Motion keeps only its colour change.
    func pressScale(_ isPressed: Bool) -> some View {
        modifier(PressScale(isPressed: isPressed))
    }

    /// Holds a transient loading message back, so a fast answer never flashes it.
    func appearsAfterLoadingGrace() -> some View {
        modifier(LoadingGrace())
    }
}

/// A bare glyph button: dims and settles inward while held.
struct PressableGlyphButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .opacity(configuration.isPressed ? Theme.PressMotion.glyphOpacity : 1)
            .pressScale(configuration.isPressed)
    }
}

/// A plain button that darkens slightly and settles inward while held, never bouncing.
struct PressableButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .brightness(configuration.isPressed ? Theme.PressMotion.darken : 0)
            .pressScale(configuration.isPressed)
    }
}

private struct PressScale: ViewModifier {
    let isPressed: Bool
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    func body(content: Content) -> some View {
        content
            .scaleEffect(isPressed && !reduceMotion ? Theme.PressMotion.scale : 1)
            .animation(Theme.PressMotion.animation, value: isPressed)
    }
}

private struct LoadingGrace: ViewModifier {
    @State private var visible = false

    func body(content: Content) -> some View {
        content
            .opacity(visible ? 1 : 0)
            .task {
                guard (try? await Task.sleep(for: .seconds(Theme.Duration.loadingGrace))) != nil
                else { return }
                withAnimation(.easeOut(duration: Theme.Duration.hover)) { visible = true }
            }
    }
}
