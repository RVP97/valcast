import Foundation

enum ScratchpadDateTime {
    struct ParsedDateTime {
        let date: Date
        let timeZone: TimeZone
        let showDate: Bool
        let showTime: Bool
    }

    private static let cityToIANA: [String: String] = [
        // Americas
        "cdmx": "America/Mexico_City", "mexico city": "America/Mexico_City", "mexico": "America/Mexico_City",
        "guadalajara": "America/Mexico_City", "monterrey": "America/Monterrey", "cancun": "America/Cancun",
        "tijuana": "America/Tijuana",
        "nyc": "America/New_York", "new york": "America/New_York", "manhattan": "America/New_York",
        "boston": "America/New_York", "miami": "America/New_York", "atlanta": "America/New_York",
        "washington": "America/New_York", "dc": "America/New_York", "philadelphia": "America/New_York",
        "toronto": "America/Toronto", "montreal": "America/Toronto", "ottawa": "America/Toronto",
        "chicago": "America/Chicago", "dallas": "America/Chicago", "houston": "America/Chicago",
        "austin": "America/Chicago", "minneapolis": "America/Chicago",
        "denver": "America/Denver", "phoenix": "America/Phoenix", "salt lake city": "America/Denver",
        "sf": "America/Los_Angeles", "san francisco": "America/Los_Angeles", "la": "America/Los_Angeles",
        "los angeles": "America/Los_Angeles", "seattle": "America/Los_Angeles", "portland": "America/Los_Angeles",
        "san diego": "America/Los_Angeles", "las vegas": "America/Los_Angeles", "vancouver": "America/Vancouver",
        "anchorage": "America/Anchorage", "honolulu": "Pacific/Honolulu", "hawaii": "Pacific/Honolulu",
        "bogota": "America/Bogota", "lima": "America/Lima", "santiago": "America/Santiago",
        "buenos aires": "America/Argentina/Buenos_Aires", "sao paulo": "America/Sao_Paulo",
        "rio": "America/Sao_Paulo", "rio de janeiro": "America/Sao_Paulo", "montevideo": "America/Montevideo",
        "caracas": "America/Caracas", "panama": "America/Panama", "san jose": "America/Costa_Rica",
        // Europe
        "london": "Europe/London", "uk": "Europe/London", "dublin": "Europe/Dublin", "lisbon": "Europe/Lisbon",
        "madrid": "Europe/Madrid", "barcelona": "Europe/Madrid", "paris": "Europe/Paris",
        "berlin": "Europe/Berlin", "munich": "Europe/Berlin", "frankfurt": "Europe/Berlin",
        "amsterdam": "Europe/Amsterdam", "brussels": "Europe/Brussels", "zurich": "Europe/Zurich",
        "geneva": "Europe/Zurich", "rome": "Europe/Rome", "milan": "Europe/Rome", "vienna": "Europe/Vienna",
        "prague": "Europe/Prague", "warsaw": "Europe/Warsaw", "stockholm": "Europe/Stockholm",
        "oslo": "Europe/Oslo", "copenhagen": "Europe/Copenhagen", "helsinki": "Europe/Helsinki",
        "athens": "Europe/Athens", "istanbul": "Europe/Istanbul", "moscow": "Europe/Moscow",
        "kyiv": "Europe/Kyiv", "reykjavik": "Atlantic/Reykjavik",
        // Middle East & Africa
        "dubai": "Asia/Dubai", "abu dhabi": "Asia/Dubai", "riyadh": "Asia/Riyadh", "doha": "Asia/Qatar",
        "tel aviv": "Asia/Jerusalem", "jerusalem": "Asia/Jerusalem", "cairo": "Africa/Cairo",
        "johannesburg": "Africa/Johannesburg", "cape town": "Africa/Johannesburg",
        "lagos": "Africa/Lagos", "nairobi": "Africa/Nairobi", "casablanca": "Africa/Casablanca",
        // Asia & Pacific
        "mumbai": "Asia/Kolkata", "delhi": "Asia/Kolkata", "new delhi": "Asia/Kolkata",
        "bangalore": "Asia/Kolkata", "bengaluru": "Asia/Kolkata", "kolkata": "Asia/Kolkata", "india": "Asia/Kolkata",
        "karachi": "Asia/Karachi", "dhaka": "Asia/Dhaka", "bangkok": "Asia/Bangkok",
        "jakarta": "Asia/Jakarta", "ho chi minh": "Asia/Ho_Chi_Minh", "hanoi": "Asia/Ho_Chi_Minh",
        "singapore": "Asia/Singapore", "kuala lumpur": "Asia/Kuala_Lumpur", "manila": "Asia/Manila",
        "hong kong": "Asia/Hong_Kong", "hk": "Asia/Hong_Kong", "taipei": "Asia/Taipei",
        "beijing": "Asia/Shanghai", "shanghai": "Asia/Shanghai", "shenzhen": "Asia/Shanghai", "china": "Asia/Shanghai",
        "seoul": "Asia/Seoul", "korea": "Asia/Seoul", "tokyo": "Asia/Tokyo", "osaka": "Asia/Tokyo", "japan": "Asia/Tokyo",
        "perth": "Australia/Perth", "adelaide": "Australia/Adelaide", "brisbane": "Australia/Brisbane",
        "sydney": "Australia/Sydney", "melbourne": "Australia/Melbourne", "auckland": "Pacific/Auckland"
    ]

