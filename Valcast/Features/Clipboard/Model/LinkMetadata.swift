import Foundation

/// What a page says about itself in its `<head>`; every field is optional.
struct LinkMetadata: Codable, Equatable, Sendable {
    var title: String?
    var siteName: String?
    var iconURL: URL?
    var imageURL: URL?
}

/// One cached answer for a link, success or failure, so a dead page is not asked again at once.
struct LinkPreviewRecord: Codable, Equatable, Sendable {
    /// Stored so a hash collision on the file name can never show another link's preview.
    let url: URL
    let fetchedAt: Date
    var metadata: LinkMetadata?
    var hasIcon: Bool
    /// Nil until the preview pane first asks for the page's image.
    var hasImage: Bool?

    static let freshFor: TimeInterval = 7 * 24 * 3600
    static let failureRetry: TimeInterval = 24 * 3600

    /// A clock behind `fetchedAt` reads as stale, so a future stamp cannot pin a record forever.
    func isFresh(now: Date) -> Bool {
        let age = now.timeIntervalSince(fetchedAt)
        let lifetime = metadata == nil && !hasIcon ? Self.failureRetry : Self.freshFor
        return age >= 0 && age < lifetime
    }
}

/// Which copied links may be fetched at all, and how much of them.
enum LinkPreviewTarget {
    private static let localSuffixes = [".local", ".localhost", ".internal", ".lan", ".home.arpa"]

    /// A query naming one of these may be a one-time link that a fetch would spend.
    private static let credentialParameters: Set<String> = [
        "token", "access_token", "id_token", "refresh_token", "code", "key", "apikey", "api_key",
        "auth", "authorization", "sig", "signature", "password", "pass", "pwd", "secret", "session",
        "sessionid", "sid", "otp", "magic", "reset", "invite", "ticket", "nonce", "state", "jwt"
    ]

    /// The page a link entry's text points at, or nil when it must never leave this Mac.
    static func url(for text: String) -> URL? {
        let token = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !token.isEmpty, !token.contains(where: \.isWhitespace) else { return nil }
        let spelled = token.contains("://") ? token : "https://" + token
        guard var components = URLComponents(string: spelled) else { return nil }
        components.fragment = nil
        guard let url = components.url, isFetchable(url) else { return nil }
        return url
    }

    /// Public web hosts on default ports only: an intranet or a dev server is nobody's business.
    static func isFetchable(_ url: URL) -> Bool {
        guard let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http",
            url.user == nil, url.password == nil,
            let host = url.host(percentEncoded: false)?.lowercased(), !host.isEmpty
        else { return false }
        if let port = url.port, port != 80, port != 443 { return false }
        if host.contains(":") || host == "localhost" { return false }
        guard host.contains("."), !localSuffixes.contains(where: host.hasSuffix) else { return false }
        // No TLD is numeric, so this is an address: plain dotted decimal only, never octal or hex.
        if host.split(separator: ".").last?.first?.isNumber == true {
            return ipv4Octets(host).map(isPublic) ?? false
        }
        return true
    }

    /// What a host resolved to: 4 bytes for IPv4, 16 for IPv6.
    static func isPublicAddress(_ bytes: [UInt8]) -> Bool {
        switch bytes.count {
        case 4:
            return isPublic(bytes.map(Int.init))
        case 16:
            if bytes[0..<10].allSatisfy({ $0 == 0 }), bytes[10] == 0xff, bytes[11] == 0xff {
                return isPublic(bytes[12...].map(Int.init))
            }
            if bytes[0..<15].allSatisfy({ $0 == 0 }) { return false }
            if bytes[0] & 0xfe == 0xfc || bytes[0] == 0xff { return false }
            if bytes[0] == 0xfe, bytes[1] & 0xc0 == 0x80 { return false }
            return true
        default:
            return false
        }
    }

    /// False when the query may carry a credential; then only the site's icon is fetched.
    static func pageIsSafeToFetch(_ url: URL) -> Bool {
        guard let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems else {
            return true
        }
        return !items.contains { credentialParameters.contains($0.name.lowercased()) }
    }

