import Foundation

enum SystemStatsFormatting {
    static func wholePercent(_ value: Double) -> String {
        let clamped = Int(min(max(value.rounded(), 0), 100))
        return "\(clamped)%"
    }

    static func precisePercent(_ value: Double, locale: Locale = .current) -> String {
        let clamped = min(max(value, 0), 100) / 100
        return clamped.formatted(.percent.precision(.fractionLength(1)).locale(locale))
    }

    static func rate(_ bytesPerSec: Double, locale: Locale = .current) -> String {
        let value = max(0, bytesPerSec)
        if value < 1024 {
            return "\(Int(value.rounded())) B/s"
        }
        let kb = value / 1024
        if kb < 1024 {
            return formatUnit(kb, unit: "KB/s", locale: locale)
        }
        let mb = kb / 1024
        if mb < 1024 {
            return formatUnit(mb, unit: "MB/s", locale: locale)
        }
        return formatUnit(mb / 1024, unit: "GB/s", locale: locale)
    }

    /// Ultra-compact rate for stacked menu bar readouts (e.g. `12.4M`, `480K`, `0B`).
    static func menuBarRate(_ bytesPerSec: Double) -> String {
        let value = max(0, bytesPerSec)
        if value < 1024 {
            return "\(Int(value.rounded()))B"
        }
        let kb = value / 1024
        if kb < 1024 {
            return kb >= 100 ? "\(Int(kb.rounded()))K" : String(format: "%.1fK", kb)
        }
        let mb = kb / 1024
        if mb < 1024 {
            return mb >= 100 ? "\(Int(mb.rounded()))M" : String(format: "%.1fM", mb)
        }
        let gb = mb / 1024
        return String(format: "%.1fG", gb)
    }

    static func memoryBytes(_ bytes: UInt64, locale: Locale = .current) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .memory).locale(locale))
    }

    static func storageBytes(_ bytes: UInt64, locale: Locale = .current) -> String {
        Int64(clamping: bytes).formatted(.byteCount(style: .file).locale(locale))
    }

    static func uptime(_ seconds: TimeInterval) -> String {
        let total = max(0, Int(seconds))
        let days = total / 86_400
        let hours = (total % 86_400) / 3_600
        let minutes = (total % 3_600) / 60
        if days > 0 {
            return "\(days)d \(hours)h \(minutes)m"
        }
        if hours > 0 {
            return "\(hours)h \(minutes)m"
        }
        return "\(minutes)m"
    }

    static func timeRemaining(_ minutes: Int) -> String {
        let clamped = max(0, minutes)
        let hours = clamped / 60
        let mins = clamped % 60
        if hours > 0 {
            return "\(hours)h \(mins)m"
        }
        return "\(mins)m"
    }

    static func watts(_ value: Double) -> String {
        let sign = value > 0.05 ? "+" : (value < -0.05 ? "−" : "")
        return "\(sign)\(String(format: "%.1f W", abs(value)))"
    }

    static func temperature(_ celsius: Double) -> String {
        String(format: "%.1f°C", celsius)
    }

    static func loadAverage(_ load: SystemStatsLoadAverage) -> String {
        String(format: "%.2f  %.2f  %.2f", load.one, load.five, load.fifteen)
    }

    private static func formatUnit(_ value: Double, unit: String, locale: Locale) -> String {
        let digits = value >= 100 ? 0 : 1
        let number = value.formatted(.number.precision(.fractionLength(digits)).locale(locale))
        return "\(number) \(unit)"
    }
}
