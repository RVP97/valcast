import Foundation
import SQLite3

struct SQLiteTableSummary: Identifiable, Equatable, Sendable {
    let name: String
    let kind: String
    let rowCount: Int
    let columns: [String]
    let createSQL: String

    var id: String { name }
}

struct SQLiteTableRow: Identifiable, Equatable, Sendable {
    let index: Int
    let values: [String]

    var id: Int { index }
}

struct SQLiteTablePage: Equatable, Sendable {
    let tableName: String
    let columns: [String]
    let rows: [SQLiteTableRow]
    let offset: Int
    let limit: Int
    let totalRowCount: Int
}

struct SQLiteDatabaseDocument: Equatable, Sendable {
    let tables: [SQLiteTableSummary]
    let initialPage: SQLiteTablePage?
    let errorMessage: String?

    var totalRows: Int { tables.reduce(0) { $0 + $1.rowCount } }
}

/// Strictly read-only SQLite inspector using `SQLITE_OPEN_READONLY` so databases are never mutated.
enum SQLitePreviewModel {
    static func inspect(
        databaseURL: URL,
        initialRowLimit: Int = FilePreviewLimits.maxSQLitePreviewRows
    ) -> SQLiteDatabaseDocument {
        var handle: OpaquePointer?
        let status = sqlite3_open_v2(databaseURL.path, &handle, SQLITE_OPEN_READONLY, nil)
        guard status == SQLITE_OK, let db = handle else {
            let msg = handle.flatMap { String(cString: sqlite3_errmsg($0)) }
                ?? String(localized: "Unable to open SQLite database.")
            sqlite3_close_v2(handle)
            return SQLiteDatabaseDocument(tables: [], initialPage: nil, errorMessage: msg)
        }
        defer { sqlite3_close_v2(db) }

        let objects = listTables(in: db)
        var summaries: [SQLiteTableSummary] = []
        summaries.reserveCapacity(objects.count)

        for obj in objects {
            let cols = listColumns(in: db, table: obj.name)
            let count = countRows(in: db, table: obj.name)
            summaries.append(
                SQLiteTableSummary(
                    name: obj.name, kind: obj.type, rowCount: count,
                    columns: cols, createSQL: obj.sql))
        }

        let firstPage: SQLiteTablePage?
        if let first = summaries.first {
            firstPage = queryPage(
                in: db, table: first.name, totalRowCount: first.rowCount,
                offset: 0, limit: initialRowLimit)
        } else {
            firstPage = nil
        }

        return SQLiteDatabaseDocument(tables: summaries, initialPage: firstPage, errorMessage: nil)
    }

    static func readPage(
        databaseURL: URL,
        table: String,
        totalRowCount: Int,
        offset: Int = 0,
        limit: Int = FilePreviewLimits.maxSQLitePreviewRows
    ) -> SQLiteTablePage? {
        var handle: OpaquePointer?
        guard sqlite3_open_v2(databaseURL.path, &handle, SQLITE_OPEN_READONLY, nil) == SQLITE_OK,
              let db = handle
        else {
            sqlite3_close_v2(handle)
            return nil
        }
        defer { sqlite3_close_v2(db) }
        return queryPage(in: db, table: table, totalRowCount: totalRowCount, offset: offset, limit: limit)
    }

    private static func listTables(in db: OpaquePointer) -> [(name: String, type: String, sql: String)] {
        let sql = """
            SELECT name, type, COALESCE(sql, '') FROM sqlite_master
            WHERE type IN ('table', 'view') AND name NOT LIKE 'sqlite_%'
            ORDER BY type ASC, name ASC
            """
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var result: [(String, String, String)] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            let name = columnString(stmt, 0)
            let type = columnString(stmt, 1)
            let create = columnString(stmt, 2)
            if !name.isEmpty { result.append((name, type, create)) }
        }
        return result
    }

    private static func listColumns(in db: OpaquePointer, table: String) -> [String] {
        let sql = "PRAGMA table_info(\(quoteIdentifier(table)))"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return [] }
        defer { sqlite3_finalize(stmt) }
        var cols: [String] = []
        while sqlite3_step(stmt) == SQLITE_ROW {
            cols.append(columnString(stmt, 1))
        }
        return cols
    }

    private static func countRows(in db: OpaquePointer, table: String) -> Int {
        let sql = "SELECT COUNT(*) FROM \(quoteIdentifier(table))"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else { return 0 }
        defer { sqlite3_finalize(stmt) }
        guard sqlite3_step(stmt) == SQLITE_ROW else { return 0 }
        return Int(sqlite3_column_int64(stmt, 0))
    }

    private static func queryPage(
        in db: OpaquePointer,
        table: String,
        totalRowCount: Int,
        offset: Int,
        limit: Int
    ) -> SQLiteTablePage {
        let clampedOffset = max(0, offset)
        let clampedLimit = max(1, min(limit, FilePreviewLimits.maxSQLitePreviewRows))
        let sql = "SELECT * FROM \(quoteIdentifier(table)) LIMIT ? OFFSET ?"
        var stmt: OpaquePointer?
        guard sqlite3_prepare_v2(db, sql, -1, &stmt, nil) == SQLITE_OK, let stmt else {
            return SQLiteTablePage(
                tableName: table, columns: [], rows: [], offset: clampedOffset,
                limit: clampedLimit, totalRowCount: totalRowCount)
        }
        defer { sqlite3_finalize(stmt) }
        sqlite3_bind_int64(stmt, 1, Int64(clampedLimit))
        sqlite3_bind_int64(stmt, 2, Int64(clampedOffset))

        let colCount = Int(sqlite3_column_count(stmt))
        var columns: [String] = []
        columns.reserveCapacity(colCount)
        for col in 0..<colCount {
            if let namePtr = sqlite3_column_name(stmt, Int32(col)) {
                columns.append(String(cString: namePtr))
            } else {
                columns.append("col_\(col + 1)")
            }
        }

        var rows: [SQLiteTableRow] = []
        var rowIndex = clampedOffset
        while sqlite3_step(stmt) == SQLITE_ROW {
            var values: [String] = []
            values.reserveCapacity(colCount)
            for col in 0..<colCount {
                values.append(formatCell(stmt, Int32(col)))
            }
            rows.append(SQLiteTableRow(index: rowIndex, values: values))
            rowIndex += 1
        }

        return SQLiteTablePage(
            tableName: table, columns: columns, rows: rows, offset: clampedOffset,
            limit: clampedLimit, totalRowCount: totalRowCount)
    }

    private static func formatCell(_ stmt: OpaquePointer, _ col: Int32) -> String {
        switch sqlite3_column_type(stmt, col) {
        case SQLITE_NULL:
            return "NULL"
        case SQLITE_INTEGER:
            return String(sqlite3_column_int64(stmt, col))
        case SQLITE_FLOAT:
            return String(sqlite3_column_double(stmt, col))
        case SQLITE_BLOB:
            let bytes = sqlite3_column_bytes(stmt, col)
            return "<BLOB \(HexDumpModel.formatByteCount(Int64(bytes)))>"
        default:
            let text = columnString(stmt, col)
            if text.count > 400 {
                return String(text.prefix(400)) + "…"
            }
            return text
        }
    }

    private static func columnString(_ stmt: OpaquePointer, _ col: Int32) -> String {
        guard let ptr = sqlite3_column_text(stmt, col) else { return "" }
        return String(cString: ptr)
    }

    static func quoteIdentifier(_ name: String) -> String {
        "\"\(name.replacingOccurrences(of: "\"", with: "\"\""))\""
    }
}
