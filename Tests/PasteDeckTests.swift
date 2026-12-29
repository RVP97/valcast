import Foundation

@main
@MainActor
struct PasteDeckTests {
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
        testToggleAndOrder()
        testFormats()
        testPruneAndMissingItems()
        print("PasteDeckTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func testToggleAndOrder() {
        let first = ClipboardItem(text: "Alpha", sourceBundleID: nil)
        let second = ClipboardItem(text: "Beta", sourceBundleID: nil)
        let image = ClipboardItem(imagePath: "/tmp/img.png", sourceBundleID: nil)
        var deck = PasteDeck()

        expect(deck.isEmpty, "starts empty")
        expect(deck.toggle(first.id) == true, "first toggle adds")
        expect(deck.toggle(second.id) == true, "second toggle adds")
        expect(deck.position(of: first.id) == 1, "first is position 1")
        expect(deck.position(of: second.id) == 2, "second is position 2")
        expect(deck.position(of: image.id) == nil, "unqueued item has nil position")

        deck.move(from: 1, to: 0)
        expect(deck.position(of: second.id) == 1, "move updates order")
        expect(deck.renderedText(from: [first, second, image]) == "Beta\nAlpha", "preserves queue order")

        expect(deck.toggle(second.id) == false, "toggling again removes")
        expect(deck.count == 1 && deck.position(of: first.id) == 1, "remaining shifts to 1")

        deck.clear()
        expect(deck.isEmpty, "clear empties deck")
    }

    static func testFormats() {
        let a = ClipboardItem(text: "First item", sourceBundleID: nil)
        let b = ClipboardItem(text: "Line 1\nLine 2", sourceBundleID: nil)
        let c = ClipboardItem(filePath: "/tmp/notes.md", sourceBundleID: nil)
        var deck = PasteDeck()
        deck.toggle(a.id)
        deck.toggle(b.id)
        deck.toggle(c.id)
        let items = [c, a, b]

        deck.format = .lines
        expect(deck.renderedText(from: items) == "First item\nLine 1\nLine 2\n/tmp/notes.md", "lines")

        deck.format = .paragraphs
        expect(
            deck.renderedText(from: items) == "First item\n\nLine 1\nLine 2\n\n/tmp/notes.md",
            "paragraphs")

        deck.format = .markdownList
        expect(
            deck.renderedText(from: items)
                == "- First item\n- Line 1\n  Line 2\n- /tmp/notes.md",
            "markdown list indents multiline entries")

        deck.format = .numberedList
        expect(
            deck.renderedText(from: items)
                == "1. First item\n2. Line 1\n   Line 2\n3. /tmp/notes.md",
            "numbered list indents multiline entries")

        deck.format = .comma
        expect(
            deck.renderedText(from: items) == "First item, Line 1\nLine 2, /tmp/notes.md",
            "comma-separated")

        let initial = deck.format
        for _ in PasteDeckFormat.allCases { deck.cycleFormat() }
        expect(deck.format == initial, "cycling wraps back to initial format")
    }

    static func testPruneAndMissingItems() {
        let kept = ClipboardItem(text: "Kept", sourceBundleID: nil)
        let deleted = ClipboardItem(text: "Deleted", sourceBundleID: nil)
        var deck = PasteDeck()
        deck.toggle(deleted.id)
        deck.toggle(kept.id)
        expect(deck.resolvedItems(from: [kept]).map(\.id) == [kept.id], "ignores deleted items")
        deck.prune(validIDs: [kept.id])
        expect(deck.itemIDs == [kept.id], "prune drops vanished IDs")
    }
}
