import AppKit
import SwiftUI

/// The crosshair, magnifier and pointer readout; plain layers, so they track with no lag.
final class ScreenCaptureLoupeView: NSView {
    private static let gap: CGFloat = 18
    private static let labelGap: CGFloat = 6
    private static let labelPadding: CGFloat = 8
    private static let lensBorder: CGFloat = 1.5
    private static let font = NSFont.monospacedDigitSystemFont(ofSize: 11, weight: .medium)

    private let horizontal = CALayer()
    private let vertical = CALayer()
    private let lensShadow = CALayer()
    private let lens = CALayer()
    private let pixels = CALayer()
    private let grid = CAShapeLayer()
    private let centre = CAShapeLayer()
    private let labelBackground = CALayer()
    private let label = CATextLayer()
    private var shownSource: CGRect?

    /// This display as the selector opened on it; nil keeps only the guides.
    var snapshot: CGImage? {
        didSet {
            CATransaction.begin()
            CATransaction.setDisableActions(true)
            shownSource = nil
            pixels.contents = nil
            CATransaction.commit()
        }
    }

    init() {
        super.init(frame: .zero)
        let root = CALayer()
        root.isGeometryFlipped = true
        layer = root
        wantsLayer = true
        configureLayers(in: root)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) is not used") }

    // AppKit resets layer.isGeometryFlipped to match isFlipped, so top-left math needs this.
    override var isFlipped: Bool { true }
    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        matchBackingScale()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        matchBackingScale()
    }

    private func matchBackingScale() {
        let scale = window?.backingScaleFactor ?? 2
        label.contentsScale = scale
        labelBackground.contentsScale = scale
        lens.contentsScale = scale
        pixels.contentsScale = scale
        grid.contentsScale = scale
        centre.contentsScale = scale
    }

    /// `pointer` is in this screen's top-left points, nil while the pointer is on another display.
    func update(pointer: CGPoint?, showsCrosshair: Bool, showsLoupe: Bool) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        defer { CATransaction.commit() }
        guard let pointer else { return hide() }
        placeCrosshair(at: pointer, visible: showsCrosshair)
        guard showsLoupe else {
            lensShadow.isHidden = true
            labelBackground.isHidden = true
            return
        }
        let sample = snapshot.flatMap {
            ScreenCaptureLoupe.sample(
                at: pointer, scale: CGFloat($0.width) / max(bounds.width, 1),
                imageWidth: $0.width, imageHeight: $0.height)
        }
        let readout = readout(at: pointer, sample: sample)
        let lensSide = Theme.Size.screenCaptureLoupe
        let labelSize = CGSize(
            width: (readout as NSString).size(withAttributes: [.font: Self.font]).width.rounded(.up)
                + Self.labelPadding * 2,
            height: Theme.Size.screenCaptureLoupeLabel)
        let lensHeight = sample == nil ? 0 : lensSide + Self.labelGap
        let total = CGSize(
            width: max(sample == nil ? 0 : lensSide, labelSize.width), height: lensHeight + labelSize.height)
        let origin = ScreenCaptureLoupe.origin(beside: pointer, size: total, gap: Self.gap, in: bounds.size)
        if let sample, let snapshot {
            showLens(sample, of: snapshot, at: CGPoint(x: origin.x + (total.width - lensSide) / 2, y: origin.y))
        } else {
            lensShadow.isHidden = true
        }
        labelBackground.isHidden = false
        labelBackground.frame = CGRect(
            origin: CGPoint(x: origin.x + (total.width - labelSize.width) / 2, y: origin.y + lensHeight),
            size: labelSize)
        let lineHeight = (Self.font.ascender - Self.font.descender).rounded(.up)
        label.frame = CGRect(
            x: 0, y: ((labelSize.height - lineHeight) / 2).rounded(), width: labelSize.width,
            height: lineHeight)
        label.string = readout
    }

    private func hide() {
        horizontal.isHidden = true
        vertical.isHidden = true
        lensShadow.isHidden = true
        labelBackground.isHidden = true
    }

    private func placeCrosshair(at pointer: CGPoint, visible: Bool) {
        horizontal.isHidden = !visible
        vertical.isHidden = !visible
        guard visible else { return }
        let hairline = Theme.Size.hairline
        horizontal.frame = CGRect(x: 0, y: pointer.y.rounded(.down), width: bounds.width, height: hairline)
        vertical.frame = CGRect(x: pointer.x.rounded(.down), y: 0, width: hairline, height: bounds.height)
        horizontal.shadowPath = CGPath(rect: horizontal.bounds, transform: nil)
        vertical.shadowPath = CGPath(rect: vertical.bounds, transform: nil)
    }

    private func showLens(_ sample: ScreenCaptureLoupe.Sample, of snapshot: CGImage, at origin: CGPoint) {
        let side = Theme.Size.screenCaptureLoupe
        lensShadow.isHidden = false
        lensShadow.frame = CGRect(origin: origin, size: CGSize(width: side, height: side))
        if sample.source != shownSource {
            pixels.contents = snapshot.cropping(to: sample.source)
            shownSource = sample.source
        }
        pixels.frame = CGRect(
            x: sample.destination.minX * side, y: sample.destination.minY * side,
            width: sample.destination.width * side, height: sample.destination.height * side)
    }

    private func readout(at pointer: CGPoint, sample: ScreenCaptureLoupe.Sample?) -> String {
        if let sample { return "\(sample.pixelX), \(sample.pixelY)" }
        let scale = window?.backingScaleFactor ?? 1
        return "\(Int((pointer.x * scale).rounded(.down))), \(Int((pointer.y * scale).rounded(.down)))"
    }

    private func configureLayers(in root: CALayer) {
        let stroke = NSColor(Theme.Colors.screenCaptureStroke).cgColor
        let shade = NSColor(Theme.Colors.screenCaptureStrokeShadow).cgColor
        for line in [horizontal, vertical] {
            line.backgroundColor = stroke
            line.shadowColor = shade
            line.shadowOpacity = 1
            line.shadowRadius = 1
            line.shadowOffset = .zero
            line.isHidden = true
            root.addSublayer(line)
        }

        let side = Theme.Size.screenCaptureLoupe
        let bounds = CGRect(x: 0, y: 0, width: side, height: side)
        lensShadow.shadowPath = CGPath(ellipseIn: bounds, transform: nil)
        lensShadow.shadowColor = shade
        lensShadow.shadowOpacity = 1
        lensShadow.shadowRadius = 8
        lensShadow.shadowOffset = CGSize(width: 0, height: 3)
        lensShadow.isHidden = true
        root.addSublayer(lensShadow)

        lens.frame = bounds
        lens.cornerRadius = side / 2
        lens.masksToBounds = true
        lens.backgroundColor = NSColor(Theme.Colors.screenCaptureLoupeLabel).cgColor
        lens.borderColor = stroke
        lens.borderWidth = Self.lensBorder
        lensShadow.addSublayer(lens)

        pixels.magnificationFilter = .nearest
        pixels.contentsGravity = .resize
        lens.addSublayer(pixels)

        let step = side / CGFloat(ScreenCaptureLoupe.pixelsAcross)
        let path = CGMutablePath()
        for index in 1..<ScreenCaptureLoupe.pixelsAcross {
            let offset = CGFloat(index) * step
            path.addRect(CGRect(x: offset, y: 0, width: 0, height: side))
            path.addRect(CGRect(x: 0, y: offset, width: side, height: 0))
        }
        grid.frame = bounds
        grid.path = path
        grid.strokeColor = NSColor(Theme.Colors.screenCaptureLoupeGrid).cgColor
        grid.fillColor = nil
        grid.lineWidth = Theme.Size.hairline / 2
        lens.addSublayer(grid)

        let middle = CGFloat(ScreenCaptureLoupe.pixelsAcross / 2) * step
        centre.frame = bounds
        centre.path = CGPath(rect: CGRect(x: middle, y: middle, width: step, height: step), transform: nil)
        centre.strokeColor = stroke
        centre.fillColor = nil
        centre.lineWidth = 1.5
        centre.shadowColor = shade
        centre.shadowOpacity = 1
        centre.shadowRadius = 1
        centre.shadowOffset = .zero
        lens.addSublayer(centre)

        labelBackground.backgroundColor = NSColor(Theme.Colors.screenCaptureLoupeLabel).cgColor
        labelBackground.borderColor = NSColor.white.withAlphaComponent(0.20).cgColor
        labelBackground.borderWidth = 0.5
        labelBackground.cornerRadius = Theme.Size.screenCaptureLoupeLabel / 2
        labelBackground.shadowColor = shade
        labelBackground.shadowOpacity = 1
        labelBackground.shadowRadius = 6
        labelBackground.shadowOffset = CGSize(width: 0, height: 2)
        labelBackground.isHidden = true
        root.addSublayer(labelBackground)

        label.font = Self.font
        label.fontSize = Self.font.pointSize
        label.foregroundColor = stroke
        label.alignmentMode = .center
        labelBackground.addSublayer(label)
    }
}
