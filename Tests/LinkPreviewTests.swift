import Foundation

@main
@MainActor
struct LinkPreviewTests {
    static var failures = 0

    static func expect(_ condition: Bool, _ label: String) {
        if !condition {
            print("FAIL: \(label)")
            failures += 1
        }
    }

    static func main() {
        parsing()
        icons()
        decoding()
        targets()
        records()
        eviction()
        if failures > 0 {
            print("\(failures) failure(s)")
            exit(1)
        }
        print("LinkPreviewTests passed")
    }

    static let base = URL(string: "https://example.com/articles/42?x=1")!

    static func parsing() {
        let html = """
            <!doctype html><html><head>
            <meta charset="utf-8">
            <!-- <title>commented out</title> -->
            <title>
              Fallback &amp; Title
            </title>
            <script>var s = "<meta property='og:title' content='from script'>";</script>
            <meta property="og:title" content="Hello &quot;World&quot; &#8212; &#x2603;">
            <meta property=og:site_name content=Example>
            <meta name="twitter:image" content="/img/card.png">
            <link rel="icon" href="/favicon-16.png" sizes="16x16">
            </head><body><meta property="og:image" content="/late.png"></body></html>
            """
        let meta = LinkMetadataParser.parse(html: html, baseURL: base)
        expect(meta.title == "Hello \"World\" — ☃", "og:title wins, entities decoded: \(meta.title ?? "nil")")
        expect(meta.siteName == "Example", "unquoted attribute values parse")
        expect(
            meta.imageURL?.absoluteString == "https://example.com/img/card.png",
            "a relative image resolves against the page")
        expect(
            meta.iconURL?.absoluteString == "https://example.com/favicon-16.png",
            "a declared icon is used")

        let plain = LinkMetadataParser.parse(
            html: "<HTML><HEAD><TITLE>  Two\n  lines  </TITLE></HEAD>", baseURL: base)
        expect(plain.title == "Two lines", "an upper-case <title> collapses its whitespace")
        expect(
            plain.iconURL?.absoluteString == "https://example.com/favicon.ico",
            "no declared icon falls back to /favicon.ico")

        let based = LinkMetadataParser.parse(
            html: #"<head><base href="https://cdn.example.net/x/"><link rel=icon href="i.png"></head>"#,
            baseURL: base)
        expect(
            based.iconURL?.absoluteString == "https://cdn.example.net/x/i.png", "<base href> is honoured")

        let hostile = LinkMetadataParser.parse(
            html: #"<head><link rel="icon" href="javascript:alert(1)"><meta property="og:image" "#
                + #"content="file:///etc/passwd"></head>"#,
            baseURL: base)
        expect(hostile.imageURL == nil, "a non-web image URL is dropped")
        expect(
            hostile.iconURL?.absoluteString == "https://example.com/favicon.ico",
            "a non-web icon falls back to the site's")

        expect(
            LinkMetadataParser.parse(html: "<head><title>&bogus; &amp</title>", baseURL: base).title
                == "&bogus; &amp",
            "unknown or unterminated entities stay as written")
        expect(LinkMetadataParser.parse(html: "<<<>>><", baseURL: base).title == nil, "garbage parses to nothing")
        let long = String(repeating: "a", count: 1000)
        expect(
            LinkMetadataParser.parse(html: "<title>\(long)</title>", baseURL: base).title?.count == 300,
            "titles are capped")
    }

    static func icons() {
        let html = """
            <head>
            <link rel="icon" type="image/svg+xml" href="/icon.svg">
            <link rel="shortcut icon" href="/16.png" sizes="16x16">
            <link rel="icon" href="/96.png" sizes="96x96">
            <link rel="apple-touch-icon" href="/touch.png">
            <link rel="mask-icon" href="/mask.svg">
            </head>
            """
        let icon = LinkMetadataParser.parse(html: html, baseURL: base).iconURL?.path()
        expect(icon == "/96.png", "the smallest icon at least 64 px wins over SVG and touch: \(icon ?? "nil")")
        let small = LinkMetadataParser.parse(
            html: #"<link rel=icon href=/16.png sizes=16x16><link rel=icon href=/32.png sizes=32x32>"#,
            baseURL: base
        ).iconURL?.path()
        expect(small == "/32.png", "below the target the largest wins")
    }

