import CoreGraphics
import Foundation

/// Active tool in the built-in Annotate editor.
enum AnnotateTool: String, CaseIterable, Identifiable, Sendable {
    case select
    case arrow
    case line
    case rectangle
    case ellipse
    case freehand
    case highlighter
    case text
    case counter
    case redact
    case crop

    var id: String { rawValue }

    var shortcutKey: String {
        switch self {
        case .select: "v"
        case .arrow: "a"
        case .line: "l"
        case .rectangle: "r"
        case .ellipse: "o"
        case .freehand: "p"
        case .highlighter: "h"
        case .text: "t"
        case .counter: "n"
        case .redact: "b"
        case .crop: "c"
        }
    }

    var systemImage: String {
        switch self {
        case .select: "cursorarrow"
        case .arrow: "arrow.up.right"
        case .line: "line.diagonal"
        case .rectangle: "rectangle"
        case .ellipse: "circle"
        case .freehand: "pencil.tip"
        case .highlighter: "highlighter"
        case .text: "textformat"
        case .counter: "1.circle"
        case .redact: "checkerboard.rectangle"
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
    case ratio1x1

    var id: String { rawValue }

    var value: CGFloat? {
        switch self {
        case .auto: nil
        case .ratio16x9: 16.0 / 9.0
        case .ratio4x3: 4.0 / 3.0
        case .ratio1x1: 1.0
        }
    }

    var label: String {
        switch self {
        case .auto: "Auto"
        case .ratio16x9: "16:9"
        case .ratio4x3: "4:3"
        case .ratio1x1: "1:1"
        }
    }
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
    var cornerRadius: CGFloat = 14
    var shadowRadius: CGFloat = 28
    var aspectRatio: AnnotateAspectRatio = .auto

    var isEnabled: Bool { preset != .none }

    /// Output canvas size and where the screenshot sits inside it, in pixels.
    func layout(for imageSize: CGSize) -> (canvas: CGSize, imageRect: CGRect) {
        guard isEnabled, imageSize.width > 0, imageSize.height > 0 else {
            return (imageSize, CGRect(origin: .zero, size: imageSize))
        }
        let pad = max(0, padding)
        var width = imageSize.width + pad * 2
        var height = imageSize.height + pad * 2
        if let ratio = aspectRatio.value {
            let current = width / max(height, 1)
            if current < ratio {
                width = (height * ratio).rounded()
            } else {
                height = (width / ratio).rounded()
            }
        }
        let origin = CGPoint(
            x: ((width - imageSize.width) / 2).rounded(),
            y: ((height - imageSize.height) / 2).rounded())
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
}

struct AnnotateToolDefaults: Codable, Equatable, Sendable {
    private var styles: [String: AnnotateToolStyle]

    init() {
        styles = [
            AnnotateTool.arrow.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 4, filled: false, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.line.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 4, filled: false, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.rectangle.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 4, filled: false, fontSize: 18,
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
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.counter.rawValue: AnnotateToolStyle(
                color: .coral, strokeWidth: 3, filled: true, fontSize: 20,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14),
            AnnotateTool.redact.rawValue: AnnotateToolStyle(
                color: .black, strokeWidth: 4, filled: true, fontSize: 18,
                textBackground: true, redactMode: .pixelate, redactIntensity: 14)
        ]
    }

    subscript(tool: AnnotateTool) -> AnnotateToolStyle {
        get {
            styles[tool.rawValue]
                ?? AnnotateToolStyle(
                    color: .coral, strokeWidth: 4, filled: false, fontSize: 20,
                    textBackground: true, redactMode: .pixelate, redactIntensity: 14)
        }
        set {
            styles[tool.rawValue] = newValue
        }
    }
}

/// One placed vector or redaction annotation in image pixel coordinates (top-left origin).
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
    }

    let id: UUID
    var kind: Kind

    init(id: UUID = UUID(), kind: Kind) {
        self.id = id
        self.kind = kind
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
            let width = max(CGFloat(longest) * fontSize * 0.62 + 20, fontSize * 2)
            let height = CGFloat(max(lines.count, 1)) * fontSize * 1.3 + 14
            return CGRect(x: origin.x, y: origin.y, width: width, height: height)
        case .counter(let center, _, let radius, _):
            return CGRect(
                x: center.x - radius, y: center.y - radius,
                width: radius * 2, height: radius * 2)
        case .redact(let rect, _, _):
            return rect.standardized
        }
    }

    func hitTest(point: CGPoint, tolerance: CGFloat = 10) -> Bool {
        switch kind {
        case .arrow(let a, let b, let w, _), .line(let a, let b, let w, _):
            return Self.distanceFromSegment(point, a, b) <= max(w, tolerance)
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
        case .text, .redact:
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
        }
        return copy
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
