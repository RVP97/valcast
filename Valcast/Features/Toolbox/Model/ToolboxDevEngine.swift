import CryptoKit
import Foundation

/// Pure offline Dev, Text, PDF-range, and Batch-Rename logic with zero UI imports.
enum ToolboxDevEngine {
    // MARK: - JSON & CSV

    static func formatJSON(_ input: String, pretty: Bool) throws -> String {
        guard let data = input.data(using: .utf8) else { throw ToolboxError.invalidInput }
        let object = try JSONSerialization.jsonObject(with: data, options: [.fragmentsAllowed])
        var options: JSONSerialization.WritingOptions = [.sortedKeys, .fragmentsAllowed]
        if pretty { options.insert(.prettyPrinted) }
        let out = try JSONSerialization.data(withJSONObject: object, options: options)
        return String(decoding: out, as: UTF8.self)
    }

    static func csvToJSON(_ csv: String) throws -> String {
        let rows = parseCSVRows(csv).filter { !$0.isEmpty }
        guard rows.count >= 2 else { throw ToolboxError.invalidInput }
        let headers = rows[0]
        var objects: [[String: String]] = []
        for row in rows.dropFirst() {
            var dict: [String: String] = [:]
            for (index, key) in headers.enumerated() {
                dict[key] = index < row.count ? row[index] : ""
            }
            objects.append(dict)
        }
        let data = try JSONSerialization.data(
            withJSONObject: objects, options: [.prettyPrinted, .sortedKeys])
        return String(decoding: data, as: UTF8.self)
    }

    private static func parseCSVRows(_ text: String) -> [[String]] {
        var rows: [[String]] = []
        var row: [String] = []
        var field = ""
        var inQuotes = false
        let chars = Array(text)
        var i = 0
        while i < chars.count {
            let c = chars[i]
            if inQuotes {
                if c == "\"" {
                    if i + 1 < chars.count, chars[i + 1] == "\"" {
                        field.append("\"")
                        i += 1
                    } else {
                        inQuotes = false
                    }
                } else {
                    field.append(c)
                }
            } else {
                if c == "\"" {
                    inQuotes = true
                } else if c == "," {
                    row.append(field.trimmingCharacters(in: .whitespaces))
                    field = ""
                } else if c == "\n" || c == "\r" {
                    if c == "\r", i + 1 < chars.count, chars[i + 1] == "\n" { i += 1 }
                    row.append(field.trimmingCharacters(in: .whitespaces))
                    if !(row.count == 1 && row[0].isEmpty) { rows.append(row) }
                    row = []
                    field = ""
                } else {
                    field.append(c)
                }
            }
            i += 1
        }
        if !field.isEmpty || !row.isEmpty {
            row.append(field.trimmingCharacters(in: .whitespaces))
            rows.append(row)
        }
        return rows
    }

    // MARK: - JWT Decoder

    struct DecodedJWT: Equatable, Sendable {
        let headerJSON: String
        let payloadJSON: String
        let signature: String
        let expiresAt: Date?
    }

    static func decodeJWT(_ token: String) throws -> DecodedJWT {
        let parts = token.trimmingCharacters(in: .whitespacesAndNewlines).split(separator: ".")
        guard parts.count >= 2 else { throw ToolboxError.invalidInput }
        guard let headerData = base64URLDecode(String(parts[0])),
            let payloadData = base64URLDecode(String(parts[1]))
        else { throw ToolboxError.invalidInput }

        let headerJSON = (try? formatJSON(String(decoding: headerData, as: UTF8.self), pretty: true))
            ?? String(decoding: headerData, as: UTF8.self)
        let payloadJSON = (try? formatJSON(String(decoding: payloadData, as: UTF8.self), pretty: true))
            ?? String(decoding: payloadData, as: UTF8.self)

        var expiresAt: Date?
        if let dict = (try? JSONSerialization.jsonObject(with: payloadData)) as? [String: Any],
            let exp = dict["exp"] as? TimeInterval
        {
            expiresAt = Date(timeIntervalSince1970: exp)
        }
        let sig = parts.count >= 3 ? String(parts[2]) : ""
        return DecodedJWT(headerJSON: headerJSON, payloadJSON: payloadJSON, signature: sig, expiresAt: expiresAt)
    }

    static func base64URLDecode(_ input: String) -> Data? {
        var str = input.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        let remainder = str.count % 4
        if remainder > 0 { str += String(repeating: "=", count: 4 - remainder) }
        return Data(base64Encoded: str)
    }

    // MARK: - Base64 & URL