    static func decoding() {
        let latin1 = "<title>caf\u{E9}</title>".data(using: .isoLatin1)!
        expect(
            LinkMetadataParser.decode(latin1, contentType: "text/html; charset=ISO-8859-1")
                .contains("café"),
            "the header charset decodes the body")
        let sniffed = #"<meta charset="windows-1252"><title>caf\#u{E9}</title>"#.data(using: .windowsCP1252)!
        expect(
            LinkMetadataParser.decode(sniffed, contentType: "text/html").contains("café"),
            "a <meta charset> is sniffed")
        expect(
            LinkMetadataParser.decode(Data("<title>ü</title>".utf8), contentType: nil).contains("ü"),
            "UTF-8 is the default")
    }

    static func targets() {
        func target(_ text: String) -> String? { LinkPreviewTarget.url(for: text)?.absoluteString }
        expect(target("https://apple.com/mac#top") == "https://apple.com/mac", "the fragment is dropped")
        expect(target("  www.apple.com  ") == "https://www.apple.com", "a bare domain is fetched over https")
        expect(target("ftp://apple.com") == nil, "only http and https are fetched")
        expect(target("vscode://file/x") == nil, "an app scheme is never fetched")
        expect(target("https://user:pw@apple.com") == nil, "credentials in the URL are never sent")
        expect(target("http://localhost:3000") == nil, "localhost is never fetched")
        expect(target("http://printer.local") == nil, "mDNS hosts are never fetched")
        expect(target("http://192.168.1.1") == nil, "private IPv4 is never fetched")
        expect(target("http://10.0.0.5/admin") == nil, "10/8 is never fetched")
        expect(target("http://172.20.1.1") == nil, "172.16/12 is never fetched")
        expect(target("http://127.0.0.1") == nil, "loopback is never fetched")
        expect(target("http://169.254.169.254/latest") == nil, "link-local is never fetched")
        expect(target("http://[::1]/") == nil, "IPv6 literals are never fetched")
        expect(target("http://intranet/") == nil, "a single-label host is never fetched")
        expect(target("https://example.com:8443/") == nil, "a non-default port is never fetched")
        expect(target("http://93.184.216.34/") != nil, "a public IPv4 is fetchable")
        expect(target("two words.com") == nil, "prose is never a target")
        expect(target("http://127.1/") == nil, "a short-form address is never fetched")
        expect(target("http://0177.0.0.1/") == nil, "an octal address is never fetched")
        expect(target("http://0x7f.0.0.1/") == nil, "a hex address is never fetched")
        expect(target("http://198.18.0.1/") == nil, "the benchmark range is never fetched")
        let isPublic = LinkPreviewTarget.isPublicAddress
        expect(!isPublic([127, 0, 0, 1]), "resolved loopback is refused")
        expect(isPublic([93, 184, 216, 34]), "a resolved public IPv4 passes")
        expect(!isPublic(Array(repeating: 0, count: 15) + [1]), "IPv6 loopback is refused")
        expect(!isPublic([0xfe, 0x80] + Array(repeating: 0, count: 14)), "IPv6 link-local is refused")
        expect(!isPublic([0xfd] + Array(repeating: 0, count: 15)), "IPv6 unique-local is refused")
        expect(
            !isPublic(Array(repeating: 0, count: 10) + [0xff, 0xff, 192, 168, 0, 1]),
            "a v4-mapped private address is refused")
        expect(isPublic([0x26, 0x06] + Array(repeating: 1, count: 14)), "a public IPv6 passes")

        let magic = URL(string: "https://app.example.com/login?token=abc&next=/")!
        expect(!LinkPreviewTarget.pageIsSafeToFetch(magic), "a token query is not fetched")
        expect(
            LinkPreviewTarget.origin(of: magic)?.absoluteString == "https://app.example.com/",
            "the origin replaces an unsafe page")
        expect(
            LinkPreviewTarget.pageIsSafeToFetch(URL(string: "https://example.com/search?q=swift")!),
            "an ordinary query is fetched")

        let key = LinkPreviewTarget.cacheKey(for: base)
        expect(key == LinkPreviewTarget.cacheKey(for: base), "the cache key is stable")
        expect(key != LinkPreviewTarget.cacheKey(for: magic), "different links key differently")
        expect(key.allSatisfy { $0.isHexDigit }, "the cache key is a safe file name")

        let site = LinkPreviewTarget.iconKey(for: base)
        expect(site != nil && site?.hasPrefix("site-") == true, "a site's icon has its own namespace")
        expect(
            site == LinkPreviewTarget.iconKey(for: URL(string: "https://EXAMPLE.com./other?y=2#top")!),
            "every link on a site shares one icon")
        expect(
            site != LinkPreviewTarget.iconKey(for: URL(string: "http://example.com/articles/42")!),
            "http and https keep separate icons")
        expect(
            site != LinkPreviewTarget.iconKey(for: URL(string: "https://www.example.com/")!),
            "a subdomain is its own site")
        expect(
            LinkPreviewTarget.iconKey(for: magic)
                == LinkPreviewTarget.iconKey(for: URL(string: "https://app.example.com/")!),
            "an unsafe page still shares its site's icon")
        expect(
            site != LinkPreviewTarget.cacheKey(for: URL(string: "https://example.com")!),
            "a site's icon file never shares a link's file name")
        expect(LinkPreviewTarget.iconKey(for: URL(string: "file:///tmp/x")!) == nil, "no host, no icon")
    }

