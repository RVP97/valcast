import AppKit
import CoreGraphics
import CoreImage
import CoreImage.CIFilterBuiltins
import Foundation
import ImageIO
import UniformTypeIdentifiers

/// Renders an annotated screenshot (crop, real CI redactions, vectors, and background framing).
enum AnnotateRenderer {
    private static let colorSpace = CGColorSpace(name: CGColorSpace.sRGB) ?? CGColorSpaceCreateDeviceRGB()

    static func render(
        source: CGImage,
        state: AnnotateState,
        extraItem: AnnotateItem? = nil,
        ciContext: CIContext? = nil
    ) -> CGImage? {
        let baseWidth = source.width
        let baseHeight = source.height
        guard baseWidth > 0, baseHeight > 0 else { return nil }

        let allItems = extraItem.map { state.items + [$0] } ?? state.items

        // 1) Draw base image + redactions + vectors into full image-space bitmap (top-left coordinates).
        guard let annotated = renderAnnotatedLayer(
            source: source, items: allItems, ciContext: ciContext)
        else { return nil }

        // 2) Apply optional crop.
        let cropped: CGImage
        if let crop = state.cropRect?.standardized {
            let bounds = CGRect(x: 0, y: 0, width: baseWidth, height: baseHeight)
            let clamped = crop.intersection(bounds).integral
            if clamped.width >= 4, clamped.height >= 4, let sub = annotated.cropping(to: clamped) {
                cropped = sub
            } else {
                cropped = annotated
            }
        } else {
            cropped = annotated
        }

        // 3) Wrap in optional Background / Beautify framing.
        guard state.background.isEnabled else { return cropped }
        return applyBackground(to: cropped, style: state.background) ?? cropped
    }

    static func pngData(for image: CGImage) -> Data? {
        let data = NSMutableData()
        guard let dest = CGImageDestinationCreateWithData(
            data, UTType.png.identifier as CFString, 1, nil)
        else { return nil }
        CGImageDestinationAddImage(dest, image, nil)
        guard CGImageDestinationFinalize(dest) else { return nil }
        return data as Data
    }

