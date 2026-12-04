import Foundation

enum ScratchpadNumberDisplay: Equatable, Sendable {
    case standard
    case hex
    case binary
    case octal
    case scientific
    case signedPercent
}

enum ScratchpadValue: Equatable, Sendable {
    case number(Double, unit: ScratchpadUnit?, isPercent: Bool, display: ScratchpadNumberDisplay)
    case date(Date, timeZone: TimeZone, showDate: Bool, showTime: Bool)
    case color(ScratchpadColor)

    static func scalar(_ value: Double, display: ScratchpadNumberDisplay = .standard) -> ScratchpadValue {
        .number(value, unit: nil, isPercent: false, display: display)
    }

    static func percent(_ value: Double, signed: Bool = false) -> ScratchpadValue {
        .number(value, unit: nil, isPercent: true, display: signed ? .signedPercent : .standard)
    }

    static func quantity(_ value: Double, unit: ScratchpadUnit) -> ScratchpadValue {
        .number(value, unit: unit, isPercent: false, display: .standard)
    }

    var numericValue: Double? {
        guard case .number(let value, _, _, _) = self else { return nil }
        return value
    }

    var unit: ScratchpadUnit? {
        guard case .number(_, let unit, _, _) = self else { return nil }
        return unit
    }

    var isPercentValue: Bool {
        guard case .number(_, _, let isPercent, _) = self else { return false }
        return isPercent
    }

    var colorValue: ScratchpadColor? {
        guard case .color(let color) = self else { return nil }
        return color
    }
}

enum ScratchpadFormatter {
    static func format(_ value: ScratchpadValue, config: ScratchpadCalcConfig) -> String {
        switch value {
        case .number(let raw, let unit, let isPercent, let display):
            let number = abs(raw) < 1e-12 ? 0 : raw
            if isPercent {
                let prefix = (display == .signedPercent && number > 0) ? "+" : ""
                let body = formatPlainNumber(
                    number, precision: min(config.precision, 4), grouped: config.groupThousands)
                return "\(prefix)\(body)%"
            }
            if let unit {
                return formatQuantity(number, unit: unit, config: config)
            }
            return formatScalar(number, display: display, config: config)
        case .date(let date, let tz, let showDate, let showTime):
            return formatDate(date, timeZone: tz, showDate: showDate, showTime: showTime)
        case .color(let color):
            return color.formatted
        }
    }

    static func copyString(_ value: ScratchpadValue, config: ScratchpadCalcConfig) -> String {
        format(value, config: config)
    }

    static func formatPlainNumber(
        _ value: Double, precision: Int, grouped: Bool, minFractionDigits: Int = 0
    ) -> String {
        guard value.isFinite else { return "" }
        let clampedPrecision = min(max(precision, 0), 10)
        let normalized = abs(value) < 1e-12 ? 0 : value
        if abs(normalized) >= 1e15 || (normalized != 0 && abs(normalized) < 1e-9) {
            return formatScientific(normalized, precision: max(2, clampedPrecision))
        }
        let isNegative = normalized < 0
        // Nudge away from binary float rounding boundary (e.g. 15.524999999999999 -> 15.525).
        let scale = pow(10.0, Double(clampedPrecision))
        let roundedAbs = ((abs(normalized) * scale) + 1e-9).rounded() / scale
        let rawFixed = String(format: "%.\(clampedPrecision)f", roundedAbs)
        let parts = rawFixed.split(separator: ".", maxSplits: 1)
        let intPart = grouped ? groupDigits(String(parts[0])) : String(parts[0])
        var fracPart = parts.count > 1 ? String(parts[1]) : ""
        while fracPart.count > minFractionDigits && fracPart.last == "0" {
            fracPart.removeLast()
        }
        let sign = (isNegative && roundedAbs > 0) ? "-" : ""
        if fracPart.isEmpty {
            return "\(sign)\(intPart)"
        }
        return "\(sign)\(intPart).\(fracPart)"
    }

    private static func groupDigits(_ digits: String) -> String {
        guard digits.count > 3 else { return digits }
        var result = ""
        result.reserveCapacity(digits.count + digits.count / 3)
        let count = digits.count
        for (index, ch) in digits.enumerated() {
            if index > 0 && (count - index) % 3 == 0 {
                result.append(",")
            }
            result.append(ch)
        }
        return result
    }