    /// The site's root, fetched in place of a page that is not safe to fetch.
    static func origin(of url: URL) -> URL? {
        guard var components = URLComponents(url: url, resolvingAgainstBaseURL: false) else {
            return nil
        }
        components.path = "/"
        components.query = nil
        components.fragment = nil
        return components.url
    }

    /// FNV-1a over the URL, as a file name; the record keeps the URL to catch a collision.
    static func cacheKey(for url: URL) -> String { fnv(url.absoluteString) }

    /// One name per site, so every link on it shares one favicon; prefixed to never meet a link's.
    static func iconKey(for url: URL) -> String? {
        guard let scheme = url.scheme?.lowercased(), var host = url.host(percentEncoded: false)?.lowercased()
        else { return nil }
        if host.hasSuffix(".") { host.removeLast() }
        return host.isEmpty ? nil : "site-" + fnv(scheme + "://" + host)
    }

    private static func fnv(_ text: String) -> String {
        var hash: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in text.utf8 {
            hash ^= UInt64(byte)
            hash &*= 0x0000_0100_0000_01B3
        }
        return String(hash, radix: 16)
    }

    private static func ipv4Octets(_ host: String) -> [Int]? {
        let parts = host.split(separator: ".", omittingEmptySubsequences: false)
        guard parts.count == 4 else { return nil }
        guard parts.allSatisfy({ $0 == "0" || ($0.first != "0" && $0.allSatisfy { $0.isASCII && $0.isNumber }) })
        else { return nil }
        let octets = parts.compactMap { Int($0) }
        guard octets.count == 4, octets.allSatisfy({ (0...255).contains($0) }) else { return nil }
        return octets
    }

    private static func isPublic(_ octets: [Int]) -> Bool {
        switch (octets[0], octets[1]) {
        case (0, _), (10, _), (127, _), (169, 254), (192, 168): false
        case (172, 16...31), (100, 64...127), (198, 18...19): false
        case (224..., _): false
        default: true
        }
    }
}

/// Which cache entries to delete: anything past its age, then the oldest until the folder fits.
enum LinkPreviewEviction {
    struct File: Sendable {
        let name: String
        let modified: Date
        let bytes: Int
    }

    static let maxAge: TimeInterval = 30 * 24 * 3600
    static let maxBytes = 24 * 1024 * 1024

    /// Entries are evicted whole: a record, its icon and its image share the stem before the dot.
    static func victims(
        _ files: [File], now: Date, maxAge: TimeInterval = maxAge, maxBytes: Int = maxBytes
    ) -> Set<String> {
        var entries: [String: (modified: Date, bytes: Int)] = [:]
        for file in files {
            let stem = String(file.name.prefix { $0 != "." })
            let current = entries[stem] ?? (.distantPast, 0)
            entries[stem] = (max(current.modified, file.modified), current.bytes + file.bytes)
        }
        var victims: Set<String> = []
        var total = 0
        for (stem, entry) in entries {
            if now.timeIntervalSince(entry.modified) > maxAge {
                victims.insert(stem)
            } else {
                total += entry.bytes
            }
        }
        let survivors = entries.filter { !victims.contains($0.key) }
            .sorted { $0.value.modified < $1.value.modified }
        for (stem, entry) in survivors where total > maxBytes {
            victims.insert(stem)
            total -= entry.bytes
        }
        return victims
    }
}

/// Reads a page's head with a small hand scanner: no WebKit, no DOM, nothing executed.
enum LinkMetadataParser {
    /// Past this the head is over in practice; a page that never closes it is not read whole.
    static let scanLimit = 384 * 1024
    private static let titleLimit = 300

