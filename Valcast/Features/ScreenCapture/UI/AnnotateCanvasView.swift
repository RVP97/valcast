import AppKit
import SwiftUI

/// High-FPS AppKit canvas matching CleanShot X: live cursors, blue circular handles, crop brackets, and direct manipulation.
struct AnnotateCanvasView: NSViewRepresentable {
    let session: AnnotateSession
    let renderToken: Int
    let onCommitTextIfNeeded: () -> Void
    let onBeginTextEdit: (CGPoint, UUID?, String) -> Void

    func makeNSView(context: Context) -> AnnotateCanvasNSView {
        let view = AnnotateCanvasNSView()
        view.session = session
        view.onCommitTextIfNeeded = onCommitTextIfNeeded
        view.onBeginTextEdit = onBeginTextEdit
        return view
    }

    func updateNSView(_ nsView: AnnotateCanvasNSView, context: Context) {
        nsView.session = session
        nsView.onCommitTextIfNeeded = onCommitTextIfNeeded
        nsView.onBeginTextEdit = onBeginTextEdit
        nsView.needsDisplay = true
        nsView.refreshCursorForCurrentMouse()
    }
}

@MainActor
final class AnnotateCanvasNSView: NSView {
    private enum DragMode {
        case none
        case drawNew(start: CGPoint)
        case moveItem(id: UUID, original: AnnotateItem, startImagePt: CGPoint)
        case resizeHandle(id: UUID, original: AnnotateItem, handle: AnnotateHandle)
        case cropResize(handle: AnnotateHandle, original: CGRect)
        case cropMove(original: CGRect, startImagePt: CGPoint)
    }

    weak var session: AnnotateSession?
    var onCommitTextIfNeeded: (() -> Void)?
    var onBeginTextEdit: ((CGPoint, UUID?, String) -> Void)?

    private var dragMode: DragMode = .none
    private var hoveredItemID: UUID?
    private var hoveredHandle: AnnotateHandle?
    private var hoveredCropHandle: AnnotateHandle?
    private var isDragging = false

    private static let nwseCursor: NSCursor = makeDiagonalCursor(slash: false)
    private static let neswCursor: NSCursor = makeDiagonalCursor(slash: true)

