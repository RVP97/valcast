import Foundation

enum ScratchpadColorFormat: String, Equatable, Sendable {
    case hex
    case rgb
    case hsl
}

struct ScratchpadColor: Equatable, Sendable {
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double
    var format: ScratchpadColorFormat

    init(
        red: Double, green: Double, blue: Double, alpha: Double = 1,
        format: ScratchpadColorFormat = .hex
    ) {
        self.red = Self.clampUnit(red)
        self.green = Self.clampUnit(green)
        self.blue = Self.clampUnit(blue)
        self.alpha = Self.clampUnit(alpha)
        self.format = format
    }

    private static func clampUnit(_ value: Double) -> Double {
        value.isFinite ? min(max(value, 0), 1) : 0
    }

    var redByte: Int { Int((red * 255).rounded()) }
    var greenByte: Int { Int((green * 255).rounded()) }
    var blueByte: Int { Int((blue * 255).rounded()) }
    var alphaByte: Int { Int((alpha * 255).rounded()) }

    var hexString: String {
        if alpha < 0.999 {
            return String(format: "#%02x%02x%02x%02x", redByte, greenByte, blueByte, alphaByte)
        }
        return String(format: "#%02x%02x%02x", redByte, greenByte, blueByte)
    }

    var rgbString: String {
        if alpha < 0.999 {
            let a = ScratchpadFormatter.formatPlainNumber(alpha, precision: 2, grouped: false)
            return "rgba(\(redByte), \(greenByte), \(blueByte), \(a))"
        }
        return "rgb(\(redByte), \(greenByte), \(blueByte))"
    }

    var hslComponents: (h: Double, s: Double, l: Double) {
        let maxC = max(red, green, blue)
        let minC = min(red, green, blue)
        let delta = maxC - minC
        let l = (maxC + minC) / 2
        guard delta > 1e-9 else { return (0, 0, l * 100) }
        let s = l > 0.5 ? delta / (2 - maxC - minC) : delta / (maxC + minC)
        var h: Double
        if maxC == red {
            h = (green - blue) / delta + (green < blue ? 6 : 0)
        } else if maxC == green {
            h = (blue - red) / delta + 2
        } else {
            h = (red - green) / delta + 4
        }
        h *= 60
        return (h, s * 100, l * 100)
    }

    var hslString: String {
        let (h, s, l) = hslComponents
        let hi = (ScratchpadIntConversion.exactInt(h) ?? 0) % 360
        let si = ScratchpadIntConversion.exactInt(s) ?? 0
        let li = ScratchpadIntConversion.exactInt(l) ?? 0
        if alpha < 0.999 {
            let a = ScratchpadFormatter.formatPlainNumber(alpha, precision: 2, grouped: false)
            return "hsla(\(hi)°, \(si)%, \(li)%, \(a))"
        }
        return "hsl(\(hi)°, \(si)%, \(li)%)"
    }

    var formatted: String {
        switch format {
        case .hex: hexString
        case .rgb: rgbString
        case .hsl: hslString
        }
    }

    func converted(to target: ScratchpadColorFormat) -> ScratchpadColor {
        ScratchpadColor(red: red, green: green, blue: blue, alpha: alpha, format: target)
    }

