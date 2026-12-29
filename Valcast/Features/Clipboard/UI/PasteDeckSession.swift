import Foundation

@MainActor
@Observable
final class PasteDeckSession {
    var deck = PasteDeck()
    var showsPreview = true

    var isEmpty: Bool { deck.isEmpty }
    var count: Int { deck.count }
    var format: PasteDeckFormat { deck.format }

    func position(of id: UUID) -> Int? { deck.position(of: id) }

    @discardableResult
    func toggle(_ id: UUID) -> Bool {
        let added = deck.toggle(id)
        if added { showsPreview = true }
        return added
    }

    func remove(_ id: UUID) {
        deck.remove(id)
    }

    func clear() {
        deck.clear()
        showsPreview = true
    }

    func setFormat(_ format: PasteDeckFormat) {
        deck.format = format
    }

    func cycleFormat() {
        deck.cycleFormat()
    }

    func move(from source: Int, to destination: Int) {
        deck.move(from: source, to: destination)
    }

    func resolvedItems(from items: [ClipboardItem]) -> [ClipboardItem] {
        deck.resolvedItems(from: items)
    }

    func renderedText(from items: [ClipboardItem]) -> String? {
        deck.renderedText(from: items)
    }
}