    static func parse(html: String, baseURL: URL) -> LinkMetadata {
        var scanner = TagScanner(html.utf8.prefix(scanLimit))
        var base = baseURL
        var titleText: String?
        var metaTitle: String?
        var twitterTitle: String?
        var siteName: String?
        var image: String?
        var icons: [IconCandidate] = []

        scan: while let tag = scanner.nextTag() {
            switch tag.name {
            case "/head", "body":
                break scan
            case "title":
                if titleText == nil { titleText = scanner.text(until: "</title") }
            case "script", "style", "noscript", "template":
                _ = scanner.text(until: "</" + tag.name)
            case "base":
                if let href = tag["href"], let url = URL(string: href, relativeTo: baseURL) {
                    base = url.absoluteURL
                }
            case "meta":
                let key = (tag["property"] ?? tag["name"])?.lowercased()
                guard let key, let content = tag["content"] else { continue }
                switch key {
                case "og:title": metaTitle = metaTitle ?? content
                case "twitter:title": twitterTitle = twitterTitle ?? content
                case "og:site_name", "application-name": siteName = siteName ?? content
                case "og:image", "og:image:secure_url", "og:image:url", "twitter:image":
                    image = image ?? content
                default: break
                }
            case "link":
                guard let rel = tag["rel"]?.lowercased(), let href = tag["href"] else { continue }
                let tokens = Set(rel.split(separator: " ").map(String.init))
                guard tokens.contains("icon") || tokens.contains("apple-touch-icon")
                    || tokens.contains("apple-touch-icon-precomposed")
                else { continue }
                icons.append(
                    IconCandidate(
                        href: href, touch: !tokens.contains("icon"), sizes: tag["sizes"],
                        type: tag["type"]))
            default:
                break
            }
        }
        let title = [metaTitle, twitterTitle, titleText].lazy.compactMap { $0 }
            .map(clean).first { !$0.isEmpty }
        let site = siteName.map(clean).flatMap { $0.isEmpty ? nil : $0 }
        let icon = IconCandidate.best(icons).flatMap { resolve($0.href, against: base) }
        return LinkMetadata(
            title: title, siteName: site,
            iconURL: icon ?? resolve("/favicon.ico", against: base),
            imageURL: image.flatMap { resolve(clean($0), against: base) })
    }

    private static func resolve(_ href: String, against base: URL) -> URL? {
        let trimmed = href.trimmingCharacters(in: .whitespacesAndNewlines)
        guard let url = URL(string: trimmed, relativeTo: base)?.absoluteURL,
            let scheme = url.scheme?.lowercased(), scheme == "https" || scheme == "http"
        else { return nil }
        return url
    }

    /// Entities decoded and whitespace collapsed, so a wrapped `<title>` reads as one line.
    static func clean(_ raw: String) -> String {
        let decoded = HTMLEntities.decode(raw)
        let words = decoded.split(whereSeparator: { $0.isWhitespace || $0.isNewline })
        return String(words.joined(separator: " ").prefix(titleLimit))
    }

    /// The declared charset, from the header first and then a `<meta>` in the first kilobyte.
    static func decode(_ data: Data, contentType: String?) -> String {
        let label = contentType.flatMap(charset(inHeader:)) ?? sniffCharset(data)
        if let label, let encoding = encoding(named: label),
            let text = String(data: data, encoding: encoding)
        {
            return text
        }
        return utf8OrLatin1(data[...])
    }

    private static func charset(inHeader header: String) -> String? {
        for part in header.split(separator: ";") {
            let pair = part.split(separator: "=", maxSplits: 1)
            guard pair.count == 2,
                pair[0].trimmingCharacters(in: .whitespaces).lowercased() == "charset"
            else { continue }
            return pair[1].trimmingCharacters(in: CharacterSet(charactersIn: " \"'"))
        }
        return nil
    }

    private static func sniffCharset(_ data: Data) -> String? {
        let head = utf8OrLatin1(data.prefix(1024)).lowercased()
        guard let range = head.range(of: "charset=") else { return nil }
        let rest = head[range.upperBound...].drop { $0 == "\"" || $0 == "'" }
        let label = rest.prefix { $0.isLetter || $0.isNumber || $0 == "-" || $0 == "_" }
        return label.isEmpty ? nil : String(label)
    }