    private static let abbreviationOffsets: [String: Int] = [
        "utc": 0, "gmt": 0, "z": 0,
        "est": -5 * 3600, "edt": -4 * 3600,
        "cst": -6 * 3600, "cdt": -5 * 3600,
        "mst": -7 * 3600, "mdt": -6 * 3600,
        "pst": -8 * 3600, "pdt": -7 * 3600,
        "akst": -9 * 3600, "akdt": -8 * 3600,
        "hst": -10 * 3600,
        "ast": -4 * 3600, "adt": -3 * 3600,
        "brt": -3 * 3600, "art": -3 * 3600,
        "wet": 0, "west": 1 * 3600, "bst": 1 * 3600,
        "cet": 1 * 3600, "cest": 2 * 3600,
        "eet": 2 * 3600, "eest": 3 * 3600,
        "msk": 3 * 3600, "gst": 4 * 3600,
        "ist": 5 * 3600 + 1800,
        "ict": 7 * 3600,
        "sgt": 8 * 3600, "hkt": 8 * 3600, "awst": 8 * 3600,
        "jst": 9 * 3600, "kst": 9 * 3600,
        "aest": 10 * 3600, "aedt": 11 * 3600,
        "nzst": 12 * 3600, "nzdt": 13 * 3600
    ]

    private static let monthMap: [String: Int] = [
        "jan": 1, "january": 1,
        "feb": 2, "february": 2,
        "mar": 3, "march": 3,
        "apr": 4, "april": 4,
        "may": 5,
        "jun": 6, "june": 6,
        "jul": 7, "july": 7,
        "aug": 8, "august": 8,
        "sep": 9, "sept": 9, "september": 9,
        "oct": 10, "october": 10,
        "nov": 11, "november": 11,
        "dec": 12, "december": 12
    ]

