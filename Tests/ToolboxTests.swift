import Foundation

@main
enum ToolboxTests {
    static func main() {
        var failures = 0
        func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
            if condition() {
                print("PASS  \(message)")
            } else {
                print("FAIL  \(message)")
                failures += 1
            }
        }
        // 1. JSON & CSV
        let minJSON = try? ToolboxDevEngine.formatJSON("{\n \"b\": 1, \"a\": [2,3] \n}", pretty: false)
        expect(minJSON == "{\"a\":[2,3],\"b\":1}", "minifies JSON with sorted keys")
        let csvJSON = try? ToolboxDevEngine.csvToJSON("name,age\nAlice,30\n\"Bob, Jr\",25")
        expect(csvJSON?.contains("Bob, Jr") == true && csvJSON?.contains("Alice") == true, "converts CSV to JSON")

        // 2. JWT decode
        let hdr = Data("{\"alg\":\"HS256\",\"typ\":\"JWT\"}".utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        let pay = Data("{\"sub\":\"42\",\"exp\":1900000000}".utf8).base64EncodedString()
            .replacingOccurrences(of: "=", with: "")
        let jwt = try? ToolboxDevEngine.decodeJWT("\(hdr).\(pay).sig")
        expect(jwt?.payloadJSON.contains("\"sub\" : \"42\"") == true, "decodes JWT payload")
        expect(jwt?.expiresAt != nil, "extracts JWT expiry timestamp")

        // 3. Base64 & URL
        let b64 = ToolboxDevEngine.encodeBase64("Hello Valcast!")
        expect(ToolboxDevEngine.decodeBase64(b64) == "Hello Valcast!", "round-trips Base64")
        expect(ToolboxDevEngine.decodeURL(ToolboxDevEngine.encodeURL("a b&c")) == "a b&c", "round-trips URL encoding")

        // 4. Hashes
        let digests = ToolboxDevEngine.hashes(for: Data("abc".utf8))
        expect(
            digests.sha256 == "ba7816bf8f01cfea414140de5dae2223b00361a396177a9cb410ff61f20015ad",
            "computes exact SHA-256 digest")
        expect(digests.md5 == "900150983cd24fb0d6963f7d28e17f72", "computes exact MD5 digest")

        // 5. Secure Password
        let pw = ToolboxDevEngine.generatePassword(
            length: 24, uppercase: true, lowercase: true, digits: true, symbols: false)
        expect(pw.count == 24 && !pw.contains("!"), "generates password of exact length & charset")

        // 6. Timestamps
        let dSec = ToolboxDevEngine.parseTimestamp("1700000000")
        let dMs = ToolboxDevEngine.parseTimestamp("1700000000000")
        expect(dSec == dMs && dSec != nil, "auto-detects seconds vs milliseconds epochs")

        // 7. Regex
        let matches = try? ToolboxDevEngine.evaluateRegex(pattern: "(\\w+)@(\\w+\\.com)", in: "a@b.com c@d.com", caseInsensitive: true)
        expect(matches?.count == 2 && matches?.first?.groups == ["a", "b.com"], "extracts regex matches & capture groups")

        // 8. Case Converter, Word Stats, URL Tracking Stripper
        expect(ToolboxDevEngine.convertCase("helloWorld_test", to: .kebab) == "hello-world-test", "converts to kebab-case")
        expect(ToolboxDevEngine.convertCase("hello-world test", to: .camel) == "helloWorldTest", "converts to camelCase")
        let stats = ToolboxDevEngine.textStats("one two\nthree")
        expect(stats.words == 3 && stats.lines == 2, "counts words and lines accurately")
        let cleaned = ToolboxDevEngine.stripTrackingParams(
            from: "https://example.com/post?id=7&utm_source=x&fbclid=abc&ref_src=tw")
        expect(cleaned == "https://example.com/post?id=7", "strips tracking parameters cleanly")

        // 9. Wi-Fi QR & PDF Page Ranges
        expect(
            ToolboxDevEngine.wifiQRPayload(ssid: "My:Home", password: "s;ecret") == "WIFI:T:WPA;S:My\\:Home;P:s\\;ecret;;",
            "escapes Wi-Fi QR payload fields")
        expect(
            ToolboxDevEngine.parsePageRanges("1-3, 5, 10-12", pageCount: 11) == [0, 1, 2, 4, 9, 10],
            "parses and clamps PDF page ranges")

        // 10. Batch Rename Preview
        var cfg = ToolboxDevEngine.BatchRenameConfig()
        cfg.findText = "IMG_"
        cfg.replaceText = "Vacation-"
        cfg.addNumbering = true
        let plan = ToolboxDevEngine.previewBatchRename(
            urls: [URL(filePath: "/tmp/IMG_100.jpg"), URL(filePath: "/tmp/IMG_101.jpg")],
            config: cfg)
        expect(plan[0].proposedName == "Vacation-100-01.jpg", "previews batch rename find/replace + numbering")
        expect(plan[1].proposedName == "Vacation-101-02.jpg", "increments batch rename numbering")

        // 11. NetworkQuality JSON Parser
        let nqJSON = Data("""
            {"dl_throughput": 450000000, "ul_throughput": 120000000, "responsiveness": 942, "interface_name": "en0"}
            """.utf8)
        let speed = ToolboxDevEngine.parseNetworkQualityJSON(nqJSON)
        expect(speed?.downloadMbps == 450.0 && speed?.uploadMbps == 120.0 && speed?.responsivenessRPM == 942,
               "parses networkQuality JSON metrics")

        if failures > 0 {
            print("\n\(failures) FAILED")
            exit(1)
        }
    }
}