    static func parse(_ raw: String) -> ScratchpadColor? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        if trimmed.hasPrefix("#") {
            return parseHex(String(trimmed.dropFirst()))
        }
        let lower = trimmed.lowercased()
        if lower.hasPrefix("rgb(") || lower.hasPrefix("rgba(") {
            return parseRGB(trimmed)
        }
        if lower.hasPrefix("hsl(") || lower.hasPrefix("hsla(") {
            return parseHSL(trimmed)
        }
        return nil
    }

    static func parseFormatTarget(_ word: String) -> ScratchpadColorFormat? {
        switch word.lowercased() {
        case "hex": .hex
        case "rgb", "rgba": .rgb
        case "hsl", "hsla": .hsl
        default: nil
        }
    }

    private static func parseHex(_ hex: String) -> ScratchpadColor? {
        guard hex.allSatisfy({ $0.isHexDigit }) else { return nil }
        switch hex.count {
        case 3:
            let chars = Array(hex)
            guard let r = Int(String([chars[0], chars[0]]), radix: 16),
                let g = Int(String([chars[1], chars[1]]), radix: 16),
                let b = Int(String([chars[2], chars[2]]), radix: 16)
            else { return nil }
            return ScratchpadColor(
                red: Double(r) / 255, green: Double(g) / 255, blue: Double(b) / 255, format: .hex)
        case 6:
            guard let value = UInt64(hex, radix: 16) else { return nil }
            let r = Double((value >> 16) & 0xff) / 255
            let g = Double((value >> 8) & 0xff) / 255
            let b = Double(value & 0xff) / 255
            return ScratchpadColor(red: r, green: g, blue: b, format: .hex)
        case 8:
            guard let value = UInt64(hex, radix: 16) else { return nil }
            let r = Double((value >> 24) & 0xff) / 255
            let g = Double((value >> 16) & 0xff) / 255
            let b = Double((value >> 8) & 0xff) / 255
            let a = Double(value & 0xff) / 255
            return ScratchpadColor(red: r, green: g, blue: b, alpha: a, format: .hex)
        default:
            return nil
        }
    }

    private static func parseRGB(_ text: String) -> ScratchpadColor? {
        guard let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"),
            open < close
        else { return nil }
        let inner = text[text.index(after: open)..<close]
        let parts = inner.split(whereSeparator: { $0 == "," || $0 == "/" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard parts.count == 3 || parts.count == 4 else { return nil }
        guard let r = parseChannel(parts[0], maxVal: 255),
            let g = parseChannel(parts[1], maxVal: 255),
            let b = parseChannel(parts[2], maxVal: 255)
        else { return nil }
        let a: Double
        if parts.count == 4 {
            guard let parsedA = parseChannel(parts[3], maxVal: 1) else { return nil }
            a = parsedA
        } else {
            a = 1
        }
        return ScratchpadColor(red: r, green: g, blue: b, alpha: a, format: .rgb)
    }

    private static func parseHSL(_ text: String) -> ScratchpadColor? {
        guard let open = text.firstIndex(of: "("), let close = text.lastIndex(of: ")"),
            open < close
        else { return nil }
        let inner = text[text.index(after: open)..<close]
        let parts = inner.split(whereSeparator: { $0 == "," || $0 == "/" })
            .map { $0.trimmingCharacters(in: .whitespaces) }
            .filter { !$0.isEmpty }
        guard parts.count == 3 || parts.count == 4 else { return nil }
        let hClean = parts[0].replacingOccurrences(of: "deg", with: "")
            .replacingOccurrences(of: "°", with: "")
        guard let hDeg = Double(hClean),
            let sVal = Double(parts[1].replacingOccurrences(of: "%", with: "")),
            let lVal = Double(parts[2].replacingOccurrences(of: "%", with: ""))
        else { return nil }
        let a: Double
        if parts.count == 4 {
            guard let parsedA = parseChannel(parts[3], maxVal: 1) else { return nil }
            a = parsedA
        } else {
            a = 1
        }
        let h = ((hDeg.truncatingRemainder(dividingBy: 360)) + 360).truncatingRemainder(dividingBy: 360)
        let s = min(max(sVal / 100, 0), 1)
        let l = min(max(lVal / 100, 0), 1)
        let c = (1 - abs(2 * l - 1)) * s
        let x = c * (1 - abs((h / 60).truncatingRemainder(dividingBy: 2) - 1))
        let m = l - c / 2
        let (r1, g1, b1): (Double, Double, Double) = switch h {
        case 0..<60: (c, x, 0)
        case 60..<120: (x, c, 0)
        case 120..<180: (0, c, x)
        case 180..<240: (0, x, c)
        case 240..<300: (x, 0, c)
        default: (c, 0, x)
        }
        return ScratchpadColor(red: r1 + m, green: g1 + m, blue: b1 + m, alpha: a, format: .hsl)
    }

    private static func parseChannel(_ part: String, maxVal: Double) -> Double? {
        if part.hasSuffix("%") {
            guard let pct = Double(part.dropLast()) else { return nil }
            return min(max(pct / 100, 0), 1)
        }
        guard let num = Double(part) else { return nil }
        return min(max(num / maxVal, 0), 1)
    }
}
