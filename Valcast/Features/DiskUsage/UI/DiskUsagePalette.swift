import SwiftUI

/// Harmonious 12-hue branch palette inspired by DaisyDisk, tuned for both Dark and Light surfaces.
enum DiskUsagePalette {
    private struct Swatch {
        let hue: Double
        let darkSat: Double
        let darkBright: Double
        let lightSat: Double
        let lightBright: Double
    }

    private static let swatches: [Swatch] = [
        Swatch(hue: 0.57, darkSat: 0.72, darkBright: 0.92, lightSat: 0.76, lightBright: 0.80),
        Swatch(hue: 0.48, darkSat: 0.68, darkBright: 0.86, lightSat: 0.74, lightBright: 0.72),
        Swatch(hue: 0.37, darkSat: 0.62, darkBright: 0.84, lightSat: 0.68, lightBright: 0.70),
        Swatch(hue: 0.14, darkSat: 0.74, darkBright: 0.94, lightSat: 0.82, lightBright: 0.82),
        Swatch(hue: 0.07, darkSat: 0.76, darkBright: 0.94, lightSat: 0.80, lightBright: 0.84),
        Swatch(hue: 0.98, darkSat: 0.70, darkBright: 0.92, lightSat: 0.74, lightBright: 0.82),
        Swatch(hue: 0.88, darkSat: 0.62, darkBright: 0.90, lightSat: 0.68, lightBright: 0.78),
        Swatch(hue: 0.76, darkSat: 0.60, darkBright: 0.92, lightSat: 0.66, lightBright: 0.80),
        Swatch(hue: 0.66, darkSat: 0.64, darkBright: 0.92, lightSat: 0.70, lightBright: 0.80),
        Swatch(hue: 0.52, darkSat: 0.56, darkBright: 0.88, lightSat: 0.62, lightBright: 0.74),
        Swatch(hue: 0.27, darkSat: 0.58, darkBright: 0.84, lightSat: 0.64, lightBright: 0.70),
        Swatch(hue: 0.03, darkSat: 0.66, darkBright: 0.90, lightSat: 0.72, lightBright: 0.80)
    ]

    static func color(
        index: UInt8, depth: Int, isDark: Bool, highlighted: Bool = false, dimmed: Bool = false
    ) -> Color {
        sliceRadialColors(
            index: index, depth: depth, isDark: isDark, highlighted: highlighted, dimmed: dimmed
        ).inner
    }

    /// Inner-to-outer radial shading pair: richer inner rings, softer outer rings, luminous on hover.
    static func sliceRadialColors(
        index: UInt8, depth: Int, isDark: Bool, highlighted: Bool = false, dimmed: Bool = false
    ) -> (inner: Color, outer: Color) {
        let opacity = dimmed ? (isDark ? 0.30 : 0.36) : 1.0
        if index == DiskNode.fileColorIndex {
            let innerBright = isDark
                ? (highlighted ? 0.66 : 0.48)
                : (highlighted ? 0.58 : 0.72)
            let outerBright = isDark
                ? (highlighted ? 0.54 : 0.38)
                : (highlighted ? 0.48 : 0.63)
            let sat = isDark ? 0.11 : 0.13
            return (
                Color(hue: 0.62, saturation: sat, brightness: innerBright).opacity(opacity),
                Color(hue: 0.62, saturation: sat + 0.02, brightness: outerBright).opacity(opacity)
            )
        }

        let swatch = swatches[Int(index) % swatches.count]
        let depthStep = Double(max(0, depth - 1))
        if isDark {
            let baseSat = max(0.30, swatch.darkSat - depthStep * 0.085 + (highlighted ? 0.06 : 0))
            let innerBright = min(
                1.0, swatch.darkBright - depthStep * 0.055 + (highlighted ? 0.14 : 0.03))
            let outerBright = max(
                0.28, swatch.darkBright - depthStep * 0.065 - 0.10 + (highlighted ? 0.10 : 0))
            return (
                Color(hue: swatch.hue, saturation: min(0.95, baseSat), brightness: innerBright)
                    .opacity(opacity),
                Color(hue: swatch.hue, saturation: min(0.95, baseSat * 0.92), brightness: outerBright)
                    .opacity(opacity)
            )
        } else {
            let baseSat = max(0.28, swatch.lightSat - depthStep * 0.095 + (highlighted ? 0.08 : 0))
            let innerBright = min(
                0.96, swatch.lightBright + depthStep * 0.045 + (highlighted ? 0.08 : 0.02))
            let outerBright = max(
                0.35, swatch.lightBright + depthStep * 0.035 - 0.07 + (highlighted ? 0.05 : 0))
            return (
                Color(hue: swatch.hue, saturation: min(0.95, baseSat), brightness: innerBright)
                    .opacity(opacity),
                Color(hue: swatch.hue, saturation: min(0.95, baseSat * 0.90), brightness: outerBright)
                    .opacity(opacity)
            )
        }
    }

    static func dotColor(for index: UInt8, isDark: Bool) -> Color {
        color(index: index, depth: 1, isDark: isDark)
    }

    static func separatorStroke(isDark: Bool) -> Color {
        isDark ? Color.black.opacity(0.68) : Color.black.opacity(0.24)
    }

    static func hoverBevelStroke(isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.92) : Color.black.opacity(0.72)
    }

    static func hoverInnerSheen(isDark: Bool) -> Color {
        isDark ? Color.white.opacity(0.38) : Color.white.opacity(0.55)
    }

    static func hubFill(isDark: Bool, hovering: Bool) -> Color {
        if isDark {
            return Color(white: hovering ? 0.18 : 0.12)
        } else {
            return Color(white: hovering ? 0.94 : 0.98)
        }
    }

    static func hubGradientColors(isDark: Bool, hovering: Bool) -> [Color] {
        if isDark {
            return [
                Color(white: hovering ? 0.22 : 0.16),
                Color(white: hovering ? 0.14 : 0.09)
            ]
        } else {
            return [
                Color(white: hovering ? 0.96 : 1.0),
                Color(white: hovering ? 0.89 : 0.94)
            ]
        }
    }

    static func hubHaloColor(isDark: Bool, accentColor: Color?, hoveringHub: Bool) -> Color {
        if let accentColor {
            return accentColor.opacity(isDark ? 0.42 : 0.36)
        }
        if hoveringHub {
            return Color.accentColor.opacity(isDark ? 0.45 : 0.35)
        }
        return isDark ? Color.white.opacity(0.18) : Color.black.opacity(0.12)
    }
}
