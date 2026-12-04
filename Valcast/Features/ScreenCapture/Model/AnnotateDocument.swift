import CoreGraphics
import Foundation

/// Active tool in the built-in Annotate editor.
enum AnnotateTool: String, CaseIterable, Identifiable, Sendable {
    case select
    case rectangle
    case filledRectangle
    case ellipse
    case line
    case arrow
    case text
    case redact
    case spotlight
    case counter
    case freehand
    case highlighter
    case crop

    var id: String { rawValue }

    var shortcutKey: String {
        switch self {
        case .select: "v"
        case .rectangle: "r"
        case .filledRectangle: "f"
        case .ellipse: "o"
        case .line: "l"
        case .arrow: "a"
        case .text: "t"
        case .redact: "b"
        case .spotlight: "s"
        case .counter: "n"
        case .freehand: "p"
        case .highlighter: "h"
        case .crop: "c"
        }
    }

    var systemImage: String {
        switch self {
        case .select: "cursorarrow"
        case .rectangle: "rectangle"
        case .filledRectangle: "rectangle.fill"
        case .ellipse: "circle"
        case .line: "line.diagonal"
        case .arrow: "arrow.up.right"
        case .text: "textformat"
        case .redact: "checkerboard.rectangle"
        case .spotlight: "viewfinder.rectangular"
        case .counter: "1.circle"
        case .freehand: "pencil.tip"
        case .highlighter: "highlighter"
        case .crop: "crop"
        }
    }
}

/// Pure sRGB color value so Model never imports AppKit or SwiftUI.
struct AnnotateColor: Codable, Equatable, Hashable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double

    init(red: Double, green: Double, blue: Double, alpha: Double = 1) {
        self.red = red
        self.green = green
        self.blue = blue
        self.alpha = alpha
    }

    static let coral = AnnotateColor(red: 1.0, green: 0.27, blue: 0.23)
    static let orange = AnnotateColor(red: 1.0, green: 0.58, blue: 0.0)
    static let yellow = AnnotateColor(red: 1.0, green: 0.84, blue: 0.04)
    static let green = AnnotateColor(red: 0.19, green: 0.82, blue: 0.35)
    static let blue = AnnotateColor(red: 0.04, green: 0.52, blue: 1.0)
    static let purple = AnnotateColor(red: 0.75, green: 0.35, blue: 0.95)
    static let white = AnnotateColor(red: 1.0, green: 1.0, blue: 1.0)
    static let black = AnnotateColor(red: 0.08, green: 0.08, blue: 0.10)

    static let palette: [AnnotateColor] = [
        .coral, .orange, .yellow, .green, .blue, .purple, .white, .black
    ]

    var isLight: Bool {
        0.299 * red + 0.587 * green + 0.114 * blue > 0.65
    }
}

enum AnnotateArrowStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case tapered
    case standard
    case curved
    case doubleHeaded

    var id: Self { self }

    var title: String {
        switch self {
        case .tapered: String(localized: "Tapered")
        case .standard: String(localized: "Standard")
        case .curved: String(localized: "Curved")
        case .doubleHeaded: String(localized: "Double")
        }
    }

    var systemImage: String {
        switch self {
        case .tapered: "arrow.up.right"
        case .standard: "arrow.right"
        case .curved: "arrow.turn.up.right"
        case .doubleHeaded: "arrow.left.and.right"
        }
    }
}

enum AnnotateTextStyle: String, CaseIterable, Codable, Identifiable, Sendable {
    case pill
    case plain
    case outline
    case box

    var id: Self { self }

    var title: String {
        switch self {
        case .pill: String(localized: "Pill")
        case .plain: String(localized: "Plain")
        case .outline: String(localized: "Outline")
        case .box: String(localized: "Box")
        }
    }
}

enum AnnotateRedactMode: String, CaseIterable, Codable, Identifiable, Sendable {
    case pixelate
    case blur
    case solid

    var id: Self { self }

    var shortTitle: String {
        switch self {
        case .pixelate: String(localized: "Pixelate")
        case .blur: String(localized: "Blur")
        case .solid: String(localized: "Solid")
        }
    }
}

