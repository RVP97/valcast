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
        let opacity = dimmed ? 0.34 : 1.0
        if index == DiskNode.fileColorIndex {
            let base =
                isDark
                ? Color(hue: 0.62, saturation: 0.10, brightness: highlighted ? 0.62 : 0.44)
                : Color(hue: 0.62, saturation: 0.12, brightness: highlighted ? 0.56 : 0.68)
            return base.opacity(opacity)
        }

        let swatch = swatches[Int(index) % swatches.count]
        let depthStep = Double(max(0, depth - 1))
        if isDark {
            let sat = max(0.32, swatch.darkSat - depthStep * 0.07)
            let bright = min(0.98, swatch.darkBright - depthStep * 0.05 + (highlighted ? 0.12 : 0))
            return Color(hue: swatch.hue, saturation: sat, brightness: bright).opacity(opacity)
        } else {
            let sat = max(0.30, swatch.lightSat - depthStep * 0.08)
            let bright = min(0.95, swatch.lightBright + depthStep * 0.04 + (highlighted ? 0.08 : 0))
            return Color(hue: swatch.hue, saturation: sat, brightness: bright).opacity(opacity)
        }
    }

    static func dotColor(for index: UInt8, isDark: Bool) -> Color {
        color(index: index, depth: 1, isDark: isDark)
    }

    static func separatorStroke(isDark: Bool) -> Color {
        isDark ? Color.black.opacity(0.45) : Color.white.opacity(0.75)
    }

    static func hubFill(isDark: Bool, hovering: Bool) -> Color {
        if isDark {
            return Color(white: hovering ? 0.18 : 0.13)
        } else {
            return Color(white: hovering ? 0.94 : 0.98)
        }
    }
}
