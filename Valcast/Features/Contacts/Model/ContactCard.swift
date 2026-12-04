import Foundation

/// One contact, reduced to what the launcher shows and acts on.
struct ContactCard: Equatable, Identifiable, Sendable {
    struct Value: Equatable, Hashable, Sendable {
        /// Already localized by Contacts ("home", "mobile"), or nil when the card has none.
        let label: String?
        let value: String
    }

    let id: String
    let name: String
    let organization: String
    let emails: [Value]
    let phones: [Value]

    /// What the row prints under the name: the organization, else the first way to reach them.
    var subtitle: String {
        if !organization.isEmpty { return organization }
        return emails.first?.value ?? phones.first?.value ?? ""
    }
}

enum ContactRanking {
    /// Name prefix beats word prefix beats anywhere; a query of digits also matches phone numbers.
    static func ranked(_ cards: [ContactCard], query: String) -> [ContactCard] {
        let needle = fold(query.trimmingCharacters(in: .whitespaces))
        guard !needle.isEmpty else {
            return cards.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        }
        let digits = needle.filter(\.isNumber)
        let scored = cards.compactMap { card -> (ContactCard, Int)? in
            score(card, needle: needle, digits: digits.count >= 3 ? digits : nil).map { (card, $0) }
        }
        return scored.sorted { lhs, rhs in
            if lhs.1 != rhs.1 { return lhs.1 > rhs.1 }
            return lhs.0.name.localizedStandardCompare(rhs.0.name) == .orderedAscending
        }.map(\.0)
    }

    private static func score(_ card: ContactCard, needle: String, digits: String?) -> Int? {
        let name = fold(card.name)
        if name.hasPrefix(needle) { return 400 }
        let words = name.split(whereSeparator: { $0.isWhitespace || $0 == "-" })
        if words.contains(where: { $0.hasPrefix(needle) }) { return 300 }
        if name.contains(needle) { return 200 }
        if fold(card.organization).contains(needle) { return 150 }
        if card.emails.contains(where: { fold($0.value).contains(needle) }) { return 100 }
        if let digits,
            card.phones.contains(where: { $0.value.filter(\.isNumber).contains(digits) })
        {
            return 100
        }
        return nil
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive, .widthInsensitive], locale: nil)
    }
}

/// The URLs each contact action hands to the system, built here so every one can be tested.
enum ContactLinks {
    static func mail(_ address: String) -> URL? {
        URL(string: "mailto:" + address.trimmingCharacters(in: .whitespaces))
    }

    static func call(_ phone: String) -> URL? {
        dialable(phone).flatMap { URL(string: "tel:" + $0) }
    }

    /// FaceTime takes either a number or an Apple Account email.
    static func faceTime(_ handle: String) -> URL? {
        let target = handle.contains("@") ? handle.trimmingCharacters(in: .whitespaces) : dialable(handle)
        return target.flatMap { URL(string: "facetime:" + $0) }
    }

    static func message(_ handle: String) -> URL? {
        let target = handle.contains("@") ? handle.trimmingCharacters(in: .whitespaces) : dialable(handle)
        return target.flatMap { URL(string: "imessage:" + $0) }
    }

    /// Contacts.app opens a card from its identifier.
    static func contactsApp(_ identifier: String) -> URL? {
        URL(string: "addressbook://" + identifier)
    }

    /// Digits plus a leading "+", which is all a dialer reads; nil when nothing dialable is left.
    static func dialable(_ phone: String) -> String? {
        let trimmed = phone.trimmingCharacters(in: .whitespaces)
        let digits = trimmed.filter { $0.isASCII && $0.isNumber }
        guard !digits.isEmpty else { return nil }
        return (trimmed.hasPrefix("+") ? "+" : "") + digits
    }
}
