import Foundation

struct MenuBarSpacing: Equatable, Sendable {
    static let range = 0...24
    static let defaultSpacing = 16
    static let defaultSelectionPadding = 16

    var spacing: Int?
    var selectionPadding: Int?

    var isCustomized: Bool { spacing != nil || selectionPadding != nil }

    var effectiveSpacing: Int { spacing ?? Self.defaultSpacing }

    var effectiveSelectionPadding: Int { selectionPadding ?? Self.defaultSelectionPadding }

    static func clamped(_ value: Int) -> Int {
        min(max(value, range.lowerBound), range.upperBound)
    }
}