    private static func encoding(named label: String) -> String.Encoding? {
        let cf = CFStringConvertIANACharSetNameToEncoding(label as CFString)
        guard cf != kCFStringEncodingInvalidId else { return nil }
        return String.Encoding(rawValue: CFStringConvertEncodingToNSStringEncoding(cf))
    }
}

/// A `<link rel=icon>` and what it claims about itself, ranked without fetching any of them.
private struct IconCandidate {
    let href: String
    let touch: Bool
    let sizes: String?
    let type: String?

    /// The row draws at 64 px, so the smallest icon at least that large wins; SVG never does.
    static func best(_ candidates: [IconCandidate]) -> IconCandidate? {
        let usable = candidates.filter { !$0.isVector }
        let target = 64
        return usable.min { lhs, rhs in
            let (a, b) = (lhs.edge, rhs.edge)
            if (a >= target) != (b >= target) { return a >= target }
            return a >= target ? a < b : a > b
        }
    }

    private var isVector: Bool {
        type?.lowercased().contains("svg") == true
            || href.lowercased().split(separator: "?").first?.hasSuffix(".svg") == true
    }

    /// Undeclared sizes guess from the kind: a touch icon is 180 px, a plain icon 32.
    private var edge: Int {
        let declared = (sizes ?? "").lowercased().split(separator: " ").compactMap { size in
            size.split(separator: "x").first.flatMap { Int($0) }
        }
        return declared.max() ?? (touch ? 180 : 32)
    }
}

/// One tag at a time over UTF-8, attributes lower-cased by name; malformed input just ends early.
private struct TagScanner {
    struct Tag {
        let name: String
        let attributes: [String: String]
        subscript(_ key: String) -> String? { attributes[key] }
    }

    private let bytes: [UInt8]
    private var index = 0

    init(_ source: Substring.UTF8View) {
        bytes = Array(source)
    }

    mutating func nextTag() -> Tag? {
        while index < bytes.count {
            guard bytes[index] == UInt8(ascii: "<") else {
                index += 1
                continue
            }
            if hasPrefix("<!--") {
                skip(past: "-->")
                continue
            }
            index += 1
            guard index < bytes.count, bytes[index] != UInt8(ascii: "!"),
                bytes[index] != UInt8(ascii: "?")
            else {
                skip(past: ">")
                continue
            }
            var name = ""
            if bytes[index] == UInt8(ascii: "/") {
                index += 1
                name = "/"
            }
            name += readWhile { !Self.isSpace($0) && $0 != UInt8(ascii: ">") && $0 != UInt8(ascii: "/") }
            guard !name.isEmpty, name != "/" else { continue }
            let attributes = readAttributes()
            return Tag(name: name.lowercased(), attributes: attributes)
        }
        return nil
    }

    /// The raw text up to a closing tag, which is consumed with it.
    mutating func text(until closing: String) -> String {
        let start = index
        let needle = Array(closing.utf8)
        while index < bytes.count {
            if matchesCaseInsensitive(needle) {
                let text = utf8OrLatin1(bytes[start..<index])
                skip(past: ">")
                return text
            }
            index += 1
        }
        return utf8OrLatin1(bytes[start..<index])
    }

    private mutating func readAttributes() -> [String: String] {
        var attributes: [String: String] = [:]
        while index < bytes.count {
            skipSpace()
            guard index < bytes.count else { break }
            let byte = bytes[index]
            if byte == UInt8(ascii: ">") {
                index += 1
                break
            }
            if byte == UInt8(ascii: "/") {
                index += 1
                continue
            }
            let name = readWhile { !Self.isSpace($0) && $0 != UInt8(ascii: "=") && $0 != UInt8(ascii: ">") }
            guard !name.isEmpty else {
                index += 1
                continue
            }
            skipSpace()
            var value = ""
            if index < bytes.count, bytes[index] == UInt8(ascii: "=") {
                index += 1
                skipSpace()
                value = readValue()
            }
            let key = name.lowercased()
            if attributes[key] == nil { attributes[key] = HTMLEntities.decode(value) }
        }
        return attributes
    }

