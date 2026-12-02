import SwiftUI

/// A palette screen's scrolling list of rows, with selection following and click to activate.
struct PaletteRowList<Item: Identifiable, Row: View>: View where Item.ID: CustomStringConvertible {
    @Environment(\.metrics) private var metrics
    let items: [Item]
    let selectedID: Item.ID?
    let scroll: ScrollIntent
    let onActivate: (Item) -> Void
    @ViewBuilder let row: (Item, Bool) -> Row

    private var firstRowSelected: Bool {
        selectedID != nil && selectedID == items.first?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    // Keyed by the same string `scrollFollowsSelection` scrolls to, whatever `ID` is.
                    ForEach(items, id: \.id.description) { item in
                        let selected = item.id == selectedID
                        row(item, selected)
                            .selectionFrame(selected)
                            .contentShape(Rectangle())
                            .onTapGesture { onActivate(item) }
                    }
                }
                .padding(.horizontal, metrics.spacing.md)
                .padding(.vertical, metrics.spacing.md)
                .hideNativeScrollers()
                .scrollOriginAnchor()
            }
            .edgeDissolve()
            .thinScrollbar()
            .scrollFollowsSelection(scroll, row: selectedID?.description, atOrigin: firstRowSelected, proxy: proxy)
        }
    }
}
