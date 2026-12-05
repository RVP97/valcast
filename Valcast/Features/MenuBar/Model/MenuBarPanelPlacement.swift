import CoreGraphics
import Foundation

enum MenuBarPanelPlacement {
    static let topGap: CGFloat = 6
    static let horizontalMargin: CGFloat = 12

    /// Places the floating strip below the menu bar, anchored under the toggle and clamped on-screen.
    static func frame(
        contentSize: CGSize,
        toggleFrame: CGRect?,
        screenVisibleFrame: CGRect,
        avoidingNotchRightEdge: CGFloat? = nil
    ) -> CGRect {
        let clampedWidth = min(
            max(contentSize.width, 80),
            max(80, screenVisibleFrame.width - horizontalMargin * 2))
        let height = max(contentSize.height, 36)
        let preferredX: CGFloat
        if let toggleFrame {
            preferredX = toggleFrame.midX - clampedWidth / 2
        } else {
            preferredX = screenVisibleFrame.maxX - clampedWidth - horizontalMargin
        }
        let minX = screenVisibleFrame.minX + horizontalMargin
        let maxX = max(minX, screenVisibleFrame.maxX - clampedWidth - horizontalMargin)
        var originX = min(max(preferredX, minX), maxX)
        // On notched screens, keep the floating bar clear of the camera housing when it fits on the right.
        if let notchRight = avoidingNotchRightEdge,
            originX < notchRight + horizontalMargin,
            notchRight + horizontalMargin + clampedWidth <= screenVisibleFrame.maxX - horizontalMargin
        {
            originX = min(notchRight + horizontalMargin, maxX)
        }
        let originY = screenVisibleFrame.maxY - topGap - height
        return CGRect(
            x: originX.rounded(),
            y: originY.rounded(),
            width: clampedWidth.rounded(),
            height: height.rounded())
    }
}