enum AnnotateAspectRatio: String, CaseIterable, Codable, Identifiable, Sendable {
    case auto
    case ratio16x9
    case ratio4x3
    case ratio3x2
    case ratio1x1

    var id: String { rawValue }

    var value: CGFloat? {
        switch self {
        case .auto: nil
        case .ratio16x9: 16.0 / 9.0
        case .ratio4x3: 4.0 / 3.0
        case .ratio3x2: 3.0 / 2.0
        case .ratio1x1: 1.0
        }
    }

    var label: String {
        switch self {
        case .auto: "Auto"
        case .ratio16x9: "16:9"
        case .ratio4x3: "4:3"
        case .ratio3x2: "3:2"
        case .ratio1x1: "1:1"
        }
    }
}

enum AnnotateAlignment: String, CaseIterable, Codable, Identifiable, Sendable {
    case topLeading, top, topTrailing
    case leading, center, trailing
    case bottomLeading, bottom, bottomTrailing

    var id: Self { self }

    var horizontalFactor: CGFloat {
        switch self {
        case .topLeading, .leading, .bottomLeading: 0
        case .top, .center, .bottom: 0.5
        case .topTrailing, .trailing, .bottomTrailing: 1
        }
    }

    var verticalFactor: CGFloat {
        switch self {
        case .topLeading, .top, .topTrailing: 1
        case .leading, .center, .trailing: 0.5
        case .bottomLeading, .bottom, .bottomTrailing: 0
        }
    }
}

enum AnnotateHandle: Equatable, Hashable, Sendable {
    case topLeft, top, topRight, right, bottomRight, bottom, bottomLeft, left
    case start, end
}

enum AnnotateBackgroundPreset: Equatable, Hashable, Codable, Sendable {
    case none
    case sunset
    case ocean
    case aurora
    case graphite
    case peach
    case lavender
    case flamingo
    case indigo
    case midnight
    case forest
    case amber
    case rose
    case mint
    case twilight
    case berry
    case solid(AnnotateColor)

    static let gradients: [AnnotateBackgroundPreset] = [
        .sunset, .ocean, .aurora, .peach, .lavender,
        .flamingo, .indigo, .midnight, .forest, .amber,
        .rose, .mint, .twilight, .berry, .graphite
    ]

    static let gallery: [AnnotateBackgroundPreset] = [.none] + gradients

    /// Gradient endpoints in sRGB; `.none` returns empty.
    var gradientColors: [AnnotateColor] {
        switch self {
        case .none:
            return []
        case .sunset:
            return [
                AnnotateColor(red: 0.99, green: 0.36, blue: 0.44),
                AnnotateColor(red: 0.99, green: 0.62, blue: 0.25)
            ]
        case .ocean:
            return [
                AnnotateColor(red: 0.08, green: 0.45, blue: 0.95),
                AnnotateColor(red: 0.10, green: 0.80, blue: 0.85)
            ]
        case .aurora:
            return [
                AnnotateColor(red: 0.34, green: 0.24, blue: 0.92),
                AnnotateColor(red: 0.14, green: 0.78, blue: 0.68)
            ]
        case .graphite:
            return [
                AnnotateColor(red: 0.20, green: 0.22, blue: 0.26),
                AnnotateColor(red: 0.09, green: 0.10, blue: 0.12)
            ]
        case .peach:
            return [
                AnnotateColor(red: 0.99, green: 0.72, blue: 0.60),
                AnnotateColor(red: 0.95, green: 0.46, blue: 0.63)
            ]
        case .lavender:
            return [
                AnnotateColor(red: 0.56, green: 0.44, blue: 0.98),
                AnnotateColor(red: 0.87, green: 0.48, blue: 0.94)
            ]
        case .flamingo:
            return [
                AnnotateColor(red: 0.98, green: 0.25, blue: 0.62),
                AnnotateColor(red: 0.54, green: 0.24, blue: 0.96)
            ]
        case .indigo:
            return [
                AnnotateColor(red: 0.15, green: 0.24, blue: 0.72),
                AnnotateColor(red: 0.42, green: 0.58, blue: 0.98)
            ]
        case .midnight:
            return [
                AnnotateColor(red: 0.07, green: 0.11, blue: 0.24),
                AnnotateColor(red: 0.22, green: 0.15, blue: 0.42)
            ]
        case .forest:
            return [
                AnnotateColor(red: 0.08, green: 0.48, blue: 0.38),
                AnnotateColor(red: 0.34, green: 0.82, blue: 0.56)
            ]
        case .amber:
            return [
                AnnotateColor(red: 0.98, green: 0.74, blue: 0.18),
                AnnotateColor(red: 0.96, green: 0.38, blue: 0.22)
            ]
        case .rose:
            return [
                AnnotateColor(red: 0.88, green: 0.20, blue: 0.38),
                AnnotateColor(red: 0.98, green: 0.54, blue: 0.58)
            ]
        case .mint:
            return [
                AnnotateColor(red: 0.42, green: 0.88, blue: 0.82),
                AnnotateColor(red: 0.32, green: 0.62, blue: 0.96)
            ]
        case .twilight:
            return [
                AnnotateColor(red: 0.24, green: 0.16, blue: 0.52),
                AnnotateColor(red: 0.86, green: 0.38, blue: 0.54)
            ]
        case .berry:
            return [
                AnnotateColor(red: 0.56, green: 0.12, blue: 0.48),
                AnnotateColor(red: 0.94, green: 0.34, blue: 0.42)
            ]
        case .solid(let color):
            return [color, color]
        }
    }
}

