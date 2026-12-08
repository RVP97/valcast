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
    /// All-in-One only: a finished drag stays up with handles until an action is picked.
    let isAdjustable: Bool
    private(set) var isSettled = false
    private(set) var highlightedAction: ScreenCaptureAllInOneAction

    @ObservationIgnored private let screens: [Screen]
    @ObservationIgnored private let desktop: CGRect
    @ObservationIgnored private let primaryHeight: CGFloat
    @ObservationIgnored private let windows: [ScreenCaptureWindow]
    @ObservationIgnored private var anchor: CGPoint?
    @ObservationIgnored private var shape = ScreenCaptureGeometry.DragShape()
    /// Space held mid-drag: the selection travels with the pointer instead of resizing.
    @ObservationIgnored private var isMoving = false
    /// The window a settled selection came from, until a handle reshapes it into a region.
    @ObservationIgnored private var pickedWindow: ScreenCaptureWindow?
    @ObservationIgnored private var grip: ScreenCaptureSelectionGrip?
    @ObservationIgnored private var gripOrigin: (rect: CGRect, point: CGPoint)?

    init(
        screens: [Screen], primaryHeight: CGFloat, pointer: CGPoint, windows: [ScreenCaptureWindow],
        isAdjustable: Bool = false, highlightedAction: ScreenCaptureAllInOneAction = .screenshot
    ) {
        self.isAdjustable = isAdjustable
        self.highlightedAction = highlightedAction
        self.screens = screens
        self.primaryHeight = primaryHeight
        self.pointer = pointer
        self.windows = windows
        allowsWindows = !windows.isEmpty
        desktop = screens.reduce(CGRect.null) { $0.union($1.frame) }
    }

    var isDragging: Bool { anchor != nil || grip != nil }

    /// What a press at `point` would grab on a settled selection; nil starts a new selection.
    func grip(at point: CGPoint) -> ScreenCaptureSelectionGrip? {
        guard isSettled, mode == .region, let selection else { return nil }
        return ScreenCaptureAllInOneLayout.grip(at: point, in: selection)
    }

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
        if let grip = grip(at: point), let selection {
            self.grip = grip
            gripOrigin = (selection, point)
            return
        }
        isSettled = false
        pickedWindow = nil
        anchor = point
        selection = nil
    }

    func drag(to point: CGPoint) {
        let previous = pointer
        pointer = point
        if let grip, let gripOrigin {
            let delta = CGVector(dx: point.x - gripOrigin.point.x, dy: point.y - gripOrigin.point.y)
            selection = ScreenCaptureAllInOneLayout.adjusted(
                gripOrigin.rect, grip: grip, by: delta, within: desktop)
            if !grip.isMove || delta != .zero { pickedWindow = nil }
            return
        }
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
            guard isAdjustable else { return hoveredWindow.map(ScreenCaptureTarget.window) }
            settle(on: hoveredWindow)
            return nil
        case .region:
            drag(to: point)
            if grip != nil {
                grip = nil
                gripOrigin = nil
                if let selection, !ScreenCaptureGeometry.isCapturable(selection) { cancelSettled() }
                return nil
            }
            anchor = nil
            isMoving = false
            guard let selection, ScreenCaptureGeometry.isCapturable(selection) else {
                self.selection = nil
                return nil
            }
            if isAdjustable {
                isSettled = true
                return nil
            }
            let aligned = ScreenCaptureGeometry.pixelAligned(selection, scale: scale(for: selection))
            return .region(ScreenCaptureGeometry.flipped(aligned, primaryHeight: primaryHeight))
        }
    }

    /// The settled selection with what to do with it; a reshaped window becomes its region.
    func choose(_ action: ScreenCaptureAllInOneAction) -> ScreenCaptureAllInOneChoice? {
        guard isSettled, !isDragging, let selection else { return nil }
        highlightedAction = action
        if let pickedWindow, !action.needsRegion {
            return ScreenCaptureAllInOneChoice(target: .window(pickedWindow), action: action)
        }
        let clipped = ScreenCaptureGeometry.clamped(selection, to: desktop)
        guard ScreenCaptureGeometry.isCapturable(clipped) else { return nil }
        let aligned = ScreenCaptureGeometry.pixelAligned(clipped, scale: scale(for: clipped))
        let region = ScreenCaptureGeometry.flipped(aligned, primaryHeight: primaryHeight)
        return ScreenCaptureAllInOneChoice(target: .region(region), action: action)
    }

    private func settle(on window: ScreenCaptureWindow?) {
        guard let window else { return }
        mode = .region
        hoveredWindow = nil
        pickedWindow = window
        selection = ScreenCaptureGeometry.clamped(window.frame, to: desktop)
        isSettled = true
    }

    private func cancelSettled() {
        isSettled = false
        pickedWindow = nil
        selection = nil
    }

    func toggleMode() {
        guard allowsWindows, !isDragging else { return }
        mode = mode == .region ? .window : .region
        isSettled = false
        pickedWindow = nil
        selection = nil
        hoveredWindow = nil
        move(to: pointer)
    }

    private func scale(for rect: CGRect) -> CGFloat {
        ScreenCaptureGeometry.scale(for: rect, screens: screens.map { ($0.frame, $0.scale) })
    }
}
