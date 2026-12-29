import Foundation

enum PasteDeckFormat: String, CaseIterable, Identifiable, Sendable {
    case lines
    case paragraphs
    case markdownList
    case numberedList
    case comma

    var id: Self { self }

    var title: String {
        switch self {
        case .lines: return String(localized: "Lines")
        case .paragraphs: return String(localized: "Blank Lines")
        case .markdownList: return String(localized: "Markdown List")
        case .numberedList: return String(localized: "Numbered List")
        case .comma: return String(localized: "Comma-Separated")
        }
    }

    var shortTitle: String {
        switch self {
        case .lines: return String(localized: "Lines")
        case .paragraphs: return String(localized: "Paragraphs")
        case .markdownList: return String(localized: "Markdown")
        case .numberedList: return String(localized: "Numbered")
        case .comma: return String(localized: "Comma")
        }
    }

    var next: Self {
        let all = Self.allCases
        let index = all.firstIndex(of: self) ?? 0
        return all[(index + 1) % all.count]
    }

    func join(_ entries: [String]) -> String {
        let nonEmpty = entries.filter { !$0.isEmpty }
        switch self {
        case .lines:
            return nonEmpty.joined(separator: "\n")
        case .paragraphs:
            return nonEmpty.joined(separator: "\n\n")
        case .markdownList:
            return nonEmpty.map { "- \(Self.indentContinuation($0, prefix: "  "))" }
                .joined(separator: "\n")
        case .numberedList:
            return nonEmpty.enumerated().map { index, entry in
                let prefix = "\(index + 1). "
                let indent = String(repeating: " ", count: prefix.count)
                return prefix + Self.indentContinuation(entry, prefix: indent)
            }.joined(separator: "\n")
        case .comma:
            return nonEmpty.joined(separator: ", ")
        }
    }

    private static func indentContinuation(_ text: String, prefix: String) -> String {
        text.replacingOccurrences(of: "\n", with: "\n" + prefix)
    }
}

/// Ordered queue of clipboard entries combined and pasted together in one shot.
struct PasteDeck: Equatable, Sendable {
    private(set) var itemIDs: [UUID] = []
    var format: PasteDeckFormat = .lines

    var isEmpty: Bool { itemIDs.isEmpty }
    var count: Int { itemIDs.count }

    /// 1-based queue position for display badges, or nil when not queued.
    func position(of id: UUID) -> Int? {
        itemIDs.firstIndex(of: id).map { $0 + 1 }
    }

    /// Returns true when the item was added and false when removed.
    @discardableResult
    mutating func toggle(_ id: UUID) -> Bool {
        if let index = itemIDs.firstIndex(of: id) {
            itemIDs.remove(at: index)
            return false
        }
        itemIDs.append(id)
        return true
    }

    mutating func remove(_ id: UUID) {
        itemIDs.removeAll { $0 == id }
    }

    mutating func clear() {
        itemIDs.removeAll()
    }

    mutating func move(from source: Int, to destination: Int) {
        guard itemIDs.indices.contains(source), itemIDs.indices.contains(destination),
            source != destination
        else { return }
        let moved = itemIDs.remove(at: source)
        itemIDs.insert(moved, at: destination)
    }

    mutating func cycleFormat() {
        format = format.next
    }

    mutating func prune(validIDs: Set<UUID>) {
        itemIDs.removeAll { !validIDs.contains($0) }
    }

    func resolvedItems(from items: [ClipboardItem]) -> [ClipboardItem] {
        let byID = Dictionary(uniqueKeysWithValues: items.map { ($0.id, $0) })
        return itemIDs.compactMap { byID[$0] }
    }

    func renderedText(from items: [ClipboardItem]) -> String? {
        let texts = resolvedItems(from: items).compactMap(\.plainText).filter { !$0.isEmpty }
        guard !texts.isEmpty else { return nil }
        return format.join(texts)
    }
}