    static func resolveTimeZone(_ raw: String) -> TimeZone? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()
        if let iana = cityToIANA[lower], let tz = TimeZone(identifier: iana) {
            return tz
        }
        if let offset = abbreviationOffsets[lower] {
            return TimeZone(secondsFromGMT: offset)
        }
        if let tz = parseUTCOffset(lower) {
            return tz
        }
        if let tz = TimeZone(identifier: trimmed) {
            return tz
        }
        // Try matching known IANA city suffix like "America/New_York" from "new york"
        let underscored = trimmed.replacingOccurrences(of: " ", with: "_")
        if let match = TimeZone.knownTimeZoneIdentifiers.first(where: {
            $0.lowercased().hasSuffix("/\(underscored.lowercased())")
        }) {
            return TimeZone(identifier: match)
        }
        return nil
    }

    static func evaluateLine(_ raw: String, config: ScratchpadCalcConfig) -> ScratchpadValue? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        // "time in London" / "time in Mexico City" / "now in Tokyo"
        for prefix in ["time in ", "current time in ", "now in "] {
            if lower.hasPrefix(prefix) {
                let place = String(trimmed.dropFirst(prefix.count)).trimmingCharacters(in: .whitespaces)
                if let tz = resolveTimeZone(place) {
                    return .date(config.now, timeZone: tz, showDate: false, showTime: true)
                }
            }
        }

        // "London time" / "PST time" / "Mexico City time"
        if lower.hasSuffix(" time") {
            let place = String(trimmed.dropLast(5)).trimmingCharacters(in: .whitespaces)
            if let tz = resolveTimeZone(place) {
                return .date(config.now, timeZone: tz, showDate: false, showTime: true)
            }
        }

        // Check conversion suffix: "<expr> in/to/as/-> <zone or time unit>"
        let (lhsRaw, targetRaw) = splitConversion(trimmed)

        // Direct timezone conversion: "3:30pm EST in CDMX", "14:00 UTC in Tokyo", "now in London"
        if let targetRaw, let targetTZ = resolveTimeZone(targetRaw) {
            if let parsed = parseDateOrTimeExpression(lhsRaw, config: config) {
                return .date(
                    parsed.date, timeZone: targetTZ, showDate: parsed.showDate, showTime: true)
            }
        }

        // Date difference: "Dec 25 2026 - today" [in weeks/hours/days/months/years]
        if let diff = evaluateDateDifference(lhsRaw, targetUnitRaw: targetRaw, config: config) {
            return diff
        }

        // Date +/- duration: "today + 3 weeks", "now + 2 days 5 hours", "Dec 25 2026 - 10 days"
        if let shifted = evaluateDateArithmetic(lhsRaw, targetZoneRaw: targetRaw, config: config) {
            return shifted
        }

        // Plain date/time literal: "now", "today", "tomorrow", "yesterday", "3:30pm EST"
        if targetRaw == nil, let parsed = parseDateOrTimeExpression(lhsRaw, config: config) {
            return .date(
                parsed.date, timeZone: parsed.timeZone, showDate: parsed.showDate, showTime: parsed.showTime)
        }

        // Convert plain date to unix timestamp: "now in unix" / "today in unix"
        if let targetRaw, ["unix", "timestamp", "epoch"].contains(targetRaw.lowercased()),
            let parsed = parseDateOrTimeExpression(lhsRaw, config: config)
        {
            return .scalar(parsed.date.timeIntervalSince1970.rounded())
        }

        return nil
    }

    private static func evaluateDateDifference(
        _ expr: String, targetUnitRaw: String?, config: ScratchpadCalcConfig
    ) -> ScratchpadValue? {
        // Find a top-level ` - ` separating two date expressions.
        let ranges = findSeparatorRanges(in: expr, separator: " - ")
        for range in ranges {
            let leftStr = String(expr[..<range.lowerBound]).trimmingCharacters(in: .whitespaces)
            let rightStr = String(expr[range.upperBound...]).trimmingCharacters(in: .whitespaces)
            guard let lhs = parseDateOrTimeExpression(leftStr, config: config),
                let rhs = parseDateOrTimeExpression(rightStr, config: config)
            else { continue }
            let seconds = lhs.date.timeIntervalSince(rhs.date)
            let targetUnit: ScratchpadUnit
            if let targetUnitRaw,
                let resolved = ScratchpadUnitCatalog.resolve(targetUnitRaw),
                resolved.category == .time
            {
                targetUnit = resolved
            } else {
                targetUnit = ScratchpadUnitCatalog.byID["d"]!
            }
            return .quantity(seconds / targetUnit.toBase, unit: targetUnit)
        }
        return nil
    }

    private static func evaluateDateArithmetic(
        _ expr: String, targetZoneRaw: String?, config: ScratchpadCalcConfig
    ) -> ScratchpadValue? {
        guard let splitIndex = findFirstDateOperator(in: expr) else { return nil }
        let baseStr = String(expr[..<splitIndex]).trimmingCharacters(in: .whitespaces)
        guard let base = parseDateOrTimeExpression(baseStr, config: config) else { return nil }
        let rest = String(expr[splitIndex...]).trimmingCharacters(in: .whitespaces)
        guard let components = parseDurationClause(rest) else { return nil }

        var cal = config.calendar
        cal.timeZone = base.timeZone
        var date = base.date
        var showsTime = base.showTime
        for (sign, amount, unitID) in components {
            let signed = sign * amount
            guard signed.isFinite else { return nil }
            switch unitID {
            case "yr":
                guard let delta = ScratchpadIntConversion.exactInt(signed), abs(delta) <= 100_000,
                    let next = cal.date(byAdding: .year, value: delta, to: date)
                else { return nil }
                date = next
            case "mo":
                guard let delta = ScratchpadIntConversion.exactInt(signed), abs(delta) <= 1_200_000,
                    let next = cal.date(byAdding: .month, value: delta, to: date)
                else { return nil }
                date = next
            case "wk":
                guard let delta = ScratchpadIntConversion.exactInt(signed * 7), abs(delta) <= 36_500_000,
                    let next = cal.date(byAdding: .day, value: delta, to: date)
                else { return nil }
                date = next
            case "d":
                guard let delta = ScratchpadIntConversion.exactInt(signed), abs(delta) <= 36_500_000,
                    let next = cal.date(byAdding: .day, value: delta, to: date)
                else { return nil }
                date = next
            case "h":
                let delta = signed * 3_600
                guard delta.isFinite, abs(delta) <= 3.15e12 else { return nil }
                date = date.addingTimeInterval(delta)
                showsTime = true
            case "min":
                let delta = signed * 60
                guard delta.isFinite, abs(delta) <= 3.15e12 else { return nil }
                date = date.addingTimeInterval(delta)
                showsTime = true
            case "s":
                guard abs(signed) <= 3.15e12 else { return nil }
                date = date.addingTimeInterval(signed)
                showsTime = true
            case "ms":
                let delta = signed * 0.001
                guard delta.isFinite, abs(delta) <= 3.15e12 else { return nil }
                date = date.addingTimeInterval(delta)
                showsTime = true
            default:
                return nil
            }
        }
        let tz = targetZoneRaw.flatMap(resolveTimeZone) ?? base.timeZone
        return .date(date, timeZone: tz, showDate: base.showDate, showTime: showsTime)
    }

    static func parseDateOrTimeExpression(
        _ raw: String, config: ScratchpadCalcConfig
    ) -> ParsedDateTime? {
        let trimmed = raw.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        let lower = trimmed.lowercased()

        var cal = config.calendar
        cal.timeZone = config.timeZone

        switch lower {
        case "now":
            return ParsedDateTime(date: config.now, timeZone: config.timeZone, showDate: true, showTime: true)
        case "today":
            let start = cal.startOfDay(for: config.now)
            return ParsedDateTime(date: start, timeZone: config.timeZone, showDate: true, showTime: false)
        case "tomorrow":
            let start = cal.startOfDay(for: config.now)
            let next = cal.date(byAdding: .day, value: 1, to: start) ?? start.addingTimeInterval(86_400)
            return ParsedDateTime(date: next, timeZone: config.timeZone, showDate: true, showTime: false)
        case "yesterday":
            let start = cal.startOfDay(for: config.now)
            let prev = cal.date(byAdding: .day, value: -1, to: start) ?? start.addingTimeInterval(-86_400)
            return ParsedDateTime(date: prev, timeZone: config.timeZone, showDate: true, showTime: false)
        default:
            break
        }

        // Time-only with optional timezone: "3:30pm EST", "14:00 UTC", "9am London", "3:30 pm"
        if let parsedTime = parseTimeOfDay(trimmed, config: config) {
            return parsedTime
        }

        // ISO date: YYYY-MM-DD
        if let isoDate = parseISODate(trimmed, calendar: cal, timeZone: config.timeZone) {
            return ParsedDateTime(date: isoDate, timeZone: config.timeZone, showDate: true, showTime: false)
        }

        // Natural date: "Dec 25 2026", "Dec 25, 2026", "25 Dec 2026", "May 5"
        if let natDate = parseNamedDate(trimmed, config: config, calendar: cal) {
            return ParsedDateTime(date: natDate, timeZone: config.timeZone, showDate: true, showTime: false)
        }

        return nil
    }

    private static func parseTimeOfDay(
        _ text: String, config: ScratchpadCalcConfig
    ) -> ParsedDateTime? {
        // Fast-path: time literals always contain `:` or `am`/`pm`.
        let lowerText = text.lowercased()
        guard lowerText.contains(":") || lowerText.contains("am") || lowerText.contains("pm") else {
            return nil
        }
        guard let match = timeOfDayRegex?.firstMatch(
            in: text, range: NSRange(text.startIndex..<text.endIndex, in: text))
        else { return nil }

        func group(_ idx: Int) -> String? {
            let r = match.range(at: idx)
            guard r.location != NSNotFound, let swiftRange = Range(r, in: text) else { return nil }
            return String(text[swiftRange])
        }

        guard let hourStr = group(1), var hour = Int(hourStr) else { return nil }
        let minuteStr = group(2)
        let secondStr = group(3)
        let meridiem = group(4)?.lowercased()
        let zoneStr = group(5)?.trimmingCharacters(in: .whitespaces)

        // Require at least `:MM` or `am`/`pm` so bare numbers like "14" don't become times.
        guard minuteStr != nil || meridiem != nil else { return nil }
        let minute = minuteStr.flatMap(Int.init) ?? 0
        let second = secondStr.flatMap(Int.init) ?? 0
        guard (0...59).contains(minute), (0...59).contains(second) else { return nil }

        if let meridiem {
            guard (1...12).contains(hour) else { return nil }
            if meridiem == "pm", hour < 12 { hour += 12 }
            if meridiem == "am", hour == 12 { hour = 0 }
        } else {
            guard (0...23).contains(hour) else { return nil }
        }

        let sourceTZ: TimeZone
        if let zoneStr, !zoneStr.isEmpty {
            guard let tz = resolveTimeZone(zoneStr) else { return nil }
            sourceTZ = tz
        } else {
            sourceTZ = config.timeZone
        }

        var cal = config.calendar
        cal.timeZone = sourceTZ
        var comps = cal.dateComponents([.year, .month, .day], from: config.now)
        comps.hour = hour
        comps.minute = minute
        comps.second = second
        guard let date = cal.date(from: comps) else { return nil }
        return ParsedDateTime(date: date, timeZone: sourceTZ, showDate: false, showTime: true)
    }

    private static let timeOfDayRegex = try? NSRegularExpression(
        pattern: #"^(\d{1,2})(?::(\d{2}))?(?::(\d{2}))?\s*(am|pm)?(?:\s+(.+))?$"#,
        options: .caseInsensitive)

    private static let isoDateRegex = try? NSRegularExpression(
        pattern: #"^(\d{4})-(\d{1,2})-(\d{1,2})$"#)

    private static func parseISODate(_ text: String, calendar: Calendar, timeZone: TimeZone) -> Date? {
        guard text.count >= 8, text.count <= 10, text.contains("-") else { return nil }
        let nsRange = NSRange(text.startIndex..<text.endIndex, in: text)
        guard let match = isoDateRegex?.firstMatch(in: text, range: nsRange) else { return nil }
        guard let yRange = Range(match.range(at: 1), in: text),
            let mRange = Range(match.range(at: 2), in: text),
            let dRange = Range(match.range(at: 3), in: text),
            let year = Int(text[yRange]),
            let month = Int(text[mRange]),
            let day = Int(text[dRange]),
            (1...12).contains(month), (1...31).contains(day)
        else { return nil }
        var comps = DateComponents()
        comps.timeZone = timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        return calendar.date(from: comps)
    }

    private static func parseNamedDate(
        _ text: String, config: ScratchpadCalcConfig, calendar: Calendar
    ) -> Date? {
        let cleaned = text.replacingOccurrences(of: ",", with: " ")
        let parts = cleaned.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard parts.count == 2 || parts.count == 3 else { return nil }
        let defaultYear = calendar.component(.year, from: config.now)

        var month: Int?
        var day: Int?
        var year: Int = defaultYear

        if let m = monthMap[parts[0].lowercased()], let d = Int(parts[1]), (1...31).contains(d) {
            month = m
            day = d
            if parts.count == 3 {
                guard let y = Int(parts[2]), y >= 1000, y <= 9999 else { return nil }
                year = y
            }
        } else if let d = Int(parts[0]), (1...31).contains(d), let m = monthMap[parts[1].lowercased()] {
            month = m
            day = d
            if parts.count == 3 {
                guard let y = Int(parts[2]), y >= 1000, y <= 9999 else { return nil }
                year = y
            }
        } else {
            return nil
        }

        var comps = DateComponents()
        comps.timeZone = config.timeZone
        comps.year = year
        comps.month = month
        comps.day = day
        return calendar.date(from: comps)
    }

    private static func parseDurationClause(_ clause: String) -> [(sign: Double, amount: Double, unitID: String)]? {
        let tokens = clause.split(whereSeparator: { $0.isWhitespace }).map(String.init)
        guard !tokens.isEmpty else { return nil }
        var index = 0
        var currentSign: Double = 1
        var results: [(Double, Double, String)] = []

        while index < tokens.count {
            let tok = tokens[index]
            let lower = tok.lowercased()
            if tok == "+" || lower == "plus" {
                currentSign = 1
                index += 1
                continue
            }
            if tok == "-" || lower == "minus" {
                currentSign = -1
                index += 1
                continue
            }
            if lower == "and" || tok == "," {
                index += 1
                continue
            }
            var numVal: Double?
            var unitStr: String?
            if let direct = Double(tok) {
                numVal = direct
                if index + 1 < tokens.count {
                    unitStr = tokens[index + 1]
                    index += 2
                } else {
                    return nil
                }
            } else {
                // Split compact form like "3w" or "2days" or "+3d"
                var work = tok
                if work.hasPrefix("+") {
                    currentSign = 1
                    work.removeFirst()
                } else if work.hasPrefix("-") {
                    currentSign = -1
                    work.removeFirst()
                }
                let splitIdx = work.firstIndex(where: { !($0.isNumber || $0 == ".") })
                if let splitIdx, let v = Double(work[..<splitIdx]) {
                    numVal = v
                    unitStr = String(work[splitIdx...])
                    index += 1
                } else {
                    return nil
                }
            }
            guard let amount = numVal, let uStr = unitStr,
                let unit = ScratchpadUnitCatalog.resolve(uStr),
                unit.category == .time
            else { return nil }
            results.append((currentSign, amount, unit.id))
        }
        return results.isEmpty ? nil : results
    }

    private static func splitConversion(_ text: String) -> (String, String?) {
        let connectors = [" -> ", " to ", " in ", " as "]
        var bestRange: Range<String.Index>?
        let lower = text.lowercased()
        for conn in connectors {
            if let range = lower.range(of: conn, options: .backwards) {
                if bestRange == nil || range.lowerBound > bestRange!.lowerBound {
                    bestRange = range
                }
            }
        }
        guard let bestRange else { return (text, nil) }
        let lhs = String(text[..<bestRange.lowerBound]).trimmingCharacters(in: .whitespaces)
        let rhs = String(text[bestRange.upperBound...]).trimmingCharacters(in: .whitespaces)
        guard !lhs.isEmpty, !rhs.isEmpty else { return (text, nil) }
        return (lhs, rhs)
    }

    private static func findFirstDateOperator(in text: String) -> String.Index? {
        for sep in [" + ", " - ", " plus ", " minus "] {
            if let range = text.range(of: sep, options: .caseInsensitive) {
                return range.lowerBound
            }
        }
        return nil
    }

    private static func findSeparatorRanges(in text: String, separator: String) -> [Range<String.Index>] {
        var result: [Range<String.Index>] = []
        var searchStart = text.startIndex
        while searchStart < text.endIndex,
            let range = text.range(of: separator, range: searchStart..<text.endIndex)
        {
            result.append(range)
            searchStart = range.upperBound
        }
        return result
    }

    private static func parseUTCOffset(_ lower: String) -> TimeZone? {
        let prefix: String
        if lower.hasPrefix("utc") {
            prefix = "utc"
        } else if lower.hasPrefix("gmt") {
            prefix = "gmt"
        } else {
            return nil
        }
        let rest = String(lower.dropFirst(prefix.count))
        guard rest.hasPrefix("+") || rest.hasPrefix("-") else { return nil }
        let sign = rest.hasPrefix("-") ? -1 : 1
        let body = String(rest.dropFirst())
        let parts = body.split(separator: ":")
        guard let hours = Int(parts[0]), (0...14).contains(hours) else { return nil }
        let mins = parts.count > 1 ? (Int(parts[1]) ?? 0) : 0
        guard (0...59).contains(mins) else { return nil }
        return TimeZone(secondsFromGMT: sign * (hours * 3600 + mins * 60))
    }
}
