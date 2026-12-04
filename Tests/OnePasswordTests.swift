import Foundation

@main
@MainActor
struct OnePasswordTests {
    static var failures = 0

    static func main() {
        testCategoryNormalization()
        testAccountParsing()
        testSummaryParsing()
        testDetailParsing()
        testRankingAndFilters()
        testDeepLinks()
        testPasswordGenerator()

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    private static func check(_ description: String, _ condition: @autoclosure () -> Bool) {
        if condition() {
            print("PASS  \(description)")
        } else {
            print("FAIL  \(description)")
            failures += 1
        }
    }

    private static func testCategoryNormalization() {
        check("LOGIN -> .login", OnePasswordCategory(opCategory: "LOGIN") == .login)
        check("Secure Note -> .secureNote", OnePasswordCategory(opCategory: "Secure Note") == .secureNote)
        check("API_CREDENTIAL -> .apiCredential", OnePasswordCategory(opCategory: "api_credential") == .apiCredential)
        check("SSH_KEY -> .sshKey", OnePasswordCategory(opCategory: "SSH_KEY") == .sshKey)
        check("unknown -> .other", OnePasswordCategory(opCategory: "MYSTERY_TYPE") == .other)
    }

    private static func testAccountParsing() {
        let json = """
        [
          {
            "url": "https://my.1password.com",
            "email": "ada@example.com",
            "user_uuid": "USER123",
            "account_uuid": "ACCT456",
            "shorthand": "personal"
          }
        ]
        """
        let accounts = (try? OnePasswordParser.parseAccounts(from: Data(json.utf8))) ?? []
        check("parsed 1 account", accounts.count == 1)
        check("account UUID matches", accounts.first?.accountUUID == "ACCT456")
        check("display label includes shorthand", accounts.first?.displayLabel == "ada@example.com (personal)")
    }

    private static func testSummaryParsing() {
        let json = """
        [
          {
            "id": "item-1",
            "title": "GitHub",
            "category": "LOGIN",
            "vault": { "id": "v1", "name": "Personal" },
            "additional_information": "ada@example.com",
            "urls": [
              { "href": "https://gist.github.com", "primary": false },
              { "href": "https://www.github.com/login", "primary": true }
            ],
            "tags": ["dev", "git"],
            "favorite": true,
            "updated_at": "2026-12-01T10:00:00Z"
          }
        ]
        """
        let items = (try? OnePasswordParser.parseSummaries(from: Data(json.utf8))) ?? []
        check("parsed 1 summary", items.count == 1)
        let first = items.first
        check("prefers primary URL", first?.primaryURL == "https://www.github.com/login")
        check("strips www. in displayHost", first?.displayHost == "github.com")
        check("subtitle joins username and vault", first?.subtitle == "ada@example.com · Personal")
        check("favorite parsed", first?.favorite == true)
        check("tags parsed", first?.tags == ["dev", "git"])
    }

    private static func testDetailParsing() {
        let json = """
        {
          "id": "item-1",
          "title": "GitHub",
          "category": "LOGIN",
          "vault": { "id": "v1", "name": "Personal" },
          "additional_information": "ada@example.com",
          "urls": [{ "href": "https://github.com", "primary": true }],
          "fields": [
            { "id": "username", "label": "username", "type": "STRING", "purpose": "USERNAME", "value": "ada" },
            { "id": "password", "label": "password", "type": "CONCEALED", "purpose": "PASSWORD", "value": "s3cr3t!" },
            { "id": "otp1", "label": "one-time password", "type": "OTP", "value": "otpauth://totp/x", "totp": "482910" },
            { "id": "empty", "label": "blank", "type": "STRING", "value": "" }
          ]
        }
        """
        let detail = try? OnePasswordParser.parseDetail(from: Data(json.utf8))
        check("detail parsed", detail != nil)
        check("empty field dropped", detail?.fields.count == 3)
        check("username field detected", detail?.usernameField?.value == "ada")
        check("password field detected", detail?.passwordField?.value == "s3cr3t!")
        check("password field concealed", detail?.passwordField?.isConcealed == true)
        check("otp field detected", detail?.otpField?.isOTP == true)
        check("otp copyValue uses live totp", detail?.otpField?.copyValue == "482910")
        check("primaryCopyableField prefers password", detail?.primaryCopyableField?.id == "password")
    }

    private static func testRankingAndFilters() {
        let personal = OnePasswordVault(id: "v1", name: "Personal")
        let work = OnePasswordVault(id: "v2", name: "Work")
        let items = [
            OnePasswordItemSummary(
                id: "1", title: "GitLab", category: .login, vault: work,
                additionalInfo: "work@co.com", primaryURL: "https://gitlab.com",
                tags: ["git"], favorite: false, updatedAt: nil),
            OnePasswordItemSummary(
                id: "2", title: "GitHub", category: .login, vault: personal,
                additionalInfo: "ada@example.com", primaryURL: "https://github.com",
                tags: ["dev"], favorite: true, updatedAt: nil),
            OnePasswordItemSummary(
                id: "3", title: "SSH Prod Key", category: .sshKey, vault: work,
                additionalInfo: nil, primaryURL: nil,
                tags: ["infra"], favorite: false, updatedAt: nil)
        ]

        let emptyOrder = OnePasswordRanking.ranked(items, query: "")
        check("favorites sort first on empty query", emptyOrder.first?.id == "2")

        let ghMatch = OnePasswordRanking.ranked(items, query: "gh")
        check("subsequence query matches GitHub", ghMatch.first?.id == "2")

        let workOnly = OnePasswordRanking.ranked(items, query: "", vaultID: "v2")
        check("vault filter restricts results", workOnly.count == 2 && workOnly.allSatisfy { $0.vault.id == "v2" })

        let sshOnly = OnePasswordRanking.ranked(items, query: "", category: .sshKey)
        check("category filter restricts results", sshOnly.map(\.id) == ["3"])
    }

    private static func testDeepLinks() {
        let url = OnePasswordLinks.viewItem(accountUUID: "ACCT1", vaultID: "V1", itemID: "I1")
        check(
            "viewItem URL encodes account, vault, and item",
            url?.absoluteString == "onepassword://view-item?a=ACCT1&v=V1&i=I1")
        let noAccount = OnePasswordLinks.viewItem(accountUUID: nil, vaultID: "V1", itemID: "I1")
        check(
            "viewItem URL omits empty account",
            noAccount?.absoluteString == "onepassword://view-item?v=V1&i=I1")
    }

    private static func testPasswordGenerator() {
        let pw = OnePasswordPasswordGenerator.generate(length: 24, includeSymbols: true)
        check("generated length is 24", pw.count == 24)
        check("contains lowercase", pw.contains { $0.isLowercase })
        check("contains uppercase", pw.contains { $0.isUppercase })
        check("contains digit", pw.contains { $0.isNumber })
        check("contains symbol", pw.contains { "!@#$%^&*-_=+?".contains($0) })

        let clamped = OnePasswordPasswordGenerator.generate(length: 4, includeSymbols: false)
        check("minimum length clamps to 12", clamped.count == 12)
        check("excludes symbols when requested", !clamped.contains { "!@#$%^&*-_=+?".contains($0) })
    }
}