    static func records() {
        let now = Date(timeIntervalSinceReferenceDate: 1_000_000)
        let ok = LinkPreviewRecord(
            url: base, fetchedAt: now, metadata: LinkMetadata(title: "x"), hasIcon: false, hasImage: nil)
        expect(ok.isFresh(now: now.addingTimeInterval(6 * 86_400)), "a success stays a week")
        expect(!ok.isFresh(now: now.addingTimeInterval(8 * 86_400)), "a success expires after a week")
        let failed = LinkPreviewRecord(url: base, fetchedAt: now, metadata: nil, hasIcon: false, hasImage: nil)
        expect(!failed.isFresh(now: now.addingTimeInterval(2 * 86_400)), "a failure is retried after a day")
        expect(!ok.isFresh(now: now.addingTimeInterval(-60)), "a future stamp is stale")
        let data = try? JSONEncoder().encode(ok)
        expect(
            data.flatMap { try? JSONDecoder().decode(LinkPreviewRecord.self, from: $0) } == ok,
            "a record round-trips")
    }

    static func eviction() {
        let now = Date(timeIntervalSinceReferenceDate: 10_000_000)
        func file(_ name: String, daysOld: Double, bytes: Int) -> LinkPreviewEviction.File {
            LinkPreviewEviction.File(name: name, modified: now.addingTimeInterval(-daysOld * 86_400), bytes: bytes)
        }
        let files = [
            file("old.json", daysOld: 40, bytes: 10), file("old.icon", daysOld: 40, bytes: 10),
            file("a.json", daysOld: 3, bytes: 10), file("a.image", daysOld: 3, bytes: 600),
            file("b.json", daysOld: 2, bytes: 10), file("b.icon", daysOld: 1, bytes: 300),
            file("c.json", daysOld: 1, bytes: 100)
        ]
        let victims = LinkPreviewEviction.victims(files, now: now, maxAge: 30 * 86_400, maxBytes: 500)
        expect(victims.contains("old"), "an entry past its age goes")
        expect(victims.contains("a"), "the oldest entry goes first when over budget")
        expect(!victims.contains("b") && !victims.contains("c"), "newer entries that fit stay")
        expect(
            LinkPreviewEviction.victims([], now: now).isEmpty, "an empty folder evicts nothing")
    }
}