    static func encodeBase64(_ text: String) -> String {
        Data(text.utf8).base64EncodedString()
    }

    static func decodeBase64(_ text: String) -> String? {
        let cleaned = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let data = Data(base64Encoded: cleaned) ?? base64URLDecode(cleaned) else { return nil }
        return String(data: data, encoding: .utf8)
    }

    static func encodeURL(_ text: String) -> String {
        text.addingPercentEncoding(withAllowedCharacters: .urlQueryAllowed) ?? text
    }

    static func decodeURL(_ text: String) -> String {
        text.removingPercentEncoding ?? text
    }

    // MARK: - Hashes

    struct HashDigestSet: Equatable, Sendable {
        let md5: String
        let sha1: String
        let sha256: String
        let sha512: String
    }

    static func hashes(for data: Data) -> HashDigestSet {
        HashDigestSet(
            md5: hex(Insecure.MD5.hash(data: data)),
            sha1: hex(Insecure.SHA1.hash(data: data)),
            sha256: hex(SHA256.hash(data: data)),
            sha512: hex(SHA512.hash(data: data))
        )
    }

    private static func hex<D: Digest>(_ digest: D) -> String {
        digest.map { String(format: "%02x", $0) }.joined()
    }

    // MARK: - Secure Password Generator

    static func generatePassword(
        length: Int, uppercase: Bool, lowercase: Bool, digits: Bool, symbols: Bool
    ) -> String {
        var pool = ""
        if uppercase { pool += "ABCDEFGHJKLMNPQRSTUVWXYZ" }
        if lowercase { pool += "abcdefghijkmnopqrstuvwxyz" }
        if digits { pool += "23456789" }
        if symbols { pool += "!@#$%^&*-_=+?" }
        if pool.isEmpty { pool = "abcdefghijkmnopqrstuvwxyz23456789" }
        let chars = Array(pool)
        let clamped = max(6, min(length, 128))
        var result = ""
        result.reserveCapacity(clamped)
        for _ in 0..<clamped {
            var byte: UInt32 = 0
            _ = SecRandomCopyBytes(kSecRandomDefault, MemoryLayout<UInt32>.size, &byte)
            result.append(chars[Int(byte) % chars.count])
        }
        return result
    }

    // MARK: - Timestamps