/// Beautify/Background framing around the annotated screenshot (CleanShot Background Tool).
struct AnnotateBackgroundStyle: Equatable, Codable, Sendable {
    var preset: AnnotateBackgroundPreset = .none
    var padding: CGFloat = 56
    var inset: CGFloat = 0
    var cornerRadius: CGFloat = 14
    var shadowRadius: CGFloat = 28
    var aspectRatio: AnnotateAspectRatio = .auto
    var alignment: AnnotateAlignment = .center

    init(
        preset: AnnotateBackgroundPreset = .none,
        padding: CGFloat = 56,
        inset: CGFloat = 0,
        cornerRadius: CGFloat = 14,
        shadowRadius: CGFloat = 28,
        aspectRatio: AnnotateAspectRatio = .auto,
        alignment: AnnotateAlignment = .center
    ) {
        self.preset = preset
        self.padding = padding
        self.inset = inset
        self.cornerRadius = cornerRadius
        self.shadowRadius = shadowRadius
        self.aspectRatio = aspectRatio
        self.alignment = alignment
    }

    var isEnabled: Bool { preset != .none }

    /// Output canvas size and where the screenshot sits inside it, in pixels.
    func layout(for imageSize: CGSize) -> (canvas: CGSize, imageRect: CGRect) {
        guard isEnabled, imageSize.width > 0, imageSize.height > 0 else {
            return (imageSize, CGRect(origin: .zero, size: imageSize))
        }
        let pad = max(0, padding)
        let framedW = imageSize.width + max(0, inset) * 2
        let framedH = imageSize.height + max(0, inset) * 2
        var width = framedW + pad * 2
        var height = framedH + pad * 2
        if let ratio = aspectRatio.value {
            let current = width / max(height, 1)
            if current < ratio {
                width = (height * ratio).rounded()
            } else {
                height = (width / ratio).rounded()
            }
        }
        let extraX = max(0, width - framedW - pad * 2)
        let extraY = max(0, height - framedH - pad * 2)
        let frameOrigin = CGPoint(
            x: (pad + extraX * alignment.horizontalFactor).rounded(),
            y: (pad + extraY * alignment.verticalFactor).rounded())
        let origin = CGPoint(x: frameOrigin.x + max(0, inset), y: frameOrigin.y + max(0, inset))
        return (CGSize(width: width, height: height), CGRect(origin: origin, size: imageSize))
    }
}

/// Independent per-tool styling defaults, so styling Arrow never clobbers Highlighter or Text.
struct AnnotateToolStyle: Codable, Equatable, Sendable {
    var color: AnnotateColor
    var strokeWidth: CGFloat
    var filled: Bool
    var fontSize: CGFloat
    var textBackground: Bool
    var redactMode: AnnotateRedactMode
    var redactIntensity: CGFloat
    var arrowStyle: AnnotateArrowStyle
    var textStyle: AnnotateTextStyle
    var spotlightDim: CGFloat