    private mutating func readValue() -> String {
        guard index < bytes.count else { return "" }
        let quote = bytes[index]
        if quote == UInt8(ascii: "\"") || quote == UInt8(ascii: "'") {
            index += 1
            let value = readWhile { $0 != quote }
            if index < bytes.count { index += 1 }
            return value
        }
        return readWhile { !Self.isSpace($0) && $0 != UInt8(ascii: ">") }
    }

    private mutating func readWhile(_ predicate: (UInt8) -> Bool) -> String {
        let start = index
        while index < bytes.count, predicate(bytes[index]) { index += 1 }
        return utf8OrLatin1(bytes[start..<index])
    }

    private mutating func skipSpace() {
        while index < bytes.count, Self.isSpace(bytes[index]) { index += 1 }
    }

    private mutating func skip(past terminator: String) {
        let needle = Array(terminator.utf8)
        while index < bytes.count {
            if matchesCaseInsensitive(needle) {
                index += needle.count
                return
            }
            index += 1
        }
    }

    private func hasPrefix(_ prefix: String) -> Bool { matchesCaseInsensitive(Array(prefix.utf8)) }

    private func matchesCaseInsensitive(_ needle: [UInt8]) -> Bool {
        guard index + needle.count <= bytes.count else { return false }
        for offset in 0..<needle.count where Self.lower(bytes[index + offset]) != Self.lower(needle[offset]) {
            return false
        }
        return true
    }

    private static func lower(_ byte: UInt8) -> UInt8 {
        (UInt8(ascii: "A")...UInt8(ascii: "Z")).contains(byte) ? byte + 32 : byte
    }

    private static func isSpace(_ byte: UInt8) -> Bool {
        byte == 0x20 || byte == 0x09 || byte == 0x0A || byte == 0x0D || byte == 0x0C
    }
}

/// Numeric references plus the named ones titles actually use; anything else is left as written.
enum HTMLEntities {
    private static let named: [Substring: String] = [
        "amp": "&", "lt": "<", "gt": ">", "quot": "\"", "apos": "'", "nbsp": " ", "ndash": "–",
        "mdash": "—", "hellip": "…", "lsquo": "‘", "rsquo": "’", "ldquo": "“", "rdquo": "”",
        "middot": "·", "bull": "•", "copy": "©", "reg": "®", "trade": "™", "laquo": "«",
        "raquo": "»", "times": "×"
    ]

    static func decode(_ text: String) -> String {
        guard text.contains("&") else { return text }
        var result = ""
        var rest = text[...]
        while let amp = rest.firstIndex(of: "&") {
            result += rest[..<amp]
            let tail = rest[rest.index(after: amp)...]
            guard let semicolon = tail.prefix(10).firstIndex(of: ";"),
                let scalar = character(for: tail[..<semicolon])
            else {
                result += "&"
                rest = tail
                continue
            }
            result += scalar
            rest = tail[tail.index(after: semicolon)...]
        }
        return result + rest
    }

    private static func character(for name: Substring) -> String? {
        if name.hasPrefix("#") {
            let digits = name.dropFirst()
            let value =
                digits.first == "x" || digits.first == "X"
                ? UInt32(digits.dropFirst(), radix: 16) : UInt32(digits)
            return value.flatMap(Unicode.Scalar.init).map { String(Character($0)) }
        }
        return named[name]
    }
}

/// Latin-1 maps every byte, so a page with broken UTF-8 still reads rather than coming back empty.
private func utf8OrLatin1<Bytes: Collection<UInt8>>(_ bytes: Bytes) -> String {
    String(bytes: bytes, encoding: .utf8) ?? String(bytes: bytes, encoding: .isoLatin1) ?? ""
}