    override var isFlipped: Bool { true }
    override var acceptsFirstResponder: Bool { true }
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        trackingAreas.forEach(removeTrackingArea)
        addTrackingArea(
            NSTrackingArea(
                rect: .zero,
                options: [.mouseMoved, .mouseEnteredAndExited, .cursorUpdate, .activeInKeyWindow, .inVisibleRect],
                owner: self))
    }

    override func cursorUpdate(with event: NSEvent) {
        refreshCursorForCurrentMouse()
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredItemID != nil || hoveredHandle != nil || hoveredCropHandle != nil {
            hoveredItemID = nil
            hoveredHandle = nil
            hoveredCropHandle = nil
            needsDisplay = true
        }
        NSCursor.arrow.set()
    }

    override func magnify(with event: NSEvent) {
        guard let session else { return }
        let currentScale: CGFloat
        switch session.zoomMode {
        case .fit: currentScale = 1.0
        case .scale(let s): currentScale = s
        }
        let next = min(max(currentScale * (1 + event.magnification), 0.25), 3.0)
        session.zoomMode = .scale(next)
        needsDisplay = true
    }

    // MARK: - Geometry

    func displayRect() -> CGRect {
        guard let session else { return .zero }
        let rendered = session.rendered
        let imgSize = CGSize(width: rendered.width, height: rendered.height)
        guard imgSize.width > 0, imgSize.height > 0, bounds.width > 0, bounds.height > 0 else { return .zero }

        switch session.zoomMode {
        case .fit:
            let insetBounds = bounds.insetBy(dx: 28, dy: 28)
            guard insetBounds.width > 0, insetBounds.height > 0 else { return .zero }
            let scale = min(insetBounds.width / imgSize.width, insetBounds.height / imgSize.height, 1.0)
            let w = (imgSize.width * scale).rounded()
            let h = (imgSize.height * scale).rounded()
            return CGRect(
                x: ((bounds.width - w) / 2).rounded(),
                y: ((bounds.height - h) / 2).rounded(),
                width: w, height: h)
        case .scale(let factor):
            let backing = window?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
            let w = ((imgSize.width / backing) * factor).rounded()
            let h = ((imgSize.height / backing) * factor).rounded()
            return CGRect(
                x: ((bounds.width - w) / 2).rounded(),
                y: ((bounds.height - h) / 2).rounded(),
                width: w, height: h)
        }
    }

    private func contentTransform(in display: CGRect) -> (origin: CGPoint, scale: CGFloat) {
        guard let session else { return (.zero, 1) }
        let renderedSize = CGSize(width: session.rendered.width, height: session.rendered.height)
        guard renderedSize.width > 0, renderedSize.height > 0, display.width > 0 else { return (.zero, 1) }
        let displayScale = display.width / renderedSize.width
        let cropOrigin = session.state.cropRect?.standardized.origin ?? .zero
        if session.state.background.isEnabled {
            let croppedSize: CGSize = {
                if let crop = session.state.cropRect?.standardized, crop.width >= 4, crop.height >= 4 {
                    return crop.size
                }
                return CGSize(width: session.source.width, height: session.source.height)
            }()
            let layout = session.state.background.layout(for: croppedSize)
            let origin = CGPoint(
                x: display.minX + layout.imageRect.minX * displayScale - cropOrigin.x * displayScale,
                y: display.minY + layout.imageRect.minY * displayScale - cropOrigin.y * displayScale)
            return (origin, displayScale)
        }
        return (
            CGPoint(x: display.minX - cropOrigin.x * displayScale, y: display.minY - cropOrigin.y * displayScale),
            displayScale
        )
    }

    private func imagePoint(for viewPt: CGPoint, in display: CGRect) -> CGPoint? {
        let (origin, scale) = contentTransform(in: display)
        guard scale > 0 else { return nil }
        return CGPoint(x: (viewPt.x - origin.x) / scale, y: (viewPt.y - origin.y) / scale)
    }

    private func viewPoint(for imgPt: CGPoint, in display: CGRect) -> CGPoint {
        let (origin, scale) = contentTransform(in: display)
        return CGPoint(x: origin.x + imgPt.x * scale, y: origin.y + imgPt.y * scale)
    }

    private func viewRect(for imgRect: CGRect, in display: CGRect) -> CGRect {
        let (origin, scale) = contentTransform(in: display)
        return CGRect(
            x: origin.x + imgRect.minX * scale,
            y: origin.y + imgRect.minY * scale,
            width: imgRect.width * scale,
            height: imgRect.height * scale)
    }

    // MARK: - Hit Testing

    private func activeDisplayItem(for id: UUID) -> AnnotateItem? {
        guard let session else { return nil }
        if session.replacingItemID == id, let draft = session.draftItem {
            return draft
        }
        return session.state.items.first(where: { $0.id == id })
    }

    private func hitTestHandle(at viewPt: CGPoint, in display: CGRect) -> (UUID, AnnotateHandle)? {
        guard let session, let selID = session.selectedItemID,
            let item = activeDisplayItem(for: selID)
        else { return nil }
        for (handle, imgPt) in item.handles {
            let vp = viewPoint(for: imgPt, in: display)
            if hypot(viewPt.x - vp.x, viewPt.y - vp.y) <= 10 {
                return (selID, handle)
            }
        }
        return nil
    }

    private func hitTestCropHandle(at viewPt: CGPoint, cropViewRect: CGRect) -> AnnotateHandle? {
        let points: [(AnnotateHandle, CGPoint)] = [
            (.topLeft, CGPoint(x: cropViewRect.minX, y: cropViewRect.minY)),
            (.topRight, CGPoint(x: cropViewRect.maxX, y: cropViewRect.minY)),
            (.bottomRight, CGPoint(x: cropViewRect.maxX, y: cropViewRect.maxY)),
            (.bottomLeft, CGPoint(x: cropViewRect.minX, y: cropViewRect.maxY)),
            (.top, CGPoint(x: cropViewRect.midX, y: cropViewRect.minY)),
            (.bottom, CGPoint(x: cropViewRect.midX, y: cropViewRect.maxY)),
            (.left, CGPoint(x: cropViewRect.minX, y: cropViewRect.midY)),
            (.right, CGPoint(x: cropViewRect.maxX, y: cropViewRect.midY))
        ]
        for (handle, pt) in points where hypot(viewPt.x - pt.x, viewPt.y - pt.y) <= 13 {
            return handle
        }
        return nil
    }

    // MARK: - Pointer Events

    override func mouseMoved(with event: NSEvent) {
        let viewPt = convert(event.locationInWindow, from: nil)
        updateHover(at: viewPt)
    }

    func refreshCursorForCurrentMouse() {
        guard let window else { return }
        let viewPt = convert(window.mouseLocationOutsideOfEventStream, from: nil)
        guard bounds.contains(viewPt) else { return }
        applyCursor(at: viewPt)
    }

    private func updateHover(at viewPt: CGPoint) {
        guard let session else { return }
        let display = displayRect()
        var nextHandle: AnnotateHandle?
        var nextCropHandle: AnnotateHandle?
        var nextItem: UUID?

        if session.activeTool == .crop {
            let cropImg = session.draftCropRect ?? CGRect(
                x: 0, y: 0, width: session.source.width, height: session.source.height)
            let cropView = viewRect(for: cropImg, in: display)
            nextCropHandle = hitTestCropHandle(at: viewPt, cropViewRect: cropView)
        } else {
            if let (_, handle) = hitTestHandle(at: viewPt, in: display) {
                nextHandle = handle
            } else if let imgPt = imagePoint(for: viewPt, in: display) {
                let (_, scale) = contentTransform(in: display)
                let tol = max(12 / max(scale, 0.2), 10)
                if let hit = session.state.items.reversed().first(where: { $0.hitTest(point: imgPt, tolerance: tol) }) {
                    if session.activeTool == .select || hit.id == session.selectedItemID {
                        nextItem = hit.id
                    }
                }
            }
        }

        if nextHandle != hoveredHandle || nextItem != hoveredItemID || nextCropHandle != hoveredCropHandle {
            hoveredHandle = nextHandle
            hoveredItemID = nextItem
            hoveredCropHandle = nextCropHandle
            needsDisplay = true
        }
        applyCursor(at: viewPt)
    }

    private func applyCursor(at viewPt: CGPoint) {
        guard let session else { return }
        if isDragging {
            switch dragMode {
            case .moveItem, .cropMove:
                NSCursor.closedHand.set()
            case .resizeHandle(_, _, let h), .cropResize(let h, _):
                cursor(for: h).set()
            default:
                NSCursor.crosshair.set()
            }
            return
        }

        if let h = hoveredCropHandle ?? hoveredHandle {
            cursor(for: h).set()
            return
        }

        if session.activeTool == .crop {
            let cropImg = session.draftCropRect ?? CGRect(
                x: 0, y: 0, width: session.source.width, height: session.source.height)
            let cropView = viewRect(for: cropImg, in: displayRect())
            if cropView.contains(viewPt) {
                NSCursor.openHand.set()
            } else {
                NSCursor.crosshair.set()
            }
            return
        }

        if hoveredItemID != nil {
            NSCursor.openHand.set()
            return
        }

        switch session.activeTool {
        case .select:
            NSCursor.arrow.set()
        case .text:
            NSCursor.iBeam.set()
        default:
            NSCursor.crosshair.set()
        }
    }

    private func cursor(for handle: AnnotateHandle) -> NSCursor {
        switch handle {
        case .topLeft, .bottomRight: Self.nwseCursor
        case .topRight, .bottomLeft: Self.neswCursor
        case .top, .bottom: .resizeUpDown
        case .left, .right: .resizeLeftRight
        case .start, .end: .pointingHand
        }
    }

    override func mouseDown(with event: NSEvent) {
        guard let session else { return }
        onCommitTextIfNeeded?()
        let viewPt = convert(event.locationInWindow, from: nil)
        let display = displayRect()
        guard let imgPt = imagePoint(for: viewPt, in: display) else { return }

        // 1) Crop mode direct manipulation (corners, edges, or move crop frame).
        if session.activeTool == .crop {
            let currentCrop = session.draftCropRect ?? CGRect(
                x: 0, y: 0, width: session.source.width, height: session.source.height)
            session.draftCropRect = currentCrop
            let cropView = viewRect(for: currentCrop, in: display)
            if event.clickCount == 2, cropView.contains(viewPt) {
                session.applyCrop()
                return
            }
            if let handle = hitTestCropHandle(at: viewPt, cropViewRect: cropView) {
                dragMode = .cropResize(handle: handle, original: currentCrop)
                isDragging = true
                applyCursor(at: viewPt)
                return
            }
            if cropView.contains(viewPt) {
                dragMode = .cropMove(original: currentCrop, startImagePt: imgPt)
                isDragging = true
                applyCursor(at: viewPt)
                return
            }
            dragMode = .drawNew(start: imgPt)
            isDragging = true
            applyCursor(at: viewPt)
            return
        }

        // 2) Active selection handle always wins, even when a drawing tool is active (CleanShot X behavior!).
        if let (selID, handle) = hitTestHandle(at: viewPt, in: display),
            let original = session.state.items.first(where: { $0.id == selID })
        {
            dragMode = .resizeHandle(id: selID, original: original, handle: handle)
            isDragging = true
            applyCursor(at: viewPt)
            return
        }

        let (_, scale) = contentTransform(in: display)
        let tol = max(12 / max(scale, 0.2), 10)

        // 3) Double-click any text annotation to edit it in place.
        if event.clickCount == 2,
            let hit = session.state.items.reversed().first(where: { $0.hitTest(point: imgPt, tolerance: tol) }),
            case .text(let origin, let text, _, _, _) = hit.kind
        {
            session.selectedItemID = hit.id
            onBeginTextEdit?(origin, hit.id, text)
            return
        }

        // 4) Select mode or dragging the already-selected item's body moves it cleanly without ghosting.
        if session.activeTool == .select {
            if let hit = session.state.items.reversed().first(where: { $0.hitTest(point: imgPt, tolerance: tol) }) {
                session.selectItem(hit.id)
                dragMode = .moveItem(id: hit.id, original: hit, startImagePt: imgPt)
                isDragging = true
                applyCursor(at: viewPt)
                needsDisplay = true
                return
            }
            session.selectedItemID = nil
            dragMode = .none
            needsDisplay = true
            return
        }

        // Even while a draw tool is active, clicking the currently selected item's body lets you reposition it.
        if let selID = session.selectedItemID,
            let selected = session.state.items.first(where: { $0.id == selID }),
            selected.hitTest(point: imgPt, tolerance: tol),
            session.activeTool != .counter, session.activeTool != .text
        {
            dragMode = .moveItem(id: selID, original: selected, startImagePt: imgPt)
            isDragging = true
            applyCursor(at: viewPt)
            return
        }

        // 5) One-click tools: Counter & Text.
        if session.activeTool == .counter {
            let style = session.toolDefaults[.counter]
            let item = AnnotateItem(kind: .counter(
                center: imgPt, number: session.state.nextCounter,
                radius: 16, color: style.color))
            session.commitItem(item, incrementCounter: true)
            needsDisplay = true
            return
        }

        if session.activeTool == .text {
            session.selectedItemID = nil
            onBeginTextEdit?(imgPt, nil, "")
            return
        }

        // 6) Drag-to-draw tool.
        session.selectedItemID = nil
        dragMode = .drawNew(start: imgPt)
        isDragging = true
        applyCursor(at: viewPt)
        needsDisplay = true
    }

    override func mouseDragged(with event: NSEvent) {
        guard let session else { return }
        let viewPt = convert(event.locationInWindow, from: nil)
        let display = displayRect()
        guard let imgPt = imagePoint(for: viewPt, in: display) else { return }
        let shift = event.modifierFlags.contains(.shift)

        switch dragMode {
        case .none:
            break

        case .moveItem(let id, let original, let startPt):
            let delta = CGSize(width: imgPt.x - startPt.x, height: imgPt.y - startPt.y)
            session.replacingItemID = id
            session.draftItem = original.translated(by: delta)
            session.rerender()
            needsDisplay = true

        case .resizeHandle(let id, let original, let handle):
            session.replacingItemID = id
            session.draftItem = original.resized(handle: handle, to: imgPt, shift: shift)
            session.rerender()
            needsDisplay = true

        case .cropResize(let handle, let original):
            let boundsRect = CGRect(x: 0, y: 0, width: session.source.width, height: session.source.height)
            let clampedPt = CGPoint(
                x: min(max(imgPt.x, boundsRect.minX), boundsRect.maxX),
                y: min(max(imgPt.y, boundsRect.minY), boundsRect.maxY))
            var next = AnnotateItem.resizedRect(
                original, handle: handle, to: clampedPt, keepSquare: shift)
            if let ratio = session.cropAspectRatio.value {
                next = applyAspect(ratio, to: next, bounds: boundsRect)
            }
            session.draftCropRect = next.intersection(boundsRect)
            needsDisplay = true

        case .cropMove(let original, let startPt):
            let boundsRect = CGRect(x: 0, y: 0, width: session.source.width, height: session.source.height)
            let dx = imgPt.x - startPt.x
            let dy = imgPt.y - startPt.y
            let x = min(max(original.minX + dx, 0), max(0, boundsRect.width - original.width))
            let y = min(max(original.minY + dy, 0), max(0, boundsRect.height - original.height))
            session.draftCropRect = CGRect(x: x, y: y, width: original.width, height: original.height)
            needsDisplay = true

        case .drawNew(let startPt):
            if session.activeTool == .crop {
                let boundsRect = CGRect(x: 0, y: 0, width: session.source.width, height: session.source.height)
                var next = makeRect(from: startPt, to: imgPt, square: shift).intersection(boundsRect)
                if let ratio = session.cropAspectRatio.value, next.width >= 4, next.height >= 4 {
                    next = applyAspect(ratio, to: next, bounds: boundsRect)
                }
                session.draftCropRect = next
                needsDisplay = true
                return
            }

            if session.activeTool == .freehand || session.activeTool == .highlighter {
                var points: [CGPoint]
                if case .freehand(let existing, _, _, _) = session.draftItem?.kind {
                    points = existing
                } else {
                    points = [startPt]
                }
                if hypot(imgPt.x - (points.last?.x ?? 0), imgPt.y - (points.last?.y ?? 0)) >= 2 {
                    points.append(imgPt)
                }
                let style = session.activeStyle
                session.draftItem = AnnotateItem(kind: .freehand(
                    points: points, strokeWidth: style.strokeWidth,
                    color: style.color, isHighlighter: session.activeTool == .highlighter))
                session.rerender()
                needsDisplay = true
                return
            }

            session.draftItem = makeDragItem(
                tool: session.activeTool, start: startPt, current: imgPt, shift: shift, session: session)
            session.rerender()
            needsDisplay = true
        }
    }

    override func mouseUp(with event: NSEvent) {
        guard let session else { return }
        defer {
            dragMode = .none
            isDragging = false
            let pt = convert(event.locationInWindow, from: nil)
            updateHover(at: pt)
            needsDisplay = true
        }

        switch dragMode {
        case .none, .cropResize, .cropMove:
            break

        case .moveItem(let id, _, _), .resizeHandle(let id, _, _):
            if let updated = session.draftItem {
                session.commitReplacedItem(id: id, updated: updated)
            } else {
                session.replacingItemID = nil
                session.draftItem = nil
                session.rerender()
            }

        case .drawNew(let startPt):
            if session.activeTool == .crop { break }
            let viewPt = convert(event.locationInWindow, from: nil)
            let display = displayRect()
            guard let imgPt = imagePoint(for: viewPt, in: display) else {
                session.draftItem = nil
                session.rerender()
                return
            }
            if session.activeTool == .freehand || session.activeTool == .highlighter {
                if let draft = session.draftItem {
                    session.commitItem(draft)
                }
                return
            }
            if hypot(imgPt.x - startPt.x, imgPt.y - startPt.y) >= 4 {
                let shift = event.modifierFlags.contains(.shift)
                let item = makeDragItem(
                    tool: session.activeTool, start: startPt, current: imgPt, shift: shift, session: session)
                session.commitItem(item)
            } else {
                session.draftItem = nil
                session.rerender()
            }
        }
    }

    // MARK: - Drawing

    override func draw(_ dirtyRect: NSRect) {
        guard let ctx = NSGraphicsContext.current?.cgContext, let session else { return }
        ctx.setFillColor(NSColor(white: 0.145, alpha: 1).cgColor)
        ctx.fill(bounds)

        let display = displayRect()
        guard display.width > 0, display.height > 0 else { return }

        // 1) Draw shadow + rendered screenshot image.
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 6), blur: 20, color: NSColor.black.withAlphaComponent(0.45).cgColor)
        ctx.setFillColor(NSColor.black.cgColor)
        ctx.fill(display)
        ctx.restoreGState()

        ctx.saveGState()
        ctx.interpolationQuality = .high
        // Flip locally because NSView isFlipped == true and CGContext.draw expects unflipped bottom-up images.
        ctx.translateBy(x: 0, y: display.minY + display.maxY)
        ctx.scaleBy(x: 1, y: -1)
        ctx.draw(session.rendered, in: display)
        ctx.restoreGState()

        // 2) Draw Crop mode rule-of-thirds overlay + L-shaped brackets (matching CleanShot X).
        if session.activeTool == .crop {
            let cropImg = session.draftCropRect ?? CGRect(
                x: 0, y: 0, width: session.source.width, height: session.source.height)
            let cropView = viewRect(for: cropImg, in: display)
            drawCropOverlay(cropView, imageDisplay: display, in: ctx)
            return
        }

        // 3) Subtle hover outline for unselected annotations in Select mode.
        if let hoverID = hoveredItemID, hoverID != session.selectedItemID,
            let hoverItem = session.state.items.first(where: { $0.id == hoverID })
        {
            let hr = viewRect(for: hoverItem.bounds, in: display)
            ctx.saveGState()
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.55).cgColor)
            ctx.setLineWidth(1.25)
            ctx.stroke(hr.insetBy(dx: -2, dy: -2))
            ctx.restoreGState()
        }

        // 4) CleanShot X selection outline & blue white-rimmed circular handles.
        if let selID = session.selectedItemID, let item = activeDisplayItem(for: selID) {
            drawSelectionChrome(for: item, in: display, ctx: ctx)
        }
    }

    private func drawSelectionChrome(for item: AnnotateItem, in display: CGRect, ctx: CGContext) {
        let accent = NSColor.controlAccentColor.cgColor
        ctx.saveGState()

        switch item.kind {
        case .arrow(let a, let b, _, _), .line(let a, let b, _, _):
            let va = viewPoint(for: a, in: display)
            let vb = viewPoint(for: b, in: display)
            ctx.setStrokeColor(NSColor.controlAccentColor.withAlphaComponent(0.45).cgColor)
            ctx.setLineWidth(1)
            ctx.setLineDash(phase: 0, lengths: [4, 3])
            ctx.beginPath()
            ctx.move(to: va)
            ctx.addLine(to: vb)
            ctx.strokePath()
            ctx.setLineDash(phase: 0, lengths: [])
        default:
            let vr = viewRect(for: item.bounds, in: display)
            ctx.setStrokeColor(accent)
            ctx.setLineWidth(1.25)
            ctx.stroke(vr)
        }

        for (handle, imgPt) in item.handles {
            let vp = viewPoint(for: imgPt, in: display)
            let isHot = hoveredHandle == handle
            let diameter: CGFloat = isHot ? 12 : 10
            let circle = CGRect(
                x: vp.x - diameter / 2, y: vp.y - diameter / 2,
                width: diameter, height: diameter)
            ctx.saveGState()
            ctx.setShadow(offset: CGSize(width: 0, height: 1), blur: 3, color: NSColor.black.withAlphaComponent(0.45).cgColor)
            ctx.setFillColor(NSColor.white.cgColor)
            ctx.fillEllipse(in: circle.insetBy(dx: -1.5, dy: -1.5))
            ctx.restoreGState()

            ctx.setFillColor(accent)
            ctx.fillEllipse(in: circle)
        }
        ctx.restoreGState()
    }

    private func drawCropOverlay(_ crop: CGRect, imageDisplay: CGRect, in ctx: CGContext) {
        ctx.saveGState()

        // Dim outside the active crop rect.
        let dimPath = CGMutablePath()
        dimPath.addRect(imageDisplay)
        dimPath.addRect(crop)
        ctx.addPath(dimPath)
        ctx.setFillColor(NSColor.black.withAlphaComponent(0.55).cgColor)
        ctx.fillPath(using: .evenOdd)

        // Rule-of-thirds grid inside crop.
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.38).cgColor)
        ctx.setLineWidth(0.75)
        for i in 1...2 {
            let x = crop.minX + crop.width * CGFloat(i) / 3
            ctx.move(to: CGPoint(x: x, y: crop.minY))
            ctx.addLine(to: CGPoint(x: x, y: crop.maxY))
            let y = crop.minY + crop.height * CGFloat(i) / 3
            ctx.move(to: CGPoint(x: crop.minX, y: y))
            ctx.addLine(to: CGPoint(x: crop.maxX, y: y))
        }
        ctx.strokePath()

        // Crisp 1pt white border.
        ctx.setStrokeColor(NSColor.white.withAlphaComponent(0.92).cgColor)
        ctx.setLineWidth(1)
        ctx.stroke(crop)

        // Bold white L-shaped corner brackets & edge pill handles (CleanShot X signature).
        let arm: CGFloat = min(18, min(crop.width, crop.height) / 3)
        ctx.setStrokeColor(NSColor.white.cgColor)
        ctx.setLineWidth(3)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        let corners: [(CGPoint, CGFloat, CGFloat)] = [
            (CGPoint(x: crop.minX, y: crop.minY), 1, 1),
            (CGPoint(x: crop.maxX, y: crop.minY), -1, 1),
            (CGPoint(x: crop.maxX, y: crop.maxY), -1, -1),
            (CGPoint(x: crop.minX, y: crop.maxY), 1, -1)
        ]
        for (pt, dx, dy) in corners {
            ctx.beginPath()
            ctx.move(to: CGPoint(x: pt.x + dx * arm, y: pt.y))
            ctx.addLine(to: pt)
            ctx.addLine(to: CGPoint(x: pt.x, y: pt.y + dy * arm))
            ctx.strokePath()
        }

        // Edge midpoint bars.
        let pill: CGFloat = min(14, min(crop.width, crop.height) / 4)
        ctx.beginPath()
        ctx.move(to: CGPoint(x: crop.midX - pill / 2, y: crop.minY))
        ctx.addLine(to: CGPoint(x: crop.midX + pill / 2, y: crop.minY))
        ctx.move(to: CGPoint(x: crop.midX - pill / 2, y: crop.maxY))
        ctx.addLine(to: CGPoint(x: crop.midX + pill / 2, y: crop.maxY))
        ctx.move(to: CGPoint(x: crop.minX, y: crop.midY - pill / 2))
        ctx.addLine(to: CGPoint(x: crop.minX, y: crop.midY + pill / 2))
        ctx.move(to: CGPoint(x: crop.maxX, y: crop.midY - pill / 2))
        ctx.addLine(to: CGPoint(x: crop.maxX, y: crop.midY + pill / 2))
        ctx.strokePath()

        ctx.restoreGState()
    }

    // MARK: - Helpers

    private func makeDragItem(
        tool: AnnotateTool, start: CGPoint, current: CGPoint, shift: Bool, session: AnnotateSession
    ) -> AnnotateItem {
        let style = session.toolDefaults[tool]
        switch tool {
        case .arrow:
            let end = shift ? AnnotateItem.snappedEnd(from: start, to: current) : current
            return AnnotateItem(
                kind: .arrow(start: start, end: end, strokeWidth: style.strokeWidth, color: style.color),
                arrowStyle: style.arrowStyle)
        case .line:
            let end = shift ? AnnotateItem.snappedEnd(from: start, to: current) : current
            return AnnotateItem(kind: .line(
                start: start, end: end, strokeWidth: style.strokeWidth, color: style.color))
        case .rectangle:
            return AnnotateItem(kind: .rectangle(
                rect: makeRect(from: start, to: current, square: shift),
                strokeWidth: style.strokeWidth, color: style.color, filled: false))
        case .filledRectangle:
            return AnnotateItem(kind: .rectangle(
                rect: makeRect(from: start, to: current, square: shift),
                strokeWidth: style.strokeWidth, color: style.color, filled: true))
        case .ellipse:
            return AnnotateItem(kind: .ellipse(
                rect: makeRect(from: start, to: current, square: shift),
                strokeWidth: style.strokeWidth, color: style.color, filled: style.filled))
        case .redact:
            return AnnotateItem(kind: .redact(
                rect: makeRect(from: start, to: current, square: shift),
                mode: style.redactMode, intensity: style.redactIntensity))
        case .spotlight:
            return AnnotateItem(kind: .spotlight(
                rect: makeRect(from: start, to: current, square: shift),
                dimOpacity: style.spotlightDim))
        default:
            return AnnotateItem(kind: .line(
                start: start, end: current, strokeWidth: style.strokeWidth, color: style.color))
        }
    }

    private func makeRect(from start: CGPoint, to current: CGPoint, square: Bool) -> CGRect {
        var dx = current.x - start.x
        var dy = current.y - start.y
        if square {
            let side = max(abs(dx), abs(dy))
            dx = dx >= 0 ? side : -side
            dy = dy >= 0 ? side : -side
        }
        return CGRect(
            x: min(start.x, start.x + dx), y: min(start.y, start.y + dy),
            width: abs(dx), height: abs(dy))
    }

    private func applyAspect(_ ratio: CGFloat, to rect: CGRect, bounds: CGRect) -> CGRect {
        var w = rect.width
        var h = w / ratio
        if h > bounds.height {
            h = bounds.height
            w = h * ratio
        }
        let x = min(max(rect.minX, bounds.minX), max(bounds.minX, bounds.maxX - w))
        let y = min(max(rect.minY, bounds.minY), max(bounds.minY, bounds.maxY - h))
        return CGRect(x: x, y: y, width: w, height: h)
    }

    /// Clean diagonal double-headed resize cursor with crisp dark halo.
    private static func makeDiagonalCursor(slash: Bool) -> NSCursor {
        let side: CGFloat = 18
        let image = NSImage(size: NSSize(width: side, height: side), flipped: false) { _ in
            guard let ctx = NSGraphicsContext.current?.cgContext else { return false }
            ctx.translateBy(x: side / 2, y: side / 2)
            ctx.rotate(by: slash ? .pi / 4 : -.pi / 4)
            let p = CGMutablePath()
            p.move(to: CGPoint(x: -5.5, y: 0))
            p.addLine(to: CGPoint(x: 5.5, y: 0))
            p.move(to: CGPoint(x: -3, y: 2.5))
            p.addLine(to: CGPoint(x: -5.5, y: 0))
            p.addLine(to: CGPoint(x: -3, y: -2.5))
            p.move(to: CGPoint(x: 3, y: 2.5))
            p.addLine(to: CGPoint(x: 5.5, y: 0))
            p.addLine(to: CGPoint(x: 3, y: -2.5))
            ctx.setLineCap(.round)
            ctx.setLineJoin(.round)
            ctx.addPath(p)
            ctx.setStrokeColor(NSColor.black.cgColor)
            ctx.setLineWidth(3.2)
            ctx.strokePath()
            ctx.addPath(p)
            ctx.setStrokeColor(NSColor.white.cgColor)
            ctx.setLineWidth(1.5)
            ctx.strokePath()
            return true
        }
        return NSCursor(image: image, hotSpot: NSPoint(x: side / 2, y: side / 2))
    }
}