    init(
        color: AnnotateColor,
        strokeWidth: CGFloat,
        filled: Bool,
        fontSize: CGFloat,
        textBackground: Bool,
        redactMode: AnnotateRedactMode,
        redactIntensity: CGFloat,
        arrowStyle: AnnotateArrowStyle = .tapered,
        textStyle: AnnotateTextStyle = .pill,
        spotlightDim: CGFloat = 0.55
    ) {
        self.color = color
        self.strokeWidth = strokeWidth
        self.filled = filled
        self.fontSize = fontSize
        self.textBackground = textBackground
        self.redactMode = redactMode
        self.redactIntensity = redactIntensity
        self.arrowStyle = arrowStyle
        self.textStyle = textStyle
        self.spotlightDim = spotlightDim
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        color = try c.decode(AnnotateColor.self, forKey: .color)
        strokeWidth = try c.decode(CGFloat.self, forKey: .strokeWidth)
        filled = try c.decode(Bool.self, forKey: .filled)
        fontSize = try c.decode(CGFloat.self, forKey: .fontSize)
        textBackground = try c.decode(Bool.self, forKey: .textBackground)
        redactMode = try c.decode(AnnotateRedactMode.self, forKey: .redactMode)
        redactIntensity = try c.decode(CGFloat.self, forKey: .redactIntensity)
        arrowStyle = try c.decodeIfPresent(AnnotateArrowStyle.self, forKey: .arrowStyle) ?? .tapered
        textStyle = try c.decodeIfPresent(AnnotateTextStyle.self, forKey: .textStyle)
            ?? (textBackground ? .pill : .plain)
        spotlightDim = try c.decodeIfPresent(CGFloat.self, forKey: .spotlightDim) ?? 0.55
    }
}

struct AnnotateToolDefaults: Codable, Equatable, Sendable {
    private var styles: [String: AnnotateToolStyle]

    init() {
        styles = [
            AnnotateTool.arrow.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 5, filled: false, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14,
                arrowStyle: .tapered),
            AnnotateTool.line.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 4, filled: false, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.rectangle.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 4, filled: false, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.filledRectangle.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 4, filled: true, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.ellipse.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 4, filled: false, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.freehand.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 4, filled: false, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.highlighter.rawValue: AnnotateToolStyle(
                color: .yellow, strokeWidth: 22, filled: false, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.text.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 3, filled: false, fontSize: 22,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14,
                textStyle: .pill),
            AnnotateTool.counter.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 3, filled: true, fontSize: 20,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.redact.rawValue: AnnotateToolStyle(
                color: .black, strokeWidth: 4, filled: true, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.spotlight.rawValue: AnnotateToolStyle(
                color: .black, strokeWidth: 2, filled: false, fontSize: 18,
                textBackground: false, redactMode: .pixelate, redactIntensity: 14,
                spotlightDim: 0.55)
        ]
    }

    subscript(tool: AnnotateTool) -> AnnotateToolStyle {
        get {
            styles[tool.rawValue]
                ?? AnnotateToolStyle(
                    color: .coral, strokeWidth: 4, filled: tool == .filledRectangle, fontSize: 20,
                    textBackground: true, redactMode: .pixelate, redactIntensity: 14)
        }
        set {
            styles[tool.rawValue] = newValue
        }
    }
}

