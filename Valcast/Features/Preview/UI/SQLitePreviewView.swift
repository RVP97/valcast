import SwiftUI

struct SQLitePreviewView: View {
    let document: SQLiteDatabaseDocument
    let selectedTableName: String?
    let currentPage: SQLiteTablePage?
    let isLoadingPage: Bool
    let onSelectTable: (SQLiteTableSummary) -> Void
    let onStepPage: (Int) -> Void
    let onCopyText: (String, String) -> Void

    @State private var showSchema = false
    @State private var query = ""
    @Environment(\.colorScheme) private var colorScheme

    private var selectedSummary: SQLiteTableSummary? {
        document.tables.first { $0.name == selectedTableName } ?? document.tables.first
    }

    var body: some View {
        if let error = document.errorMessage {
            ContentUnavailableView(
                String(localized: "Unable to Open Database"),
                systemImage: "cylinder.split.1x2",
                description: Text(verbatim: error)
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if document.tables.isEmpty {
            ContentUnavailableView(
                String(localized: "No Tables Found"),
                systemImage: "cylinder.split.1x2",
                description: Text("This SQLite database contains no user tables or views.")
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            HSplitView {
                tableSidebar
                    .frame(minWidth: 180, idealWidth: 220, maxWidth: 280)
                tableDetail
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var tableSidebar: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text("Tables")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                Text(verbatim: "\(document.tables.count)")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.tertiary)
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.sm)
            .background(.bar)

            Divider()

            List(document.tables) { table in
                let isSelected = table.name == selectedSummary?.name
                Button {
                    query = ""
                    onSelectTable(table)
                } label: {
                    HStack(spacing: Theme.Spacing.sm) {
                        Image(systemName: table.kind == "view" ? "eye" : "tablecells")
                            .font(.caption)
                            .foregroundStyle(isSelected ? Color.accentColor : Color.secondary)
                        Text(verbatim: table.name)
                            .font(.callout)
                            .lineLimit(1)
                            .truncationMode(.middle)
                        Spacer()
                        Text(verbatim: "\(table.rowCount)")
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(.secondary)
                    }
                    .padding(.vertical, 2)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .listRowBackground(
                    isSelected
                        ? RoundedRectangle(cornerRadius: Theme.Radius.menu, style: .continuous)
                            .fill(Color.accentColor.opacity(0.16))
                        : nil
                )
            }
            .listStyle(.sidebar)
        }
    }

    private var tableDetail: some View {
        VStack(spacing: 0) {
            detailToolbar
            Divider()

            if showSchema, let summary = selectedSummary {
                schemaView(sql: summary.createSQL)
            } else if isLoadingPage {
                ProgressView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else if let page = currentPage {
                rowsGrid(page: page)
                Divider()
                paginationFooter(page: page)
            } else {
                ContentUnavailableView(
                    String(localized: "Select a Table"),
                    systemImage: "tablecells"
                )
                .frame(maxWidth: .infinity, maxHeight: .infinity)
            }
        }
    }

    private var detailToolbar: some View {
        HStack(spacing: Theme.Spacing.md) {
            if !showSchema {
                HStack(spacing: Theme.Spacing.sm) {
                    Image(systemName: "magnifyingglass")
                        .foregroundStyle(.secondary)
                    TextField(String(localized: "Filter loaded rows…"), text: $query)
                        .textFieldStyle(.plain)
                }
                .padding(.horizontal, Theme.Spacing.md)
                .padding(.vertical, Theme.Spacing.xs)
                .background(
                    RoundedRectangle(cornerRadius: Theme.Radius.barControl, style: .continuous)
                        .fill(Theme.Colors.cardFill)
                )
                .frame(maxWidth: 260)
            }

            Spacer()

            Picker(selection: $showSchema) {
                Text("Rows").tag(false)
                Text("Schema").tag(true)
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 150)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private func schemaView(sql: String) -> some View {
        let highlighted = CodeSyntaxHighlighter.highlight(sql, language: .sql)
        let isDark = colorScheme == .dark
        return ScrollView {
            VStack(alignment: .leading, spacing: 3) {
                ForEach(highlighted.lines) { line in
                    Text(
                        SyntaxTheme.attributedString(
                            text: line.text.isEmpty ? " " : line.text,
                            runs: line.runs,
                            isDark: isDark)
                    )
                    .font(.system(size: 13, design: .monospaced))
                    .textSelection(.enabled)
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(Theme.Spacing.xl)
        }
    }

    private func rowsGrid(page: SQLiteTablePage) -> some View {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let rows = needle.isEmpty
            ? page.rows
            : page.rows.filter { row in
                row.values.contains { $0.localizedCaseInsensitiveContains(needle) }
            }

        return ScrollView([.horizontal, .vertical]) {
            LazyVStack(alignment: .leading, spacing: 0, pinnedViews: [.sectionHeaders]) {
                Section {
                    ForEach(Array(rows.enumerated()), id: \.element.id) { idx, row in
                        HStack(spacing: 0) {
                            ForEach(0..<page.columns.count, id: \.self) { col in
                                let value = col < row.values.count ? row.values[col] : ""
                                Text(verbatim: value)
                                    .font(.system(size: 12.5, design: .monospaced))
                                    .foregroundStyle(value == "NULL" ? .tertiary : .primary)
                                    .lineLimit(1)
                                    .truncationMode(.tail)
                                    .padding(.horizontal, Theme.Spacing.md)
                                    .padding(.vertical, Theme.Spacing.sm)
                                    .frame(width: 165, alignment: .leading)
                                    .contentShape(Rectangle())
                                    .onTapGesture(count: 2) {
                                        onCopyText(value, String(localized: "Copied cell"))
                                    }
                                    .contextMenu {
                                        Button("Copy Cell") {
                                            onCopyText(value, String(localized: "Copied cell"))
                                        }
                                        Button("Copy Row") {
                                            onCopyText(
                                                row.values.joined(separator: "\t"),
                                                String(localized: "Copied row"))
                                        }
                                    }
                            }
                        }
                        .background(idx.isMultiple(of: 2) ? Color.clear : Theme.Colors.cardFill.opacity(0.6))
                    }
                } header: {
                    HStack(spacing: 0) {
                        ForEach(page.columns, id: \.self) { column in
                            Text(verbatim: column)
                                .font(.caption.weight(.semibold))
                                .lineLimit(1)
                                .truncationMode(.tail)
                                .padding(.horizontal, Theme.Spacing.md)
                                .padding(.vertical, Theme.Spacing.sm)
                                .frame(width: 165, alignment: .leading)
                        }
                    }
                    .background(.regularMaterial)
                    .overlay(alignment: .bottom) { Divider() }
                }
            }
        }
    }

    private func paginationFooter(page: SQLiteTablePage) -> some View {
        let start = page.rows.isEmpty ? 0 : page.offset + 1
        let end = page.offset + page.rows.count
        return HStack(spacing: Theme.Spacing.md) {
            Text(verbatim: "Rows \(start)–\(end) of \(page.totalRowCount)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)
            Spacer()
            Button {
                onStepPage(-1)
            } label: {
                Label("Previous", systemImage: "chevron.left")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .disabled(page.offset <= 0)

            Button {
                onStepPage(1)
            } label: {
                Label("Next", systemImage: "chevron.right")
                    .font(.caption)
            }
            .buttonStyle(.borderless)
            .disabled(end >= page.totalRowCount)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }
}
