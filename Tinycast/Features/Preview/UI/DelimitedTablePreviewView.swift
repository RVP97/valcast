import SwiftUI

struct DelimitedTablePreviewView: View {
    let document: DelimitedTableDocument
    let onCopyText: (String, String) -> Void

    @State private var query = ""
    @State private var sortColumn: Int?
    @State private var sortAscending = true

    private var displayedRows: [DelimitedTableRow] {
        document.filteredAndSortedRows(
            query: query, sortColumn: sortColumn, ascending: sortAscending)
    }

    var body: some View {
        VStack(spacing: 0) {
            toolbar
            Divider()

            if document.headers.isEmpty {
                ContentUnavailableView(
                    String(localized: "Empty Table"),
                    systemImage: "tablecells",
                    description: Text("No rows were found in this file.")
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView([.horizontal, .vertical]) {
                    LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                        Section {
                            ForEach(Array(displayedRows.enumerated()), id: \.element.id) { idx, row in
                                tableRowView(row: row, displayIndex: idx)
                            }
                        } header: {
                            headerRowView
                        }
                    }
                }
            }
        }
    }

    private var toolbar: some View {
        HStack(spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.sm) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                TextField(String(localized: "Filter rows…"), text: $query)
                    .textFieldStyle(.plain)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.borderless)
                }
            }
            .padding(.horizontal, Theme.Spacing.md)
            .padding(.vertical, Theme.Spacing.xs)
            .background(
                RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                    .fill(Theme.Colors.cardFill)
            )
            .frame(maxWidth: 300)

            Spacer()

            Text(verbatim: document.delimiterLabel)
                .font(.caption.monospaced())
                .foregroundStyle(.secondary)
            Text(verbatim: "·")
                .foregroundStyle(.quaternary)
            Text("\(displayedRows.count) rows")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Text(verbatim: "·")
                .foregroundStyle(.quaternary)
            Text("\(document.columnCount) columns")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private var headerRowView: some View {
        HStack(spacing: 0) {
            Text(verbatim: "#")
                .font(.caption.monospacedDigit().weight(.semibold))
                .foregroundStyle(.tertiary)
                .frame(width: 52, alignment: .trailing)
                .padding(.trailing, Theme.Spacing.md)

            ForEach(Array(document.headers.enumerated()), id: \.offset) { col, title in
                Button {
                    if sortColumn == col {
                        sortAscending.toggle()
                    } else {
                        sortColumn = col
                        sortAscending = true
                    }
                } label: {
                    HStack(spacing: Theme.Spacing.xs) {
                        Text(verbatim: title)
                            .font(.caption.weight(.semibold))
                            .lineLimit(1)
                            .truncationMode(.tail)
                        if sortColumn == col {
                            Image(systemName: sortAscending ? "chevron.up" : "chevron.down")
                                .font(.caption2)
                                .foregroundStyle(Color.accentColor)
                        }
                        Spacer(minLength: 0)
                    }
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.sm)
                    .frame(width: columnWidth, alignment: .leading)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .background(.regularMaterial)
        .overlay(alignment: .bottom) { Divider() }
    }

    private func tableRowView(row: DelimitedTableRow, displayIndex: Int) -> some View {
        HStack(spacing: 0) {
            Text(verbatim: "\(row.index + 1)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.tertiary)
                .frame(width: 52, alignment: .trailing)
                .padding(.trailing, Theme.Spacing.md)

            ForEach(0..<document.columnCount, id: \.self) { col in
                let cellValue = row.cell(at: col)
                Text(verbatim: cellValue)
                    .font(.system(size: 12.5, design: .monospaced))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .padding(.horizontal, Theme.Spacing.md)
                    .padding(.vertical, Theme.Spacing.sm)
                    .frame(width: columnWidth, alignment: .leading)
                    .contentShape(Rectangle())
                    .onTapGesture(count: 2) {
                        onCopyText(cellValue, String(localized: "Copied cell"))
                    }
                    .contextMenu {
                        Button("Copy Cell") {
                            onCopyText(cellValue, String(localized: "Copied cell"))
                        }
                        Button("Copy Row") {
                            let line = row.cells.joined(separator: "\t")
                            onCopyText(line, String(localized: "Copied row"))
                        }
                    }
            }
        }
        .background(displayIndex.isMultiple(of: 2) ? Color.clear : Theme.Colors.cardFill.opacity(0.6))
    }

    private var columnWidth: CGFloat {
        document.columnCount <= 4 ? 220 : 168
    }
}