/// One placed vector, spotlight, or redaction annotation in image pixel coordinates (top-left origin).
struct AnnotateItem: Identifiable, Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case arrow(start: CGPoint, end: CGPoint, strokeWidth: CGFloat, color: AnnotateColor)
        case line(start: CGPoint, end: CGPoint, strokeWidth: CGFloat, color: AnnotateColor)
        case rectangle(rect: CGRect, strokeWidth: CGFloat, color: AnnotateColor, filled: Bool)
        case ellipse(rect: CGRect, strokeWidth: CGFloat, color: AnnotateColor, filled: Bool)
        case freehand(points: [CGPoint], strokeWidth: CGFloat, color: AnnotateColor, isHighlighter: Bool)
        case text(origin: CGPoint, text: String, fontSize: CGFloat, color: AnnotateColor, hasBackground: Bool)
        case counter(center: CGPoint, number: Int, radius: CGFloat, color: AnnotateColor)
        case redact(rect: CGRect, mode: AnnotateRedactMode, intensity: CGFloat)
        case spotlight(rect: CGRect, dimOpacity: CGFloat)
    }

    let id: UUID
    var kind: Kind
    var arrowStyle: AnnotateArrowStyle
    var textStyle: AnnotateTextStyle

    init(
        id: UUID = UUID(),
        kind: Kind,
        arrowStyle: AnnotateArrowStyle = .tapered,
        textStyle: AnnotateTextStyle = .pill
    ) {
        self.id = id
        self.kind = kind
        self.arrowStyle = arrowStyle
        self.textStyle = textStyle
    }

    var associatedTool: AnnotateTool {
        switch kind {
        case .arrow: .arrow
        case .line: .line
        case .rectangle(_, _, _, let filled): filled ? .filledRectangle : .rectangle
        case .ellipse: .ellipse
        case .freehand(_, _, _, let hi): hi ? .highlighter : .freehand
        case .text: .text
        case .counter: .counter
        case .redact: .redact
        case .spotlight: .spotlight
        }
    }

    /// Bounding rectangle in image pixel coordinates.
    var bounds: CGRect {
        switch kind {
        case .arrow(let a, let b, let w, _), .line(let a, let b, let w, _):
            let pad = max(w * 2, 10)
            return CGRect(
                x: min(a.x, b.x), y: min(a.y, b.y),
                width: abs(b.x - a.x), height: abs(b.y - a.y)
            ).insetBy(dx: -pad, dy: -pad)
        case .rectangle(let rect, let w, _, _), .ellipse(let rect, let w, _, _):
            return rect.standardized.insetBy(dx: -w / 2, dy: -w / 2)
        case .freehand(let points, let w, _, _):
            guard let first = points.first else { return .zero }
            var minX = first.x
            var maxX = first.x
            var minY = first.y
            var maxY = first.y
            for p in points.dropFirst() {
                minX = min(minX, p.x)
                maxX = max(maxX, p.x)
                minY = min(minY, p.y)
                maxY = max(maxY, p.y)
            }
            return CGRect(x: minX, y: minY, width: maxX - minX, height: maxY - minY)
                .insetBy(dx: -w / 2, dy: -w / 2)
        case .text(let origin, let text, let fontSize, _, _):
            let lines = text.split(separator: "\n", omittingEmptySubsequences: false)
            let longest = max(lines.map(\.count).max() ?? 1, 1)
            let width = max(CGFloat(longest) * fontSize * 0.62 + 24, fontSize * 2.2)
            let height = CGFloat(max(lines.count, 1)) * fontSize * 1.35 + 16
            return CGRect(x: origin.x, y: origin.y, width: width, height: height)
        case .counter(let center, _, let radius, _):
            return CGRect(
                x: center.x - radius, y: center.y - radius,
                width: radius * 2, height: radius * 2)
        case .redact(let rect, _, _), .spotlight(let rect, _):
            return rect.standardized
        }
    }

    /// CleanShot-style interactive handles in image coordinates.
    var handles: [(handle: AnnotateHandle, point: CGPoint)] {
        switch kind {
        case .arrow(let a, let b, _, _), .line(let a, let b, _, _):
            return [(.start, a), (.end, b)]
        case .rectangle(let rect, _, _, _), .ellipse(let rect, _, _, _),
            .redact(let rect, _, _), .spotlight(let rect, _):
            let r = rect.standardized
            var result: [(AnnotateHandle, CGPoint)] = [
                (.topLeft, CGPoint(x: r.minX, y: r.minY)),
                (.topRight, CGPoint(x: r.maxX, y: r.minY)),
                (.bottomRight, CGPoint(x: r.maxX, y: r.maxY)),
                (.bottomLeft, CGPoint(x: r.minX, y: r.maxY))
            ]
            if r.width >= 48 {
                result.append((.top, CGPoint(x: r.midX, y: r.minY)))
                result.append((.bottom, CGPoint(x: r.midX, y: r.maxY)))
            }
            if r.height >= 48 {
                result.append((.left, CGPoint(x: r.minX, y: r.midY)))
                result.append((.right, CGPoint(x: r.maxX, y: r.midY)))
            }
            return result
        case .freehand, .text, .counter:
            return []
        }
    }

    func hitTest(point: CGPoint, tolerance: CGFloat = 10) -> Bool {
        switch kind {
        case .arrow(let a, let b, let w, _), .line(let a, let b, let w, _):
            return Self.distanceFromSegment(point, a, b) <= max(w * 1.4, tolerance)
        case .rectangle(let rect, let w, _, let filled):
            let std = rect.standardized
            if filled { return std.insetBy(dx: -tolerance, dy: -tolerance).contains(point) }
            let outer = std.insetBy(dx: -(w / 2 + tolerance), dy: -(w / 2 + tolerance))
            let inner = std.insetBy(dx: w / 2 + tolerance, dy: w / 2 + tolerance)
            return outer.contains(point) && (inner.isNull || !inner.contains(point))
        case .ellipse(let rect, let w, _, let filled):
            let std = rect.standardized
            let rx = max(std.width / 2, 1)
            let ry = max(std.height / 2, 1)
            let dx = (point.x - std.midX) / rx
            let dy = (point.y - std.midY) / ry
            let norm = hypot(dx, dy)
            if filled { return norm <= 1.0 + tolerance / min(rx, ry) }
            let band = (w / 2 + tolerance) / min(rx, ry)
            return abs(norm - 1.0) <= band
        case .freehand(let points, let w, _, _):
            let thresh = max(w / 2 + tolerance, tolerance)
            if points.count == 1 { return hypot(point.x - points[0].x, point.y - points[0].y) <= thresh }
            for i in 1..<points.count where Self.distanceFromSegment(point, points[i - 1], points[i]) <= thresh {
                return true
            }
            return false
        case .text, .redact, .spotlight:
            return bounds.insetBy(dx: -tolerance / 2, dy: -tolerance / 2).contains(point)
        case .counter(let center, _, let radius, _):
            return hypot(point.x - center.x, point.y - center.y) <= radius + tolerance
        }
    }

    func translated(by delta: CGSize) -> AnnotateItem {
        var copy = self
        switch kind {
        case .arrow(let a, let b, let w, let c):
            copy.kind = .arrow(
                start: CGPoint(x: a.x + delta.width, y: a.y + delta.height),
                end: CGPoint(x: b.x + delta.width, y: b.y + delta.height),
                strokeWidth: w, color: c)
        case .line(let a, let b, let w, let c):
            copy.kind = .line(
                start: CGPoint(x: a.x + delta.width, y: a.y + delta.height),
                end: CGPoint(x: b.x + delta.width, y: b.y + delta.height),
                strokeWidth: w, color: c)
        case .rectangle(let r, let w, let c, let f):
            copy.kind = .rectangle(
                rect: r.offsetBy(dx: delta.width, dy: delta.height),
                strokeWidth: w, color: c, filled: f)
        case .ellipse(let r, let w, let c, let f):
            copy.kind = .ellipse(
                rect: r.offsetBy(dx: delta.width, dy: delta.height),
                strokeWidth: w, color: c, filled: f)
        case .freehand(let pts, let w, let c, let hi):
            copy.kind = .freehand(
                points: pts.map { CGPoint(x: $0.x + delta.width, y: $0.y + delta.height) },
                strokeWidth: w, color: c, isHighlighter: hi)
        case .text(let o, let t, let fs, let c, let bg):
            copy.kind = .text(
                origin: CGPoint(x: o.x + delta.width, y: o.y + delta.height),
                text: t, fontSize: fs, color: c, hasBackground: bg)
        case .counter(let ctr, let n, let r, let c):
            copy.kind = .counter(
                center: CGPoint(x: ctr.x + delta.width, y: ctr.y + delta.height),
                number: n, radius: r, color: c)
        case .redact(let r, let m, let i):
            copy.kind = .redact(
                rect: r.offsetBy(dx: delta.width, dy: delta.height),
                mode: m, intensity: i)
        case .spotlight(let r, let dim):
            copy.kind = .spotlight(
                rect: r.offsetBy(dx: delta.width, dy: delta.height),
                dimOpacity: dim)
        }
        return copy
    }

    func resized(handle: AnnotateHandle, to point: CGPoint, shift: Bool) -> AnnotateItem {
        var copy = self
        switch kind {
        case .arrow(let a, let b, let w, let c):
            if handle == .start {
                let nextA = shift ? Self.snappedEnd(from: b, to: point) : point
                copy.kind = .arrow(start: nextA, end: b, strokeWidth: w, color: c)
            } else if handle == .end {
                let nextB = shift ? Self.snappedEnd(from: a, to: point) : point
                copy.kind = .arrow(start: a, end: nextB, strokeWidth: w, color: c)
            }
        case .line(let a, let b, let w, let c):
            if handle == .start {
                let nextA = shift ? Self.snappedEnd(from: b, to: point) : point
                copy.kind = .line(start: nextA, end: b, strokeWidth: w, color: c)
            } else if handle == .end {
                let nextB = shift ? Self.snappedEnd(from: a, to: point) : point
                copy.kind = .line(start: a, end: nextB, strokeWidth: w, color: c)
            }
        case .rectangle(let r, let w, let c, let f):
            copy.kind = .rectangle(
                rect: Self.resizedRect(r, handle: handle, to: point, keepSquare: shift),
                strokeWidth: w, color: c, filled: f)
        case .ellipse(let r, let w, let c, let f):
            copy.kind = .ellipse(
                rect: Self.resizedRect(r, handle: handle, to: point, keepSquare: shift),
                strokeWidth: w, color: c, filled: f)
        case .redact(let r, let m, let i):
            copy.kind = .redact(
                rect: Self.resizedRect(r, handle: handle, to: point, keepSquare: shift),
                mode: m, intensity: i)
        case .spotlight(let r, let dim):
            copy.kind = .spotlight(
                rect: Self.resizedRect(r, handle: handle, to: point, keepSquare: shift),
                dimOpacity: dim)
        case .freehand, .text, .counter:
            break
        }
        return copy
    }

    func applyingStyle(_ style: AnnotateToolStyle) -> AnnotateItem {
        var copy = self
        switch kind {
        case .arrow(let a, let b, _, _):
            copy.kind = .arrow(start: a, end: b, strokeWidth: style.strokeWidth, color: style.color)
            copy.arrowStyle = style.arrowStyle
        case .line(let a, let b, _, _):
            copy.kind = .line(start: a, end: b, strokeWidth: style.strokeWidth, color: style.color)
        case .rectangle(let r, _, _, _):
            copy.kind = .rectangle(rect: r, strokeWidth: style.strokeWidth, color: style.color, filled: style.filled)
        case .ellipse(let r, _, _, _):
            copy.kind = .ellipse(rect: r, strokeWidth: style.strokeWidth, color: style.color, filled: style.filled)
        case .freehand(let pts, _, _, let hi):
            copy.kind = .freehand(points: pts, strokeWidth: style.strokeWidth, color: style.color, isHighlighter: hi)
        case .text(let o, let t, _, _, _):
            copy.kind = .text(
                origin: o, text: t, fontSize: style.fontSize, color: style.color,
                hasBackground: style.textStyle == .pill || style.textStyle == .box)
            copy.textStyle = style.textStyle
        case .counter(let ctr, let n, let r, _):
            copy.kind = .counter(center: ctr, number: n, radius: r, color: style.color)
        case .redact(let r, _, _):
            copy.kind = .redact(rect: r, mode: style.redactMode, intensity: style.redactIntensity)
        case .spotlight(let r, _):
            copy.kind = .spotlight(rect: r, dimOpacity: style.spotlightDim)
        }
        return copy
    }

    func extractStyle(into base: AnnotateToolStyle) -> AnnotateToolStyle {
        var s = base
        switch kind {
        case .arrow(_, _, let w, let c):
            s.color = c
            s.strokeWidth = w
            s.arrowStyle = arrowStyle
        case .line(_, _, let w, let c):
            s.color = c
            s.strokeWidth = w
        case .rectangle(_, let w, let c, let f), .ellipse(_, let w, let c, let f):
            s.color = c
            s.strokeWidth = w
            s.filled = f
        case .freehand(_, let w, let c, _):
            s.color = c
            s.strokeWidth = w
        case .text(_, _, let fs, let c, let bg):
            s.color = c
            s.fontSize = fs
            s.textBackground = bg
            s.textStyle = textStyle
        case .counter(_, _, _, let c):
            s.color = c
        case .redact(_, let m, let i):
            s.redactMode = m
            s.redactIntensity = i
        case .spotlight(_, let dim):
            s.spotlightDim = dim
        }
        return s
    }

    static func resizedRect(
        _ rect: CGRect, handle: AnnotateHandle, to point: CGPoint, keepSquare: Bool
    ) -> CGRect {
        let r = rect.standardized
        var minX = r.minX
        var maxX = r.maxX
        var minY = r.minY
        var maxY = r.maxY
        switch handle {
        case .topLeft: minX = point.x; minY = point.y
        case .top: minY = point.y
        case .topRight: maxX = point.x; minY = point.y
        case .right: maxX = point.x
        case .bottomRight: maxX = point.x; maxY = point.y
        case .bottom: maxY = point.y
        case .bottomLeft: minX = point.x; maxY = point.y
        case .left: minX = point.x
        case .start, .end: break
        }
        var next = CGRect(
            x: min(minX, maxX), y: min(minY, maxY),
            width: max(abs(maxX - minX), 6), height: max(abs(maxY - minY), 6))
        if keepSquare, [.topLeft, .topRight, .bottomLeft, .bottomRight].contains(handle) {
            let side = max(next.width, next.height)
            let anchorX = (handle == .topLeft || handle == .bottomLeft) ? r.maxX : r.minX
            let anchorY = (handle == .topLeft || handle == .topRight) ? r.maxY : r.minY
            let nx = (handle == .topLeft || handle == .bottomLeft) ? anchorX - side : anchorX
            let ny = (handle == .topLeft || handle == .topRight) ? anchorY - side : anchorY
            next = CGRect(x: nx, y: ny, width: side, height: side)
        }
        return next
    }

    /// Snaps a dragged endpoint to 45° increments when Shift is held.
    static func snappedEnd(from start: CGPoint, to end: CGPoint) -> CGPoint {
        let dx = end.x - start.x
        let dy = end.y - start.y
        let length = hypot(dx, dy)
        guard length > 0 else { return end }
        let angle = atan2(dy, dx)
        let step = CGFloat.pi / 4
        let snapped = (angle / step).rounded() * step
        return CGPoint(x: start.x + cos(snapped) * length, y: start.y + sin(snapped) * length)
    }

    private static func distanceFromSegment(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let abx = b.x - a.x
        let aby = b.y - a.y
        let lenSq = abx * abx + aby * aby
        guard lenSq > 0.0001 else { return hypot(p.x - a.x, p.y - a.y) }
        let t = min(max(((p.x - a.x) * abx + (p.y - a.y) * aby) / lenSq, 0), 1)
        return hypot(p.x - (a.x + t * abx), p.y - (a.y + t * aby))
    }
}