    private static func formatScalar(
        _ value: Double, display: ScratchpadNumberDisplay, config: ScratchpadCalcConfig
    ) -> String {
        switch display {
        case .standard, .signedPercent:
            return formatPlainNumber(value, precision: config.precision, grouped: config.groupThousands)
        case .hex:
            guard let intVal = ScratchpadIntConversion.exactInt64(value) else {
                return formatPlainNumber(value, precision: config.precision, grouped: config.groupThousands)
            }
            return intVal < 0
                ? "-0x" + String(intVal.magnitude, radix: 16, uppercase: false)
                : "0x" + String(intVal.magnitude, radix: 16, uppercase: false)
        case .binary:
            guard let intVal = ScratchpadIntConversion.exactInt64(value) else {
                return formatPlainNumber(value, precision: config.precision, grouped: config.groupThousands)
            }
            return intVal < 0
                ? "-0b" + String(intVal.magnitude, radix: 2)
                : "0b" + String(intVal.magnitude, radix: 2)
        case .octal:
            guard let intVal = ScratchpadIntConversion.exactInt64(value) else {
                return formatPlainNumber(value, precision: config.precision, grouped: config.groupThousands)
            }
            return intVal < 0
                ? "-0o" + String(intVal.magnitude, radix: 8)
                : "0o" + String(intVal.magnitude, radix: 8)
        case .scientific:
            return formatScientific(value, precision: max(2, config.precision))
        }
    }

    private static func formatScientific(_ value: Double, precision: Int) -> String {
        guard value.isFinite else { return "" }
        guard value != 0 else { return "0" }
        let sign = value < 0 ? "-" : ""
        let absVal = abs(value)
        guard let exp = ScratchpadIntConversion.exactInt(floor(log10(absVal))) else { return "" }
        let mantissa = absVal / pow(10.0, Double(exp))
        let mantissaStr = formatPlainNumber(mantissa, precision: precision, grouped: false)
        return "\(sign)\(mantissaStr)e\(exp)"
    }

    private static func formatQuantity(
        _ value: Double, unit: ScratchpadUnit, config: ScratchpadCalcConfig
    ) -> String {
        if unit.isCurrency {
            let isNegative = value < 0
            let magnitude = abs(value)
            let isCrypto = ["BTC", "ETH", "SOL", "LTC", "BNB", "DOT", "ADA"].contains(unit.currencyCode ?? "")
            let maxDecimals = isCrypto ? max(config.precision, 6) : 2
            let roundedCents = ((magnitude * 100.0) + 1e-7).rounded() / 100.0
            let hasCents = !isCrypto && abs(roundedCents - roundedCents.rounded()) > 1e-6
            let body = formatPlainNumber(
                magnitude,
                precision: maxDecimals,
                grouped: config.groupThousands,
                minFractionDigits: hasCents ? 2 : 0
            )
            let sign = (isNegative && magnitude > 1e-12) ? "-" : ""
            if let prefix = unit.prefixSymbol {
                return "\(sign)\(prefix)\(body)"
            }
            return "\(sign)\(body) \(unit.symbol)"
        }
        let body = formatPlainNumber(value, precision: config.precision, grouped: config.groupThousands)
        if unit.symbol == "°" || unit.symbol == "°C" || unit.symbol == "°F" {
            return "\(body)\(unit.symbol)"
        }
        return "\(body) \(unit.symbol)"
    }

    private static func formatDate(
        _ date: Date, timeZone: TimeZone, showDate: Bool, showTime: Bool
    ) -> String {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.timeZone = timeZone
        if showDate && showTime {
            formatter.dateFormat = "MMM d, yyyy h:mm a"
            let abbr = shortZoneAbbreviation(for: timeZone, at: date)
            return "\(formatter.string(from: date)) \(abbr)"
        }
        if showTime {
            formatter.dateFormat = "h:mm a"
            let abbr = shortZoneAbbreviation(for: timeZone, at: date)
            return "\(formatter.string(from: date)) \(abbr)"
        }
        formatter.dateFormat = "MMM d, yyyy"
        return formatter.string(from: date)
    }

    private static func shortZoneAbbreviation(for timeZone: TimeZone, at date: Date) -> String {
        if let abbr = timeZone.abbreviation(for: date), !abbr.isEmpty {
            return abbr
        }
        let seconds = timeZone.secondsFromGMT(for: date)
        let hours = seconds / 3_600
        let mins = abs(seconds % 3_600) / 60
        if mins == 0 {
            return String(format: "UTC%+d", hours)
        }
        return String(format: "UTC%+d:%02d", hours, mins)
    }
}

enum ScratchpadIntConversion {
    static func exactInt64(_ value: Double) -> Int64? {
        guard value.isFinite else { return nil }
        return Int64(exactly: value.rounded())
    }

    static func exactInt(_ value: Double) -> Int? {
        guard value.isFinite else { return nil }
        return Int(exactly: value.rounded())
    }
}