    private static func renderAnnotatedLayer(
        source: CGImage, items: [AnnotateItem], ciContext: CIContext?
    ) -> CGImage? {
        let width = source.width
        let height = source.height
        guard let ctx = CGContext(
            data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
            space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        // Draw original image right-side-up in default CG bottom-left coordinates.
        ctx.draw(source, in: CGRect(x: 0, y: 0, width: width, height: height))

        // Flip to top-left coordinates to match AnnotateItem coordinates.
        ctx.translateBy(x: 0, y: CGFloat(height))
        ctx.scaleBy(x: 1, y: -1)

        // Scale strokes and badges to image pixel density so Retina fullscreen captures stay bold.
        let scale = max(1.0, min(2.4, min(CGFloat(width), CGFloat(height)) / 760.0))

        // Pass 1: Real irreversible redactions first so vectors drawn over them stay crisp.
        let redactItems = items.filter {
            if case .redact = $0.kind { return true }
            return false
        }
        if !redactItems.isEmpty {
            let sharedCI = ciContext ?? CIContext(options: [.useSoftwareRenderer: false])
            for item in redactItems {
                if case .redact(let rect, let mode, let intensity) = item.kind {
                    drawRedaction(
                        rect: rect.standardized, mode: mode, intensity: intensity * scale,
                        source: source, in: ctx, imageHeight: height, ciContext: sharedCI)
                }
            }
        }

        // Pass 2: Vector items.
        for item in items {
            switch item.kind {
            case .redact:
                continue
            case .arrow(let start, let end, let stroke, let color):
                drawArrow(from: start, to: end, strokeWidth: stroke * scale, color: color, in: ctx)
            case .line(let start, let end, let stroke, let color):
                drawLine(from: start, to: end, strokeWidth: stroke * scale, color: color, in: ctx)
            case .rectangle(let rect, let stroke, let color, let filled):
                drawRect(
                    rect.standardized, strokeWidth: stroke * scale, color: color,
                    filled: filled, in: ctx)
            case .ellipse(let rect, let stroke, let color, let filled):
                drawEllipse(
                    rect.standardized, strokeWidth: stroke * scale, color: color,
                    filled: filled, in: ctx)
            case .freehand(let points, let stroke, let color, let isHighlighter):
                drawFreehand(
                    points: points, strokeWidth: stroke * scale, color: color,
                    isHighlighter: isHighlighter, in: ctx)
            case .text(let origin, let text, let fontSize, let color, let hasBackground):
                drawText(
                    text, at: origin, fontSize: fontSize * scale, color: color,
                    hasBackground: hasBackground, in: ctx)
            case .counter(let center, let number, let radius, let color):
                drawCounter(number, at: center, radius: radius * scale, color: color, in: ctx)
            }
        }

        return ctx.makeImage()
    }

    private static func drawRedaction(
        rect: CGRect, mode: AnnotateRedactMode, intensity: CGFloat,
        source: CGImage, in ctx: CGContext, imageHeight: Int, ciContext: CIContext
    ) {
        let bounds = CGRect(x: 0, y: 0, width: source.width, height: imageHeight)
        let clipped = rect.intersection(bounds).integral
        guard clipped.width >= 2, clipped.height >= 2 else { return }

        ctx.saveGState()
        let path = CGPath(roundedRect: clipped, cornerWidth: 4, cornerHeight: 4, transform: nil)
        ctx.addPath(path)
        ctx.clip()

        switch mode {
        case .solid:
            ctx.setFillColor(cgColor(.black))
            ctx.fill(clipped)
        case .pixelate, .blur:
            guard let patch = source.cropping(to: clipped) else {
                ctx.restoreGState()
                return
            }
            let ciInput = CIImage(cgImage: patch)
            let filtered: CIImage?
            if mode == .pixelate {
                let filter = CIFilter.pixellate()
                filter.inputImage = ciInput.clampedToExtent()
                filter.scale = Float(max(4, intensity))
                filtered = filter.outputImage?.cropped(to: ciInput.extent)
            } else {
                let filter = CIFilter.gaussianBlur()
                filter.inputImage = ciInput.clampedToExtent()
                filter.radius = Float(max(4, intensity))
                filtered = filter.outputImage?.cropped(to: ciInput.extent)
            }
            if let filtered, let output = ciContext.createCGImage(filtered, from: ciInput.extent) {
                // Undo the Y flip locally so CGContext.draw places the filtered patch right-side-up.
                ctx.translateBy(x: 0, y: clipped.minY + clipped.maxY)
                ctx.scaleBy(x: 1, y: -1)
                ctx.draw(output, in: clipped)
            }
        }
        ctx.restoreGState()
    }

    private static func drawArrow(
        from start: CGPoint, to end: CGPoint, strokeWidth: CGFloat,
        color: AnnotateColor, in ctx: CGContext
    ) {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length >= 2 else { return }

        let angle = atan2(dy, dx)
        let headLength = max(strokeWidth * 3.8, 16)
        let headAngle: CGFloat = .pi / 6.2
        let shaftEnd = CGPoint(
            x: end.x - cos(angle) * headLength * 0.72,
            y: end.y - sin(angle) * headLength * 0.72)

        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: CGColor(gray: 0, alpha: 0.35))
        ctx.setStrokeColor(cgColor(color))
        ctx.setFillColor(cgColor(color))
        ctx.setLineWidth(strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        ctx.beginPath()
        ctx.move(to: start)
        ctx.addLine(to: shaftEnd)
        ctx.strokePath()

        let leftWing = CGPoint(
            x: end.x - headLength * cos(angle - headAngle),
            y: end.y - headLength * sin(angle - headAngle))
        let rightWing = CGPoint(
            x: end.x - headLength * cos(angle + headAngle),
            y: end.y - headLength * sin(angle + headAngle))
        ctx.beginPath()
        ctx.move(to: end)
        ctx.addLine(to: leftWing)
        ctx.addLine(to: rightWing)
        ctx.closePath()
        ctx.fillPath()
        ctx.restoreGState()
    }

    private static func drawLine(
        from start: CGPoint, to end: CGPoint, strokeWidth: CGFloat,
        color: AnnotateColor, in ctx: CGContext
    ) {
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 4, color: CGColor(gray: 0, alpha: 0.28))
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(strokeWidth)
        ctx.setLineCap(.round)
        ctx.beginPath()
        ctx.move(to: start)
        ctx.addLine(to: end)
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawRect(
        _ rect: CGRect, strokeWidth: CGFloat, color: AnnotateColor, filled: Bool, in ctx: CGContext
    ) {
        guard rect.width >= 1, rect.height >= 1 else { return }
        let radius = min(8, min(rect.width, rect.height) / 4)
        let path = CGPath(roundedRect: rect, cornerWidth: radius, cornerHeight: radius, transform: nil)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: CGColor(gray: 0, alpha: 0.28))
        ctx.addPath(path)
        if filled {
            ctx.setFillColor(cgColor(color))
            ctx.fillPath()
        } else {
            ctx.setStrokeColor(cgColor(color))
            ctx.setLineWidth(strokeWidth)
            ctx.strokePath()
        }
        ctx.restoreGState()
    }