/// Value-type document state and undo/redo history for the Annotate editor.
struct AnnotateState: Equatable, Sendable {
    var items: [AnnotateItem] = []
    var cropRect: CGRect?
    var background = AnnotateBackgroundStyle()
    var nextCounter = 1
}

struct AnnotateHistory: Sendable {
    private(set) var current: AnnotateState
    private var undoStack: [AnnotateState] = []
    private var redoStack: [AnnotateState] = []
    private let limit: Int

    init(initial: AnnotateState = AnnotateState(), limit: Int = 80) {
        current = initial
        self.limit = limit
    }

    var canUndo: Bool { !undoStack.isEmpty }
    var canRedo: Bool { !redoStack.isEmpty }

    mutating func commit(_ mutate: (inout AnnotateState) -> Void) {
        var next = current
        mutate(&next)
        guard next != current else { return }
        undoStack.append(current)
        if undoStack.count > limit { undoStack.removeFirst() }
        redoStack.removeAll()
        current = next
    }

    @discardableResult
    mutating func undo() -> Bool {
        guard let previous = undoStack.popLast() else { return false }
        redoStack.append(current)
        current = previous
        return true
    }

    @discardableResult
    mutating func redo() -> Bool {
        guard let next = redoStack.popLast() else { return false }
        undoStack.append(current)
        current = next
        return true
    }
}
