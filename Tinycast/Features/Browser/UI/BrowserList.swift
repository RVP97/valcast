import SwiftUI

struct BrowserList: View {

    @Environment(\.metrics) private var metrics
    let rows: [BrowserRow]
    let icons: [BrowserApp: BrowserAppIcon]
    let selectedID: BrowserRow.ID?
    let scroll: ScrollIntent
    let onActivate: (BrowserRow) -> Void

    private var firstRowSelected: Bool {
        selectedID != nil && selectedID == rows.first?.id
    }

    var body: some View {
        ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(spacing: 0) {
                    ForEach(rows) { row in
                        Group {
                            switch row {
                            case .notice(let notice):
                                BrowserNoticeRow(notice: notice, selected: row.id == selectedID)
                            case .item(let item):
                                BrowserItemRow(
                                    item: item, icon: icons[item.browser],
                                    selected: row.id == selectedID)
                            }
                        }
                        .selectionFrame(row.id == selectedID)
                        .contentShape(Rectangle())
                        .onTapGesture { onActivate(row) }
                    }
                }
                .padding(.horizontal, metrics.spacing.md)
                .padding(.vertical, metrics.spacing.md)
                .hideNativeScrollers()
                .scrollOriginAnchor()
            }
            .edgeDissolve()
            .thinScrollbar()
            .scrollFollowsSelection(
                scroll, row: selectedID, atOrigin: firstRowSelected, proxy: proxy)
        }
    }
}

private struct BrowserItemRow: View {

    @Environment(\.metrics) private var metrics
    let item: BrowserItem
    let icon: BrowserAppIcon?
    let selected: Bool
    @State private var hovered = false

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    private var trailing: String {
        let source = item.profile.map { "\(item.browser.name) · \($0)" } ?? item.browser.name
        switch item.kind {
        case .tab(let location):
            return location.isActive ? String(localized: "\(source) · Active Tab") : source
        case .bookmark(let folder):
            return folder.isEmpty ? source : "\(folder) · \(source)"
        case .history(_, let lastVisit):
            let when = lastVisit.formatted(.relative(presentation: .named))
            return "\(when) · \(source)"
        }
    }

    var body: some View {
        HStack(spacing: metrics.spacing.lg) {
            Group {
                if let icon {
                    EntryIconView(source: .file(stamp: icon.stamp), fileURL: icon.url)
                } else {
                    EntryIconView(source: .symbol("globe"))
                }
            }
            .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            Text(item.displayTitle)
                .font(metrics.typography.rowTitle)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            Text(item.displayURL)
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(.tertiary)
                .lineLimit(1)
                .truncationMode(.middle)
            Spacer(minLength: metrics.spacing.md)
            Text(trailing)
                .font(metrics.typography.rowTrailing)
                .foregroundStyle(.secondary)
                .lineLimit(1)
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(item.displayTitle)
        .accessibilityValue(trailing)
        .accessibilityAddTraits(selected ? .isSelected : [])
    }
}

private struct BrowserNoticeRow: View {

    @Environment(\.metrics) private var metrics
    let notice: BrowserNotice
    let selected: Bool
    @State private var hovered = false

    private var fill: Color {
        if selected { return Theme.Colors.selection }
        if hovered { return Theme.Colors.rowHover }
        return .clear
    }

    var body: some View {
        HStack(alignment: .top, spacing: metrics.spacing.lg) {
            EntryIconView(source: .symbol("exclamationmark.triangle.fill"))
                .frame(width: metrics.size.resultRowIcon, height: metrics.size.resultRowIcon)
            VStack(alignment: .leading, spacing: metrics.spacing.xxs) {
                Text(notice.title)
                    .font(metrics.typography.rowTitle)
                    .lineLimit(1)
                Text(notice.detail)
                    .font(metrics.typography.rowTrailing)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            Spacer(minLength: 0)
        }
        .padding(.horizontal, metrics.spacing.md)
        .padding(.vertical, metrics.spacing.sm)
        .background(
            RoundedRectangle(cornerRadius: metrics.radius.row, style: .continuous)
                .fill(fill)
        )
        .armedHover($hovered)
        .accessibilityElement(children: .combine)
        .accessibilityLabel(notice.title)
        .accessibilityValue(notice.detail)
        .accessibilityAddTraits(selected ? [.isSelected, .isButton] : .isButton)
    }
}
