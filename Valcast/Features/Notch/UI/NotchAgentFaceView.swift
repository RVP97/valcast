import SwiftUI

/// The closed wing's agent face, drawn from shapes so every expression change can spring.
struct NotchAgentFaceView: View {
    let mood: NotchAgentMood
    let reduceMotion: Bool
    var size: CGFloat = 20

    var body: some View {
        let motionAllowed = Motion.isEnabled && !reduceMotion
        let loops = mood.loops && motionAllowed && !ProcessInfo.processInfo.isLowPowerModeEnabled
        let expression = NotchAgentExpression.of(mood)
        // Paused when resting, so a static face schedules no frames at all.
        TimelineView(.animation(minimumInterval: 1.0 / 30, paused: !loops)) { timeline in
            NotchAgentFaceDrawing(
                expression: expression,
                tint: tint,
                pose: loops ? Pose(mood: mood, time: timeline.date.timeIntervalSinceReferenceDate) : Pose())
        }
        .frame(width: size, height: size)
        .background(tint.opacity(0.16), in: Circle())
        .keyframeAnimator(initialValue: CGSize.zero, trigger: motionAllowed ? mood : .idle) { face, nudge in
            face.offset(nudge)
        } keyframes: { _ in
            let hop: CGFloat = motionAllowed && mood == .done ? 1 : 0
            let shake: CGFloat = motionAllowed && mood == .error ? 1 : 0
            KeyframeTrack(\.width) {
                SpringKeyframe(-1.6 * shake, duration: 0.07)
                SpringKeyframe(1.6 * shake, duration: 0.09)
                SpringKeyframe(-0.8 * shake, duration: 0.09)
                SpringKeyframe(0, duration: 0.12)
            }
            KeyframeTrack(\.height) {
                SpringKeyframe(-2.5 * hop, duration: 0.16)
                SpringKeyframe(0, duration: 0.3, spring: .bouncy)
            }
        }
        .animation(motionAllowed ? .spring(response: 0.34, dampingFraction: 0.72) : nil, value: mood)
    }

    private var tint: Color {
        switch mood {
        case .idle: .white.opacity(0.72)
        case .working: .blue
        case .needsYou: .orange
        case .done: .green
        case .error: .red
        }
    }

    /// The looping part of a mood: where the eyes look, whether they blink, and a small bob.
    struct Pose: Equatable {
        var glance: CGFloat = 0
        var blink: CGFloat = 1
        var bob: CGFloat = 0

        init() {}

        init(mood: NotchAgentMood, time: TimeInterval) {
            let blinkPhase = time.truncatingRemainder(dividingBy: 3.6)
            blink = blinkPhase < 0.12 ? CGFloat(abs(blinkPhase - 0.06) / 0.06) : 1
            switch mood {
            case .working: glance = CGFloat(sin(time * 1.7))
            case .needsYou: bob = CGFloat(abs(sin(time * 3.2)))
            case .idle, .done, .error: break
            }
        }
    }
}

private struct NotchAgentFaceDrawing: View {
    let expression: NotchAgentExpression
    let tint: Color
    let pose: NotchAgentFaceView.Pose

    var body: some View {
        GeometryReader { proxy in
            let unit = proxy.size.width
            let eyeHeight = max(unit * 0.06, unit * 0.22 * expression.eyeOpenness * pose.blink)
            let eyeY = unit * 0.42
            let eyeSpread = unit * 0.17
            let glance = pose.glance * unit * 0.05
            ZStack {
                ForEach([-1.0, 1.0], id: \.self) { side in
                    Capsule()
                        .fill(tint)
                        .frame(width: unit * 0.1, height: eyeHeight)
                        .position(x: unit / 2 + side * eyeSpread + glance, y: eyeY)
                    Capsule()
                        .fill(tint)
                        .frame(width: unit * 0.16, height: max(1, unit * 0.05))
                        .rotationEffect(.degrees(-side * expression.browTilt * 24))
                        .position(x: unit / 2 + side * eyeSpread, y: eyeY - unit * 0.2)
                        .opacity(min(1, abs(expression.browTilt) * 1.6))
                }
                NotchAgentMouth(curve: expression.mouthCurve, width: expression.mouthWidth)
                    .stroke(tint, style: StrokeStyle(lineWidth: max(1, unit * 0.075), lineCap: .round))
            }
            .offset(y: -pose.bob * unit * 0.06)
        }
    }
}

/// A single stroke whose ends lift for a smile and drop for a frown.
private struct NotchAgentMouth: Shape {
    var curve: Double
    var width: Double

    var animatableData: AnimatablePair<Double, Double> {
        get { AnimatablePair(curve, width) }
        set {
            curve = newValue.first
            width = newValue.second
        }
    }

    func path(in rect: CGRect) -> Path {
        let unit = rect.width
        let half = unit * width / 2
        let baseline = unit * 0.7
        let depth = unit * 0.12 * curve
        var path = Path()
        path.move(to: CGPoint(x: rect.midX - half, y: baseline - depth / 2))
        path.addQuadCurve(
            to: CGPoint(x: rect.midX + half, y: baseline - depth / 2),
            control: CGPoint(x: rect.midX, y: baseline + depth))
        return path
    }
}