    static func parseTimestamp(_ input: String) -> Date? {
        let trimmed = input.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return nil }
        if let raw = Double(trimmed) {
            // Auto-detect milliseconds (>= 1e11) vs seconds.
            let seconds = abs(raw) >= 100_000_000_000 ? raw / 1000.0 : raw
            return Date(timeIntervalSince1970: seconds)
        }
        let iso = ISO8601DateFormatter()
        iso.formatOptions = [.withInternetDateTime, .withFractionalSeconds]
        if let d = iso.date(from: trimmed) { return d }
        iso.formatOptions = [.withInternetDateTime]
        return iso.date(from: trimmed)
    }

    // MARK: - Regex Tester

    struct RegexMatchItem: Identifiable, Equatable, Sendable {
        let id: Int
        let range: NSRange
        let fullMatch: String
        let groups: [String]
    }

    static func evaluateRegex(pattern: String, in text: String, caseInsensitive: Bool) throws -> [RegexMatchItem] {
        guard !pattern.isEmpty else { return [] }
        let opts: NSRegularExpression.Options = caseInsensitive ? [.caseInsensitive] : []
        let regex = try NSRegularExpression(pattern: pattern, options: opts)
        let ns = text as NSString
        let matches = regex.matches(in: text, range: NSRange(location: 0, length: ns.length))
        return matches.enumerated().map { idx, m in
            var groups: [String] = []
            for g in 1..<m.numberOfRanges {
                let r = m.range(at: g)
                groups.append(r.location != NSNotFound ? ns.substring(with: r) : "")
            }
            return RegexMatchItem(
                id: idx, range: m.range, fullMatch: ns.substring(with: m.range), groups: groups)
        }
    }

    // MARK: - Text Case, Counts & URL Tracking Stripper

    enum TextCaseStyle: String, CaseIterable, Identifiable, Sendable {
        case camel, pascal, snake, kebab, upper, lower, title

        var id: String { rawValue }
        var label: String {
            switch self {
            case .camel: "camelCase"
            case .pascal: "PascalCase"
            case .snake: "snake_case"
            case .kebab: "kebab-case"
            case .upper: "UPPERCASE"
            case .lower: "lowercase"
            case .title: "Title Case"
            }
        }
    }

    static func convertCase(_ text: String, to style: TextCaseStyle) -> String {
        switch style {
        case .upper: return text.uppercased()
        case .lower: return text.lowercased()
        case .title: return text.capitalized
        case .camel, .pascal, .snake, .kebab:
            let words = splitIdentifierWords(text)
            switch style {
            case .snake: return words.map { $0.lowercased() }.joined(separator: "_")
            case .kebab: return words.map { $0.lowercased() }.joined(separator: "-")
            case .pascal: return words.map { $0.capitalized }.joined()
            case .camel:
                guard let first = words.first else { return "" }
                return first.lowercased() + words.dropFirst().map { $0.capitalized }.joined()
            default: return text
            }
        }
    }

    private static func splitIdentifierWords(_ text: String) -> [String] {
        var spaced = ""
        var prevLower = false
        for ch in text {
            if ch.isUppercase && prevLower { spaced.append(" ") }
            if ch == "_" || ch == "-" || ch == "." || ch == "/" {
                spaced.append(" ")
                prevLower = false
            } else {
                spaced.append(ch)
                prevLower = ch.isLowercase || ch.isNumber
            }
        }
        return spaced.split(whereSeparator: \.isWhitespace).map(String.init)
    }

    struct TextStats: Equatable, Sendable {
        let characters: Int
        let words: Int
        let lines: Int
        let bytes: Int
    }

    static func textStats(_ text: String) -> TextStats {
        let words = text.split { $0.isWhitespace || $0.isNewline }.count
        let lines = text.isEmpty ? 0 : text.components(separatedBy: .newlines).count
        return TextStats(characters: text.count, words: words, lines: lines, bytes: text.utf8.count)
    }

    private static let trackingParams: Set<String> = [
        "utm_source", "utm_medium", "utm_campaign", "utm_term", "utm_content", "utm_id",
        "fbclid", "gclid", "dclid", "msclkid", "igshid", "mc_cid", "mc_eid",
        "ref_src", "ref_url", "s", "si", "feature", "spm", "yclid", "_hsenc", "_hsmi"
    ]

    static func stripTrackingParams(from rawURL: String) -> String {
        let trimmed = rawURL.trimmingCharacters(in: .whitespacesAndNewlines)
        guard var components = URLComponents(string: trimmed), let items = components.queryItems else {
            return trimmed
        }
        let filtered = items.filter { item in
            let lower = item.name.lowercased()
            return !trackingParams.contains(lower) && !lower.hasPrefix("utm_")
        }
        components.queryItems = filtered.isEmpty ? nil : filtered
        return components.string ?? trimmed
    }

    // MARK: - Wi-Fi QR Payload

    static func wifiQRPayload(ssid: String, password: String, encryption: String = "WPA") -> String {
        func escape(_ s: String) -> String {
            s.replacingOccurrences(of: "\\", with: "\\\\")
                .replacingOccurrences(of: ";", with: "\\;")
                .replacingOccurrences(of: ",", with: "\\,")
                .replacingOccurrences(of: ":", with: "\\:")
        }
        let enc = password.isEmpty ? "nopass" : encryption
        return "WIFI:T:\(enc);S:\(escape(ssid));P:\(escape(password));;"
    }

    // MARK: - PDF Page Ranges

    /// Parses 1-based page ranges like "1-3, 5, 8-10" into sorted 0-based indices clamped to `pageCount`.
    static func parsePageRanges(_ spec: String, pageCount: Int) -> [Int] {
        guard pageCount > 0 else { return [] }
        var indices: [Int] = []
        var seen = Set<Int>()
        for token in spec.split(separator: ",") {
            let trimmed = token.trimmingCharacters(in: .whitespaces)
            if trimmed.contains("-") {
                let bounds = trimmed.split(separator: "-", maxSplits: 1)
                if bounds.count == 2,
                    let start = Int(bounds[0].trimmingCharacters(in: .whitespaces)),
                    let end = Int(bounds[1].trimmingCharacters(in: .whitespaces))
                {
                    let lo = max(1, min(start, end))
                    let hi = min(pageCount, max(start, end))
                    if lo <= hi {
                        for page in lo...hi where seen.insert(page - 1).inserted {
                            indices.append(page - 1)
                        }
                    }
                }
            } else if let single = Int(trimmed), single >= 1, single <= pageCount {
                if seen.insert(single - 1).inserted {
                    indices.append(single - 1)
                }
            }
        }
        return indices
    }

    // MARK: - Batch Rename Engine

    struct BatchRenameConfig: Equatable, Sendable {
        var findText = ""
        var replaceText = ""
        var useRegex = false
        var prefix = ""
        var suffix = ""
        var addNumbering = false
        var startNumber = 1
        var padWidth = 2
        var caseChange: BatchRenameCase = .unchanged
    }

    enum BatchRenameCase: String, CaseIterable, Identifiable, Sendable {
        case unchanged, lower, upper, title, kebab, snake
        var id: String { rawValue }
        var label: String {
            switch self {
            case .unchanged: String(localized: "Keep Original")
            case .lower: String(localized: "lowercase")
            case .upper: String(localized: "UPPERCASE")
            case .title: String(localized: "Title Case")
            case .kebab: "kebab-case"
            case .snake: "snake_case"
            }
        }
    }

    struct BatchRenamePlanItem: Identifiable, Equatable, Sendable {
        let id: URL
        let originalURL: URL
        let originalName: String
        let proposedName: String
        let proposedURL: URL
        var hasChange: Bool { originalName != proposedName }
    }

    static func previewBatchRename(urls: [URL], config: BatchRenameConfig) -> [BatchRenamePlanItem] {
        urls.enumerated().map { idx, url in
            let ext = url.pathExtension
            var stem = ext.isEmpty ? url.lastPathComponent : url.deletingPathExtension().lastPathComponent

            if !config.findText.isEmpty {
                if config.useRegex, let regex = try? NSRegularExpression(pattern: config.findText) {
                    let range = NSRange(location: 0, length: (stem as NSString).length)
                    stem = regex.stringByReplacingMatches(
                        in: stem, range: range, withTemplate: config.replaceText)
                } else {
                    stem = stem.replacingOccurrences(of: config.findText, with: config.replaceText)
                }
            }

            switch config.caseChange {
            case .unchanged: break
            case .lower: stem = stem.lowercased()
            case .upper: stem = stem.uppercased()
            case .title: stem = stem.capitalized
            case .kebab: stem = convertCase(stem, to: .kebab)
            case .snake: stem = convertCase(stem, to: .snake)
            }

            stem = config.prefix + stem + config.suffix
            if config.addNumbering {
                let num = config.startNumber + idx
                let formatted = String(format: "%0\(max(1, config.padWidth))d", num)
                stem = "\(stem)-\(formatted)"
            }
            if stem.isEmpty { stem = url.deletingPathExtension().lastPathComponent }

            let finalName = ext.isEmpty ? stem : "\(stem).\(ext)"
            let proposedURL = url.deletingLastPathComponent().appendingPathComponent(finalName)
            return BatchRenamePlanItem(
                id: url,
                originalURL: url,
                originalName: url.lastPathComponent,
                proposedName: finalName,
                proposedURL: proposedURL)
        }
    }

    // MARK: - NetworkQuality JSON Parser

    struct NetworkSpeedResult: Identifiable, Equatable, Sendable {
        let id: UUID
        let timestamp: Date
        let downloadMbps: Double
        let uploadMbps: Double
        let responsivenessRPM: Int
        let interfaceName: String

        init(
            id: UUID = UUID(),
            timestamp: Date = .now,
            downloadMbps: Double,
            uploadMbps: Double,
            responsivenessRPM: Int,
            interfaceName: String
        ) {
            self.id = id
            self.timestamp = timestamp
            self.downloadMbps = downloadMbps
            self.uploadMbps = uploadMbps
            self.responsivenessRPM = responsivenessRPM
            self.interfaceName = interfaceName
        }
    }

    static func parseNetworkQualityJSON(_ data: Data, now: Date = .now) -> NetworkSpeedResult? {
        guard let json = (try? JSONSerialization.jsonObject(with: data)) as? [String: Any] else {
            return nil
        }
        let dlBps = (json["dl_throughput"] as? Double) ?? 0
        let ulBps = (json["ul_throughput"] as? Double) ?? 0
        let rpm = (json["responsiveness"] as? Double)
            ?? (json["dl_responsiveness"] as? Double)
            ?? 0
        let iface = (json["interface_name"] as? String) ?? "en0"
        return NetworkSpeedResult(
            timestamp: now,
            downloadMbps: dlBps / 1_000_000.0,
            uploadMbps: ulBps / 1_000_000.0,
            responsivenessRPM: Int(round(rpm)),
            interfaceName: iface)
    }
}

enum ToolboxError: LocalizedError, Sendable {
    case invalidInput
    case processingFailed(String)

    var errorDescription: String? {
        switch self {
        case .invalidInput: String(localized: "Invalid input")
        case .processingFailed(let msg): msg
        }
    }
}