    private static func drawEllipse(
        _ rect: CGRect, strokeWidth: CGFloat, color: AnnotateColor, filled: Bool, in ctx: CGContext
    ) {
        guard rect.width >= 1, rect.height >= 1 else { return }
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 2), blur: 5, color: CGColor(gray: 0, alpha: 0.28))
        if filled {
            ctx.setFillColor(cgColor(color))
            ctx.fillEllipse(in: rect)
        } else {
            ctx.setStrokeColor(cgColor(color))
            ctx.setLineWidth(strokeWidth)
            ctx.strokeEllipse(in: rect)
        }
        ctx.restoreGState()
    }

    private static func drawFreehand(
        points: [CGPoint], strokeWidth: CGFloat, color: AnnotateColor,
        isHighlighter: Bool, in ctx: CGContext
    ) {
        guard let first = points.first else { return }
        ctx.saveGState()
        if isHighlighter {
            ctx.setAlpha(0.38)
            ctx.setBlendMode(.normal)
        } else {
            ctx.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 3, color: CGColor(gray: 0, alpha: 0.25))
        }
        ctx.setStrokeColor(cgColor(color))
        ctx.setLineWidth(strokeWidth)
        ctx.setLineCap(.round)
        ctx.setLineJoin(.round)

        ctx.beginPath()
        ctx.move(to: first)
        if points.count == 1 {
            ctx.addLine(to: CGPoint(x: first.x + 0.5, y: first.y))
        } else if points.count == 2 {
            ctx.addLine(to: points[1])
        } else {
            for i in 1..<(points.count - 1) {
                let mid = CGPoint(
                    x: (points[i].x + points[i + 1].x) / 2,
                    y: (points[i].y + points[i + 1].y) / 2)
                ctx.addQuadCurve(to: mid, control: points[i])
            }
            ctx.addLine(to: points[points.count - 1])
        }
        ctx.strokePath()
        ctx.restoreGState()
    }

    private static func drawText(
        _ text: String, at origin: CGPoint, fontSize: CGFloat,
        color: AnnotateColor, hasBackground: Bool, in ctx: CGContext
    ) {
        guard !text.isEmpty else { return }
        let font = NSFont.systemFont(ofSize: fontSize, weight: .semibold)
        let textNSColor: NSColor = hasBackground
            ? (color.isLight ? NSColor.black : NSColor.white)
            : NSColor(srgbRed: color.red, green: color.green, blue: color.blue, alpha: color.alpha)
        let attrs: [NSAttributedString.Key: Any] = [
            .font: font,
            .foregroundColor: textNSColor
        ]
        let attributed = NSAttributedString(string: text, attributes: attrs)
        let measured = attributed.boundingRect(
            with: CGSize(width: 2400, height: 2400),
            options: [.usesLineFragmentOrigin, .usesFontLeading])
        let padX: CGFloat = hasBackground ? 12 : 4
        let padY: CGFloat = hasBackground ? 7 : 2
        let box = CGRect(
            x: origin.x, y: origin.y,
            width: ceil(measured.width) + padX * 2,
            height: ceil(measured.height) + padY * 2)

        ctx.saveGState()
        if hasBackground {
            let radius = min(10, box.height / 2)
            let pill = CGPath(roundedRect: box, cornerWidth: radius, cornerHeight: radius, transform: nil)
            ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: CGColor(gray: 0, alpha: 0.32))
            ctx.setFillColor(cgColor(color))
            ctx.addPath(pill)
            ctx.fillPath()
        } else {
            ctx.setShadow(offset: CGSize(width: 0, height: 1.5), blur: 4, color: CGColor(gray: 0, alpha: 0.55))
        }

        let graphics = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        attributed.draw(in: CGRect(
            x: box.minX + padX, y: box.minY + padY,
            width: ceil(measured.width) + 2, height: ceil(measured.height) + 2))
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    private static func drawCounter(
        _ number: Int, at center: CGPoint, radius: CGFloat, color: AnnotateColor, in ctx: CGContext
    ) {
        let circle = CGRect(
            x: center.x - radius, y: center.y - radius,
            width: radius * 2, height: radius * 2)
        ctx.saveGState()
        ctx.setShadow(offset: CGSize(width: 0, height: 3), blur: 8, color: CGColor(gray: 0, alpha: 0.36))
        ctx.setFillColor(cgColor(color))
        ctx.fillEllipse(in: circle)
        ctx.setShadow(offset: .zero, blur: 0, color: nil)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.85))
        ctx.setLineWidth(2)
        ctx.strokeEllipse(in: circle.insetBy(dx: 1, dy: 1))

        let font = NSFont.monospacedDigitSystemFont(ofSize: radius * 1.05, weight: .bold)
        let ink: NSColor = color.isLight ? .black : .white
        let str = NSAttributedString(
            string: "\(number)",
            attributes: [.font: font, .foregroundColor: ink])
        let size = str.size()
        let graphics = NSGraphicsContext(cgContext: ctx, flipped: true)
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = graphics
        str.draw(at: CGPoint(x: center.x - size.width / 2, y: center.y - size.height / 2))
        NSGraphicsContext.restoreGraphicsState()
        ctx.restoreGState()
    }

    private static func applyBackground(to image: CGImage, style: AnnotateBackgroundStyle) -> CGImage? {
        let imageSize = CGSize(width: image.width, height: image.height)
        let layout = style.layout(for: imageSize)
        let width = Int(layout.canvas.width.rounded())
        let height = Int(layout.canvas.height.rounded())
        guard width > 0, height > 0,
            let ctx = CGContext(
                data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                space: colorSpace, bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)
        else { return nil }

        let colors = style.preset.gradientColors.map(cgColor) as CFArray
        if let gradient = CGGradient(colorsSpace: colorSpace, colors: colors, locations: nil) {
            ctx.drawLinearGradient(
                gradient,
                start: CGPoint(x: 0, y: CGFloat(height)),
                end: CGPoint(x: CGFloat(width), y: 0),
                options: [.drawsBeforeStartLocation, .drawsAfterEndLocation])
        }

        let target = layout.imageRect
        let corner = min(style.cornerRadius, min(target.width, target.height) / 4)
        let rounded = CGPath(roundedRect: target, cornerWidth: corner, cornerHeight: corner, transform: nil)

        if style.shadowRadius > 0 {
            ctx.saveGState()
            ctx.setShadow(
                offset: CGSize(width: 0, height: -style.shadowRadius * 0.35),
                blur: style.shadowRadius,
                color: CGColor(gray: 0, alpha: 0.42))
            ctx.setFillColor(CGColor(gray: 0, alpha: 1))
            ctx.addPath(rounded)
            ctx.fillPath()
            ctx.restoreGState()
        }

        ctx.saveGState()
        ctx.addPath(rounded)
        ctx.clip()
        ctx.draw(image, in: target)
        ctx.restoreGState()

        // Subtle glass rim around the framed capture.
        ctx.saveGState()
        ctx.addPath(rounded)
        ctx.setStrokeColor(CGColor(gray: 1, alpha: 0.22))
        ctx.setLineWidth(1)
        ctx.strokePath()
        ctx.restoreGState()

        return ctx.makeImage()
    }

    private static func cgColor(_ color: AnnotateColor) -> CGColor {
        CGColor(
            colorSpace: colorSpace,
            components: [color.red, color.green, color.blue, color.alpha])
            ?? CGColor(gray: 1, alpha: 1)
    }
}
