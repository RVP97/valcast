import Foundation

/// What Read Aloud says for a reply: its prose, never the code, maths or choices drawn beside it.
enum ChatSpeech {
    static func plainText(of reply: String) -> String {
        let blocks = MarkdownBlock.parse(ChatChoices.split(reply).text)
        return spoken(blocks).joined(separator: "\n\n")
    }

    private static func spoken(_ blocks: [MarkdownBlock]) -> [String] {
        blocks.compactMap { block -> String? in
            switch block {
            case .heading(_, let text), .paragraph(let text):
                return inline(text)
            case .bulletList(let items), .numberedList(_, let items):
                return items.map { spoken($0.blocks).joined(separator: "\n") }.joined(separator: "\n")
            case .quote(let inner):
                return spoken(inner).joined(separator: "\n\n")
            case .table(let table):
                return ([table.header] + table.rows)
                    .map { $0.map(inline).joined(separator: ", ") }
                    .joined(separator: "\n")
            case .code, .math, .pendingMath, .rule:
                return nil
            }
        }
        .filter { !$0.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty }
    }

    private static func inline(_ source: String) -> String {
        String(MarkdownBlock.inline(source).characters)
    }
}
