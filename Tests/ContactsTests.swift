import Foundation

@main
@MainActor
struct ContactsTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() {
        testRanking()
        testSubtitle()
        testLinks()
        print("ContactsTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func card(
        _ id: String, _ name: String, organization: String = "", emails: [String] = [],
        phones: [String] = []
    ) -> ContactCard {
        ContactCard(
            id: id, name: name, organization: organization,
            emails: emails.map { .init(label: nil, value: $0) },
            phones: phones.map { .init(label: "mobile", value: $0) })
    }

    static let cards = [
        card("1", "José Álvarez", emails: ["jose@example.com"]),
        card("2", "Ana María López", organization: "Acme", phones: ["+1 (555) 123-4567"]),
        card("3", "Joseph Smith", organization: "Initech"),
        card("4", "Zoe Ng", emails: ["zoe@acme.test"])
    ]

    static func ids(_ query: String) -> [String] { ContactRanking.ranked(cards, query: query).map(\.id) }

    static func testRanking() {
        expect(ids("") == ["2", "1", "3", "4"], "empty lists everyone by name")
        expect(ids("jose") == ["1", "3"], "accents fold; a name prefix wins: \(ids("jose"))")
        expect(ids("maria") == ["2"], "a word prefix matches")
        expect(ids("acme") == ["2", "4"], "organization beats email: \(ids("acme"))")
        expect(ids("5551234") == ["2"], "digits match a formatted phone")
        expect(ids("55").isEmpty, "two digits are too few to search phones")
        expect(ids("nobody").isEmpty, "no match is empty")
    }

    static func testSubtitle() {
        expect(cards[1].subtitle == "Acme", "organization first")
        expect(cards[0].subtitle == "jose@example.com", "then email")
        expect(card("5", "Nobody").subtitle == "", "nothing to show")
    }

    static func testLinks() {
        expect(ContactLinks.mail("a@b.co")?.absoluteString == "mailto:a@b.co", "mail")
        expect(ContactLinks.call("+1 (555) 123-4567")?.absoluteString == "tel:+15551234567", "call")
        expect(ContactLinks.call("ext")?.absoluteString == nil, "nothing to dial")
        expect(ContactLinks.faceTime("a@b.co")?.absoluteString == "facetime:a@b.co", "FaceTime email")
        expect(ContactLinks.faceTime("555 0100")?.absoluteString == "facetime:5550100", "FaceTime number")
        expect(ContactLinks.message("+44 20 7946 0958")?.absoluteString == "imessage:+442079460958", "iMessage")
        expect(
            ContactLinks.contactsApp("ABC:ABPerson")?.absoluteString == "addressbook://ABC:ABPerson",
            "Contacts card")
    }
}
