import Foundation

/// Signed-in 1Password account metadata from `op account list --format=json`.
struct OnePasswordAccount: Identifiable, Equatable, Hashable, Sendable {
    let accountUUID: String
    let userUUID: String
    let url: String
    let email: String
    let shorthand: String?

    var id: String { accountUUID }

    var displayLabel: String {
        if let shorthand, !shorthand.isEmpty { return "\(email) (\(shorthand))" }
        return email
    }
}

struct OnePasswordVault: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let name: String
}

enum OnePasswordCategory: String, CaseIterable, Identifiable, Codable, Sendable {
    case login
    case password
    case secureNote
    case apiCredential
    case creditCard
    case identity
    case sshKey
    case database
    case server
    case bankAccount
    case softwareLicense
    case document
    case other

    var id: String { rawValue }

    init(opCategory raw: String) {
        let normalized = raw.trimmingCharacters(in: .whitespacesAndNewlines)
            .uppercased()
            .replacingOccurrences(of: " ", with: "_")
        switch normalized {
        case "LOGIN": self = .login
        case "PASSWORD": self = .password
        case "SECURE_NOTE": self = .secureNote
        case "API_CREDENTIAL": self = .apiCredential
        case "CREDIT_CARD": self = .creditCard
        case "IDENTITY": self = .identity
        case "SSH_KEY": self = .sshKey
        case "DATABASE": self = .database
        case "SERVER": self = .server
        case "BANK_ACCOUNT": self = .bankAccount
        case "SOFTWARE_LICENSE": self = .softwareLicense
        case "DOCUMENT": self = .document
        default: self = .other
        }
    }

    var title: String {
        switch self {
        case .login: String(localized: "Login")
        case .password: String(localized: "Password")
        case .secureNote: String(localized: "Secure Note")
        case .apiCredential: String(localized: "API Credential")
        case .creditCard: String(localized: "Credit Card")
        case .identity: String(localized: "Identity")
        case .sshKey: String(localized: "SSH Key")
        case .database: String(localized: "Database")
        case .server: String(localized: "Server")
        case .bankAccount: String(localized: "Bank Account")
        case .softwareLicense: String(localized: "Software License")
        case .document: String(localized: "Document")
        case .other: String(localized: "Item")
        }
    }

    var systemImage: String {
        switch self {
        case .login: "person.badge.key.fill"
        case .password: "key.fill"
        case .secureNote: "note.text"
        case .apiCredential: "chevron.left.forwardslash.chevron.right"
        case .creditCard: "creditcard.fill"
        case .identity: "person.text.rectangle.fill"
        case .sshKey: "terminal.fill"
        case .database: "cylinder.split.1x2.fill"
        case .server: "server.rack"
        case .bankAccount: "building.columns.fill"
        case .softwareLicense: "checkmark.seal.fill"
        case .document: "doc.text.fill"
        case .other: "lock.fill"
        }
    }
}

/// Non-sensitive summary held in RAM for instant fuzzy search; never contains secret values.
struct OnePasswordItemSummary: Identifiable, Equatable, Hashable, Sendable {
    let id: String
    let title: String
    let category: OnePasswordCategory
    let vault: OnePasswordVault
    let additionalInfo: String?
    let primaryURL: String?
    let tags: [String]
    let favorite: Bool
    let updatedAt: Date?

    var subtitle: String {
        var parts: [String] = []
        if let info = additionalInfo?.trimmingCharacters(in: .whitespacesAndNewlines), !info.isEmpty {
            parts.append(info)
        } else if let host = displayHost {
            parts.append(host)
        }
        parts.append(vault.name)
        return parts.joined(separator: " · ")
    }

    var displayHost: String? {
        guard let primaryURL, !primaryURL.isEmpty else { return nil }
        if let host = URL(string: primaryURL)?.host(percentEncoded: false), !host.isEmpty {
            return host.hasPrefix("www.") ? String(host.dropFirst(4)) : host
        }
        return primaryURL
    }

