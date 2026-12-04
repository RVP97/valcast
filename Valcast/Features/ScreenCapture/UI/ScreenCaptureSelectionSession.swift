import CoreGraphics
import Observation

/// One selection in progress, shared by every display's overlay; all points are AppKit-global.
@MainActor
@Observable
final class ScreenCaptureSelectionSession {
    enum Mode {
        case region
        case window
    }

    struct Screen {
        let frame: CGRect
        let scale: CGFloat
    }

    let allowsWindows: Bool
    private(set) var mode: Mode = .region
    private(set) var selection: CGRect?
    private(set) var pointer: CGPoint
    private(set) var hoveredWindow: ScreenCaptureWindow?
    private(set) var isZooming = false

    @ObservationIgnored private let screens: [Screen]
    @ObservationIgnored private let desktop: CGRect
    @ObservationIgnored private let primaryHeight: CGFloat
    @ObservationIgnored private let windows: [ScreenCaptureWindow]
    @ObservationIgnored private var anchor: CGPoint?
    @ObservationIgnored private var shape = ScreenCaptureGeometry.DragShape()
    /// Space held mid-drag: the selection travels with the pointer instead of resizing.
    @ObservationIgnored private var isMoving = false

    init(
        screens: [Screen], primaryHeight: CGFloat, pointer: CGPoint, windows: [ScreenCaptureWindow]
    ) {
        self.screens = screens
        self.primaryHeight = primaryHeight
        self.pointer = pointer
        self.windows = windows
        allowsWindows = !windows.isEmpty
        desktop = screens.reduce(CGRect.null) { $0.union($1.frame) }
    }

    var isDragging: Bool { anchor != nil }

    /// The selection's size in the pixels the capture will have, for the readout.
    var pixelSize: (width: Int, height: Int)? {
        guard let selection else { return nil }
        return ScreenCaptureGeometry.pixelSize(of: selection, scale: scale(for: selection))
    }

    func move(to point: CGPoint) {
        pointer = point
        guard mode == .window else { return }
        let window = ScreenCaptureGeometry.window(at: point, in: windows)
        if window != hoveredWindow { hoveredWindow = window }
    }

    func begin(at point: CGPoint) {
        pointer = point
        guard mode == .region else { return }
        anchor = point
        selection = nil
    }

    func drag(to point: CGPoint) {
        let previous = pointer
        pointer = point
        guard var anchor else { return }
        if isMoving {
            anchor.x += point.x - previous.x
            anchor.y += point.y - previous.y
            self.anchor = anchor
        }
        let rect = ScreenCaptureGeometry.rect(from: anchor, to: point, shape: shape)
        selection = ScreenCaptureGeometry.clamped(rect, to: desktop)
    }

    /// A modifier pressed without moving the mouse still reshapes the selection at once.
    func reshape(_ shape: ScreenCaptureGeometry.DragShape) {
        guard shape != self.shape else { return }
        self.shape = shape
        if isDragging { drag(to: pointer) }
    }

    func setMoving(_ moving: Bool) {
        isMoving = moving && isDragging
    }

    func setZooming(_ zooming: Bool) {
        if isZooming != zooming { isZooming = zooming }
    }

    /// The target the release settled on; nil keeps the overlay up for another try.
    func end(at point: CGPoint) -> ScreenCaptureTarget? {
        switch mode {
        case .window:
            move(to: point)
            return hoveredWindow.map(ScreenCaptureTarget.window)
        case .region:
            drag(to: point)
            anchor = nil
            isMoving = false
            guard let selection, ScreenCaptureGeometry.isCapturable(selection) else {
                self.selection = nil
                return nil
            }
            let aligned = ScreenCaptureGeometry.pixelAligned(selection, scale: scale(for: selection))
            return .region(ScreenCaptureGeometry.flipped(aligned, primaryHeight: primaryHeight))
        }
    }

    func toggleMode() {
        guard allowsWindows, anchor == nil else { return }
        mode = mode == .region ? .window : .region
        selection = nil
        hoveredWindow = nil
        move(to: pointer)
    }

    private func scale(for rect: CGRect) -> CGFloat {
        ScreenCaptureGeometry.scale(for: rect, screens: screens.map { ($0.frame, $0.scale) })
    }
}
