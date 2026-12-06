import SwiftUI

/// The island's fill: solid black, or Liquid Glass once open with the camera housing kept black.
struct NotchIslandSurface: View {
    let shape: NotchShape
    let borderShape: NotchBorderShape
    let expanded: Bool
    let isPill: Bool
    /// The closed notch's own silhouette, drawn black over open glass; nil off a hardware notch.
    let housing: NotchShape?
    let housingSize: CGSize
    /// False while closed and idle, so a glass island costs nothing until it opens.
    let mountsGlass: Bool
    let material: NotchIslandMaterial

    @Environment(\.accessibilityReduceTransparency) private var reduceTransparency

    /// Keeps white type legible on glass over a bright desktop.
    private static let glassScrim = 0.42

    var body: some View {
        let glass = material == .glass && !reduceTransparency && mountsGlass
        ZStack(alignment: .top) {
            if glass {
                GlassEffectContainer {
                    Color.clear.glassEffect(.regular, in: shape)
                }
                .overlay { shape.fill(.black.opacity(Self.glassScrim)) }
                .overlay(alignment: .top) {
                    if let housing {
                        housing.fill(.black)
                            .frame(width: housingSize.width, height: housingSize.height)
                    }
                }
                .environment(\.colorScheme, .dark)
                .opacity(expanded ? 1 : 0)
            }
            shape
                .fill(.black)
                .opacity(glass && expanded ? 0 : 1)
        }
        .overlay {
            borderShape
                .stroke(
                    LinearGradient(
                        colors: [
                            .white.opacity(expanded ? 0.22 : 0.18),
                            .white.opacity(expanded ? 0.11 : 0.12)
                        ],
                        startPoint: .top,
                        endPoint: .bottom),
                    lineWidth: 0.5)
                .opacity(expanded || isPill ? 1 : 0)
        }
        .shadow(
            color: .black.opacity(expanded ? 0.56 : (isPill ? 0.34 : 0)),
            radius: expanded ? 22 : 8,
            y: expanded ? 10 : 3)
    }
}