    var resolvedURL: URL? {
        guard let raw = primaryURL?.trimmingCharacters(in: .whitespacesAndNewlines), !raw.isEmpty else {
            return nil
        }
        if let direct = URL(string: raw), direct.scheme != nil { return direct }
        return URL(string: "https://\(raw)")
    }
}

/// One field fetched on demand from `op item get`; held only in transient memory.
struct OnePasswordField: Identifiable, Equatable, Sendable {
    let id: String
    let label: String
    let type: String
    let purpose: String?
    let value: String
    let totp: String?
    let sectionLabel: String?

    var isConcealed: Bool {
        let upperType = type.uppercased()
        let upperPurpose = purpose?.uppercased() ?? ""
        return upperType == "CONCEALED" || upperType == "OTP" || upperPurpose == "PASSWORD"
    }

    var isOTP: Bool {
        type.uppercased() == "OTP" || (totp != nil && !(totp?.isEmpty ?? true))
    }

    var isPassword: Bool {
        purpose?.uppercased() == "PASSWORD"
            || label.lowercased() == "password"
            || (type.uppercased() == "CONCEALED" && id.lowercased() == "password")
    }

    var isUsername: Bool {
        purpose?.uppercased() == "USERNAME"
            || label.lowercased() == "username"
            || id.lowercased() == "username"
    }

    var copyValue: String {
        if let totp, !totp.isEmpty { return totp }
        return value
    }
}

struct OnePasswordItemDetail: Equatable, Sendable {
    let summary: OnePasswordItemSummary
    let fields: [OnePasswordField]
    let urls: [String]

    var passwordField: OnePasswordField? {
        fields.first(where: \.isPassword)
            ?? fields.first(where: { $0.isConcealed && !$0.isOTP && !$0.value.isEmpty })
    }

    var usernameField: OnePasswordField? {
        fields.first(where: \.isUsername)
    }

    var otpField: OnePasswordField? {
        fields.first(where: \.isOTP)
    }

    var primaryCopyableField: OnePasswordField? {
        passwordField
            ?? fields.first(where: { $0.purpose?.uppercased() == "NOTES" && !$0.value.isEmpty })
            ?? fields.first(where: { !$0.copyValue.isEmpty })
    }
}

enum OnePasswordDefaultAction: String, CaseIterable, Codable, Identifiable, Sendable {
    case copyPassword
    case pastePassword
    case copyUsername
    case openURL
    case openInApp

    var id: String { rawValue }

    var title: String {
        switch self {
        case .copyPassword: String(localized: "Copy Password")
        case .pastePassword: String(localized: "Paste Password")
        case .copyUsername: String(localized: "Copy Username")
        case .openURL: String(localized: "Open URL")
        case .openInApp: String(localized: "Open in 1Password")
        }
    }
}

enum OnePasswordClipboardClearDelay: String, CaseIterable, Codable, Identifiable, Sendable {
    case seconds15
    case seconds30
    case seconds60
    case never

    var id: String { rawValue }

    var seconds: Int? {
        switch self {
        case .seconds15: 15
        case .seconds30: 30
        case .seconds60: 60
        case .never: nil
        }
    }

    var title: String {
        switch self {
        case .seconds15: String(localized: "15 seconds")
        case .seconds30: String(localized: "30 seconds")
        case .seconds60: String(localized: "60 seconds")
        case .never: String(localized: "Never")
        }
    }
}

enum OnePasswordLinks {
    static func viewItem(accountUUID: String?, vaultID: String, itemID: String) -> URL? {
        var components = URLComponents()
        components.scheme = "onepassword"
        components.host = "view-item"
        var query: [URLQueryItem] = []
        if let accountUUID, !accountUUID.isEmpty {
            query.append(URLQueryItem(name: "a", value: accountUUID))
        }
        query.append(URLQueryItem(name: "v", value: vaultID))
        query.append(URLQueryItem(name: "i", value: itemID))
        components.queryItems = query
        return components.url
    }
}

