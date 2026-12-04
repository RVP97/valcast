import SwiftUI

struct CameraView: View {
    let coordinator: CameraCoordinator
    @State private var shutterClosed = false

    var body: some View {
        VStack(spacing: 0) {
            CameraStage(feed: coordinator.feed, mirrored: coordinator.mirrored)
                .frame(
                    width: Theme.Size.cameraStage.width,
                    height: Theme.Size.cameraStage.height)
                .opacity(shutterClosed ? 0.1 : 1)
            footer
        }
        .onChange(of: coordinator.shutterCount) { blinkShutter() }
        .frame(width: Theme.Size.cameraStage.width)
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(RoundedRectangle(cornerRadius: Theme.Radius.dialog, style: .continuous))
    }

    /// The camera's own blink, so ↵ visibly took the shot before the panel leaves.
    private func blinkShutter() {
        withAnimation(.easeIn(duration: 0.06)) {
            shutterClosed = true
        } completion: {
            withAnimation(.easeOut(duration: 0.22)) { shutterClosed = false }
        }
    }

    private var isLive: Bool {
        if case .live = coordinator.feed { return true }
        return false
    }

    private var footer: some View {
        HStack(spacing: Theme.Spacing.md) {
            if isLive {
                CameraButton(
                    title: String(localized: "Mirror"),
                    systemImage: "arrow.left.and.right.righttriangle.left.righttriangle.right",
                    emphasis: coordinator.mirrored ? .on : .secondary
                ) {
                    coordinator.mirrored.toggle()
                }
                if coordinator.canSwitchCamera {
                    CameraButton(
                        title: String(localized: "Switch Camera"),
                        systemImage: "arrow.triangle.2.circlepath.camera", emphasis: .secondary
                    ) {
                        coordinator.switchCamera()
                    }
                }
            }
            Spacer(minLength: Theme.Spacing.md)
            CameraButton(title: String(localized: "Close"), keyCaps: ["esc"], emphasis: .secondary) {
                coordinator.close()
            }
            if isLive {
                CameraButton(title: String(localized: "Take Photo"), keyCaps: ["↵"]) {
                    coordinator.takePhoto()
                }
            }
        }
        .padding(Theme.Spacing.xl)
    }
}