enum OnePasswordParser {
    private struct RawAccount: Decodable {
        let url: String
        let email: String
        let user_uuid: String
        let account_uuid: String
        let shorthand: String?
    }

    private struct RawVault: Decodable {
        let id: String
        let name: String
    }

    private struct RawURL: Decodable {
        let href: String?
        let primary: Bool?
    }

    private struct RawSummary: Decodable {
        let id: String
        let title: String?
        let category: String?
        let vault: RawVault
        let additional_information: String?
        let urls: [RawURL]?
        let tags: [String]?
        let favorite: Bool?
        let updated_at: String?
    }

    private struct RawSection: Decodable {
        let id: String?
        let label: String?
    }

    private struct RawField: Decodable {
        let id: String?
        let label: String?
        let type: String?
        let purpose: String?
        let value: String?
        let totp: String?
        let section: RawSection?
    }

    private struct RawDetail: Decodable {
        let id: String
        let title: String?
        let category: String?
        let vault: RawVault
        let additional_information: String?
        let urls: [RawURL]?
        let tags: [String]?
        let favorite: Bool?
        let updated_at: String?
        let fields: [RawField]?
    }

    static func parseAccounts(from data: Data) throws -> [OnePasswordAccount] {
        let raw = try JSONDecoder().decode([RawAccount].self, from: data)
        return raw.map {
            OnePasswordAccount(
                accountUUID: $0.account_uuid,
                userUUID: $0.user_uuid,
                url: $0.url,
                email: $0.email,
                shorthand: $0.shorthand)
        }
    }

    static func parseSummaries(from data: Data) throws -> [OnePasswordItemSummary] {
        let raw = try JSONDecoder().decode([RawSummary].self, from: data)
        let iso = ISO8601DateFormatter()
        return raw.map { item in
            let primaryHref = item.urls?.first(where: { $0.primary == true })?.href
                ?? item.urls?.first?.href
            return OnePasswordItemSummary(
                id: item.id,
                title: item.title?.isEmpty == false ? (item.title ?? "") : String(localized: "Untitled"),
                category: OnePasswordCategory(opCategory: item.category ?? ""),
                vault: OnePasswordVault(id: item.vault.id, name: item.vault.name),
                additionalInfo: item.additional_information,
                primaryURL: primaryHref,
                tags: item.tags ?? [],
                favorite: item.favorite ?? false,
                updatedAt: item.updated_at.flatMap { iso.date(from: $0) })
        }
    }

    static func parseDetail(from data: Data) throws -> OnePasswordItemDetail {
        let raw = try JSONDecoder().decode(RawDetail.self, from: data)
        let iso = ISO8601DateFormatter()
        let urls = raw.urls?.compactMap(\.href).filter { !$0.isEmpty } ?? []
        let primaryHref = raw.urls?.first(where: { $0.primary == true })?.href ?? urls.first
        let summary = OnePasswordItemSummary(
            id: raw.id,
            title: raw.title?.isEmpty == false ? (raw.title ?? "") : String(localized: "Untitled"),
            category: OnePasswordCategory(opCategory: raw.category ?? ""),
            vault: OnePasswordVault(id: raw.vault.id, name: raw.vault.name),
            additionalInfo: raw.additional_information,
            primaryURL: primaryHref,
            tags: raw.tags ?? [],
            favorite: raw.favorite ?? false,
            updatedAt: raw.updated_at.flatMap { iso.date(from: $0) })

        let fields: [OnePasswordField] = (raw.fields ?? []).enumerated().compactMap { idx, f in
            let val = f.value ?? ""
            let totp = f.totp
            guard !val.isEmpty || (totp != nil && !(totp?.isEmpty ?? true)) else { return nil }
            let label = (f.label?.isEmpty == false ? f.label : f.id) ?? "Field \(idx + 1)"
            return OnePasswordField(
                id: f.id ?? "\(idx)-\(label)",
                label: label,
                type: f.type ?? "STRING",
                purpose: f.purpose,
                value: val,
                totp: totp,
                sectionLabel: f.section?.label)
        }
        return OnePasswordItemDetail(summary: summary, fields: fields, urls: urls)
    }
}

enum OnePasswordRanking {
    static func ranked(
        _ items: [OnePasswordItemSummary],
        query: String,
        vaultID: String? = nil,
        category: OnePasswordCategory? = nil
    ) -> [OnePasswordItemSummary] {
        let filtered = items.filter { item in
            if let vaultID, item.vault.id != vaultID { return false }
            if let category, item.category != category { return false }
            return true
        }
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return filtered.sorted { lhs, rhs in
                if lhs.favorite != rhs.favorite { return lhs.favorite }
                return lhs.title.localizedCaseInsensitiveCompare(rhs.title) == .orderedAscending
            }
        }
        let tokens = trimmed.lowercased().split(whereSeparator: \.isWhitespace).map(String.init)
        var scored: [(item: OnePasswordItemSummary, score: Int)] = []
        for item in filtered {
            let score = matchScore(item, tokens: tokens, fullQuery: trimmed.lowercased())
            if score > 0 { scored.append((item, score)) }
        }
        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            if lhs.item.favorite != rhs.item.favorite { return lhs.item.favorite }
            return lhs.item.title.localizedCaseInsensitiveCompare(rhs.item.title) == .orderedAscending
        }.map(\.item)
    }

    private static func matchScore(
        _ item: OnePasswordItemSummary, tokens: [String], fullQuery: String
    ) -> Int {
        let title = item.title.lowercased()
        let info = (item.additionalInfo ?? "").lowercased()
        let host = (item.displayHost ?? "").lowercased()
        let vault = item.vault.name.lowercased()
        let tags = item.tags.joined(separator: " ").lowercased()
        let haystack = "\(title) \(info) \(host) \(vault) \(tags)"

        var total = 0
        for token in tokens {
            if title == token {
                total += 120
            } else if title.hasPrefix(token) {
                total += 90
            } else if title.contains(token) {
                total += 65
            } else if host.contains(token) {
                total += 55
            } else if info.contains(token) {
                total += 45
            } else if vault.contains(token) || tags.contains(token) {
                total += 30
            } else if isSubsequence(token, in: title) {
                total += 25
            } else if !haystack.contains(token) {
                return 0
            }
        }
        if title.hasPrefix(fullQuery) { total += 40 }
        if item.favorite { total += 15 }
        return total
    }

    private static func isSubsequence(_ needle: String, in haystack: String) -> Bool {
        var idx = haystack.startIndex
        for ch in needle {
            guard let found = haystack[idx...].firstIndex(of: ch) else { return false }
            idx = haystack.index(after: found)
        }
        return true
    }
}

/// Cryptographically strong password generator using `SystemRandomNumberGenerator` (OS CSPRNG).
enum OnePasswordPasswordGenerator {
    private static let lower = Array("abcdefghijkmnopqrstuvwxyz")
    private static let upper = Array("ABCDEFGHJKLMNPQRSTUVWXYZ")
    private static let digits = Array("23456789")
    private static let symbols = Array("!@#$%^&*-_=+?")

    static func generate(length: Int = 20, includeSymbols: Bool = true) -> String {
        let target = max(12, min(length, 64))
        var rng = SystemRandomNumberGenerator()
        var pool = lower + upper + digits
        var chars: [Character] = [
            lower.randomElement(using: &rng) ?? "a",
            upper.randomElement(using: &rng) ?? "A",
            digits.randomElement(using: &rng) ?? "7"
        ]
        if includeSymbols {
            pool += symbols
            chars.append(symbols.randomElement(using: &rng) ?? "!")
        }
        while chars.count < target {
            chars.append(pool.randomElement(using: &rng) ?? "x")
        }
        chars.shuffle(using: &rng)
        return String(chars)
    }
}
