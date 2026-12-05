import Foundation
import SQLite3

@main
@MainActor
struct FilePreviewTests {
    static var failures = 0

    static func main() {
        testPreviewFileKindClassification()
        testCodeSyntaxHighlighter()
        testMarkdownDocument()
        testStructuredDataTree()
        testDelimitedTableDocument()
        testJupyterNotebookDocument()
        testArchiveInspectorModel()
        testHexDumpModel()
        testSQLitePreviewModel()
        testFinderSpacePolicy()

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    private static func check(_ description: String, _ condition: @autoclosure () -> Bool) {
        if condition() {
            print("PASS  \(description)")
        } else {
            print("FAIL  \(description)")
            failures += 1
        }
    }

    // MARK: - Classification

    private static func testPreviewFileKindClassification() {
        check("Swift file classified as Swift code", PreviewFileKind.classify(fileName: "App.swift") == .code(.swift))
        check("Dockerfile classified as Dockerfile", PreviewFileKind.classify(fileName: "Dockerfile.prod") == .code(.dockerfile))
        check("Makefile classified as Makefile", PreviewFileKind.classify(fileName: "Makefile") == .code(.makefile))
        check(".env.local classified as INI", PreviewFileKind.classify(fileName: ".env.local") == .code(.ini))
        check("Markdown classified", PreviewFileKind.classify(fileName: "README.mdx") == .markdown)
        check("JSON5 classified", PreviewFileKind.classify(fileName: "tsconfig.jsonc") == .structuredData(.json5))
        check("Binary plist magic classified", PreviewFileKind.classify(
            fileName: "mystery", headerBytes: Data("bplist00\u{01}\u{02}".utf8)) == .structuredData(.plist))
        check("Compound tar.gz classified", PreviewFileKind.classify(fileName: "release.tar.gz") == .archive(.tarGz))
        let zipMagic = Data([0x50, 0x4B, 0x03, 0x04])
        check("Word docx classified as document, not ZIP",
            PreviewFileKind.classify(fileName: "contract.docx", headerBytes: zipMagic) == .document(.word))
        check("Excel xlsx classified as document, not ZIP",
            PreviewFileKind.classify(fileName: "budget.xlsx", headerBytes: zipMagic) == .document(.excel))
        check("PowerPoint pptx classified as document, not ZIP",
            PreviewFileKind.classify(fileName: "deck.pptx", headerBytes: zipMagic) == .document(.powerPoint))
        check("Pages document classified as document",
            PreviewFileKind.classify(fileName: "letter.pages", headerBytes: zipMagic) == .document(.pages))
        check("RTF classified as document",
            PreviewFileKind.classify(fileName: "notes.rtf") == .document(.richText))
        check("Notebook classified", PreviewFileKind.classify(fileName: "analysis.ipynb") == .jupyterNotebook)
        check("SVG classified", PreviewFileKind.classify(fileName: "logo.svg") == .image(isSVG: true, isAnimatedCandidate: false))
        check("GIF classified as animated candidate", PreviewFileKind.classify(fileName: "demo.gif") == .image(isSVG: false, isAnimatedCandidate: true))
        check("PDF magic classified", PreviewFileKind.classify(fileName: "blob", headerBytes: Data("%PDF-1.7".utf8)) == .pdf)
        check("Font classified", PreviewFileKind.classify(fileName: "Inter.woff2") == .font)
        check("SQLite magic classified", PreviewFileKind.classify(
            fileName: "data.bin", headerBytes: Data("SQLite format 3\0".utf8)) == .sqlite)
        check("Shebang Python detected", PreviewFileKind.classify(
            fileName: "tool", headerBytes: Data("#!/usr/bin/env python3\nprint('hi')".utf8)) == .code(.python))
        check("Unknown binary falls back to hex", PreviewFileKind.classify(
            fileName: "firmware.bin", headerBytes: Data([0xCF, 0xFA, 0xED, 0xFE, 0x00, 0x01])) == .hexBinary)
        check("Unknown UTF-8 text falls back to plain text", PreviewFileKind.classify(
            fileName: "notes_no_ext", headerBytes: Data("Hello plain text world\n".utf8)) == .code(.plainText))
    }

    // MARK: - Syntax Highlighting

    private static func testCodeSyntaxHighlighter() {
        let swift = """
            @MainActor
            struct Sample {
                /* multi-line
                   comment */
                let value: Int = 42 // inline
                let name = "hello"
            }
            """
        let doc = CodeSyntaxHighlighter.highlight(swift, language: .swift)
        check("Swift line count matches", doc.lines.count == 7)
        check("Attribute token detected", doc.lines[0].runs.contains { $0.kind == .attribute })
        check("Keyword struct detected", doc.lines[1].runs.contains { $0.kind == .keyword })
        check("Multi-line block comment spans lines 3 and 4",
              doc.lines[2].runs.contains { $0.kind == .comment }
              && doc.lines[3].runs.contains { $0.kind == .comment })
        check("Number and inline comment detected",
              doc.lines[4].runs.contains { $0.kind == .number }
              && doc.lines[4].runs.contains { $0.kind == .comment })
        check("String literal detected", doc.lines[5].runs.contains { $0.kind == .string })

        let diff = """
            diff --git a/a.swift b/a.swift
            @@ -1,2 +1,2 @@
            -let old = 1
            +let new = 2
             unchanged
            """
        let diffDoc = CodeSyntaxHighlighter.highlight(diff, language: .diff)
        check("Diff meta line highlighted", diffDoc.lines[0].runs.first?.kind == .diffMeta)
        check("Diff hunk line highlighted", diffDoc.lines[1].runs.first?.kind == .diffHunk)
        check("Diff removed line highlighted", diffDoc.lines[2].runs.first?.kind == .diffRemoved)
        check("Diff added line highlighted", diffDoc.lines[3].runs.first?.kind == .diffAdded)

        let log = "2026-12-03T06:10:00Z ERROR Failed to connect"
        let logDoc = CodeSyntaxHighlighter.highlight(log, language: .log)
        check("Log timestamp and error highlighted",
              logDoc.lines[0].runs.contains { $0.kind == .logTimestamp }
              && logDoc.lines[0].runs.contains { $0.kind == .logError })

        let matches = CodeSyntaxHighlighter.findMatches(in: doc.lines, query: "let")
        check("Find-in-file finds both let occurrences", matches.count == 2)
    }

    // MARK: - Markdown

    private static func testMarkdownDocument() {
        let md = """
            ---
            title: Universal Preview
            author: Valcast
            ---
            # Heading One

            Hello **bold**, *italic*, ~~old~~, `code`, and [Link](https://example.com).

            > Quoted insight

            - [x] Done task
            - [ ] Pending task

            | Name | Score |
            | :--- | ---: |
            | Swift | 100 |

            ```swift
            let x = 1
            ```
            """
        let doc = PreviewMarkdownDocument.parse(md)
        check("Frontmatter parsed", doc.frontmatter.count == 2 && doc.frontmatter[0].key == "title")
        check("Heading parsed", doc.blocks.contains {
            if case .heading(_, 1, let c) = $0 { return c.map(\.plainText).joined() == "Heading One" }
            return false
        })
        check("Task list parsed with checked and unchecked items", doc.blocks.contains {
            if case .taskList(_, let items) = $0 {
                return items.count == 2 && items[0].checked && !items[1].checked
            }
            return false
        })
        check("Table parsed with alignments and rows", doc.blocks.contains {
            if case .table(_, let headers, let aligns, let rows) = $0 {
                return headers.count == 2 && aligns == [.leading, .trailing] && rows.count == 1
            }
            return false
        })
        check("Fenced code block parsed", doc.blocks.contains {
            if case .codeBlock(_, "swift", "let x = 1") = $0 { return true }
            return false
        })
    }

    // MARK: - Structured Data

    private static func testStructuredDataTree() {
        let json5 = """
            {
              // line comment
              "name": "Valcast",
              /* block comment */
              "ports": [80, 443,],
              "active": true,
            }
            """
        let j5Doc = StructuredDataTree.parse(data: Data(json5.utf8), format: .json5)
        check("JSON5 comments and trailing commas parsed", j5Doc.parseError == nil && j5Doc.root != nil)
        if let root = j5Doc.root {
            let filtered = StructuredDataTree.filter(root, query: "443")
            check("Tree filter preserves matching ancestor path", filtered != nil)
            let missed = StructuredDataTree.filter(root, query: "nonexistent-key")
            check("Tree filter returns nil when no match", missed == nil)
        }

        let yaml = """
            server:
              host: localhost
              port: 8080
            tags:
              - macos
              - swift
            """
        let yamlDoc = StructuredDataTree.parse(data: Data(yaml.utf8), format: .yaml)
        check("YAML parsed into tree", yamlDoc.root != nil && yamlDoc.nodeCount >= 5)

        let toml = """
            [package]
            name = "valcast"
            version = "1.0"
            features = ["preview", "fast"]
            """
        let tomlDoc = StructuredDataTree.parse(data: Data(toml.utf8), format: .toml)
        check("TOML sections and arrays parsed", tomlDoc.root != nil && tomlDoc.nodeCount >= 4)

        let xml = "<config env=\"prod\"><retries>3</retries></config>"
        let xmlDoc = StructuredDataTree.parse(data: Data(xml.utf8), format: .xml)
        check("XML attributes and elements parsed", xmlDoc.parseError == nil && xmlDoc.root?.key == "config")

        let plistDict: [String: Any] = ["AppName": "Valcast", "Build": 42, "Enabled": true]
        if let bplist = try? PropertyListSerialization.data(
            fromPropertyList: plistDict, format: .binary, options: 0)
        {
            let plistDoc = StructuredDataTree.parse(data: bplist, format: .plist)
            check("Binary plist decoded cleanly", plistDoc.parseError == nil && plistDoc.root != nil)
            check("Binary plist pretty-printed to XML", plistDoc.prettySource.contains("<plist"))
        } else {
            check("Binary plist fixture creation", false)
        }
    }

    // MARK: - CSV / TSV

    private static func testDelimitedTableDocument() {
        let csv = #"""
            name,score,note
            "Alice, Jr.",95,"Said ""hi"""
            Bob,100,"Line 1
            Line 2"
            Cara,9,Simple
            """#
        let doc = DelimitedTableDocument.parse(csv)
        check("CSV auto-detected comma", doc.delimiter == ",")
        check("CSV parsed 3 headers and 3 rows", doc.headers == ["name", "score", "note"] && doc.rows.count == 3)
        check("RFC 4180 quotes and escaped quotes preserved",
              doc.rows[0].cell(at: 0) == "Alice, Jr." && doc.rows[0].cell(at: 2) == "Said \"hi\"")
        check("Embedded newline inside quoted field preserved",
              doc.rows[1].cell(at: 2).contains("\n"))

        let sortedNumeric = doc.filteredAndSortedRows(query: "", sortColumn: 1, ascending: true)
        check("Numeric sort puts 9 before 95 before 100",
              sortedNumeric.map { $0.cell(at: 1) } == ["9", "95", "100"])

        let filtered = doc.filteredAndSortedRows(query: "alice", sortColumn: nil, ascending: true)
        check("Table filter matches case-insensitively", filtered.count == 1)

        let tsv = "k\tv\na\t1\nb\t2\n"
        check("TSV auto-detected tab", DelimitedTableDocument.detectDelimiter(in: tsv) == "\t")

        let capped = DelimitedTableDocument.parse(csv, maxRows: 2)
        check("CSV row cap sets isTruncated", capped.rows.count == 2 && capped.isTruncated)
    }

    // MARK: - Jupyter Notebook

    private static func testJupyterNotebookDocument() {
        let pngBase64 = "iVBORw0KGgoAAAANSUhEUgAAAAEAAAABCAQAAAC1HAwCAAAAC0lEQVR42mNk+A8AAQUBAScY42YAAAAASUVORK5CYII="
        let json = """
            {
              "nbformat": 4,
              "nbformat_minor": 5,
              "metadata": {
                "kernelspec": { "display_name": "Python 3", "language": "python" }
              },
              "cells": [
                { "cell_type": "markdown", "source": ["# Title"] },
                {
                  "cell_type": "code",
                  "execution_count": 1,
                  "source": ["print(1)\\n"],
                  "outputs": [
                    { "output_type": "stream", "name": "stdout", "text": ["1\\n"] },
                    { "output_type": "display_data", "data": { "image/png": "\(pngBase64)" } },
                    { "output_type": "error", "ename": "ValueError", "evalue": "bad", "traceback": ["\\u001b[31mboom\\u001b[0m"] }
                  ]
                }
              ]
            }
            """
        let nb = JupyterNotebookDocument.parse(data: Data(json.utf8))
        check("Notebook parsed without error", nb.parseError == nil)
        check("Notebook kernel and language parsed", nb.kernelName == "Python 3" && nb.language == .python)
        check("Notebook cell counts accurate", nb.markdownCellCount == 1 && nb.codeCellCount == 1)
        check("Notebook decoded PNG output", nb.cells[1].outputs.contains {
            if case .imagePNG(let data) = $0.kind { return !data.isEmpty }
            return false
        })
        check("Notebook stripped ANSI escapes in error traceback", nb.cells[1].outputs.contains {
            if case .error("ValueError", "bad", let tb) = $0.kind { return tb == ["boom"] }
            return false
        })
    }

    // MARK: - Archive Inspector

    private static func testArchiveInspectorModel() {
        let zipData = makeSyntheticZip(entries: [
            ("src/App.swift", 400, 1000),
            ("README.md", 200, 500)
        ])
        let zipEntries = ArchiveInspectorModel.parseZipCentralDirectory(from: zipData)
        check("Pure-Swift ZIP central directory parsed 2 entries", zipEntries?.count == 2)
        if let zipEntries {
            let doc = ArchiveInspectorModel.buildDocument(format: .zip, entries: zipEntries)
            check("Archive totals and compression ratio computed",
                  doc.fileCount == 2 && doc.totalUncompressedBytes == 1500
                  && doc.totalCompressedBytes == 600 && doc.compressionRatioPercent == 60)
            check("Archive tree places folder before file",
                  doc.rootNodes.first?.name == "src" && doc.rootNodes.first?.isDirectory == true)
            let filtered = ArchiveInspectorModel.filterTree(doc.rootNodes, query: "App.swift")
            check("Archive search preserves parent folder", filtered.count == 1 && filtered[0].children.count == 1)
        }

        let tarOutput = """
            drwxr-xr-x  0 root   wheel       0 Dec  3 00:00 project/
            -rw-r--r--  0 root   wheel    2048 Dec  3 00:00 project/main.c
            """
        let tarEntries = ArchiveInspectorModel.parseTarVerboseOutput(tarOutput)
        check("Tar verbose output parsed directory and file",
              tarEntries.count == 2 && tarEntries[0].isDirectory && tarEntries[1].uncompressedSize == 2048)
    }

    private static func makeSyntheticZip(entries: [(name: String, comp: UInt32, uncomp: UInt32)]) -> Data {
        var centralDir = Data()
        for item in entries {
            let nameBytes = Data(item.name.utf8)
            var header = Data([0x50, 0x4B, 0x01, 0x02])
            header.append(contentsOf: [UInt8](repeating: 0, count: 16))
            appendUInt32LE(&header, item.comp)
            appendUInt32LE(&header, item.uncomp)
            appendUInt16LE(&header, UInt16(nameBytes.count))
            appendUInt16LE(&header, 0)
            appendUInt16LE(&header, 0)
            header.append(contentsOf: [UInt8](repeating: 0, count: 12))
            header.append(nameBytes)
            centralDir.append(header)
        }
        var zip = Data()
        let cdOffset = UInt32(zip.count)
        zip.append(centralDir)
        var eocd = Data([0x50, 0x4B, 0x05, 0x06, 0, 0, 0, 0])
        appendUInt16LE(&eocd, UInt16(entries.count))
        appendUInt16LE(&eocd, UInt16(entries.count))
        appendUInt32LE(&eocd, UInt32(centralDir.count))
        appendUInt32LE(&eocd, cdOffset)
        appendUInt16LE(&eocd, 0)
        zip.append(eocd)
        return zip
    }

    private static func appendUInt16LE(_ data: inout Data, _ value: UInt16) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
    }

    private static func appendUInt32LE(_ data: inout Data, _ value: UInt32) {
        data.append(UInt8(value & 0xFF))
        data.append(UInt8((value >> 8) & 0xFF))
        data.append(UInt8((value >> 16) & 0xFF))
        data.append(UInt8((value >> 24) & 0xFF))
    }

    // MARK: - Hex Dump

    private static func testHexDumpModel() {
        let sample = Data("Hello\0World!12345678".utf8)
        let slice = HexDumpModel.formatSlice(sample, pageIndex: 1, pageSize: 16, totalBytes: 64)
        check("Hex slice produces 2 rows for 20 bytes", slice.rows.count == 2)
        check("Hex slice page offset starts at 0x00000010", slice.rows[0].offsetLabel == "00000010")
        check("Hex slice replaces NUL byte with dot in ASCII", slice.rows[0].ascii.hasPrefix("Hello.World!"))
        check("Hex total pages computed", slice.totalPages == 4)
        check("POSIX permissions formatted", HexDumpModel.formatPOSIXPermissions(0o755) == "rwxr-xr-x (755)")
        check("Mach-O magic detected",
              HexDumpModel.magicDescription(for: Data([0xCF, 0xFA, 0xED, 0xFE]))?.contains("Mach-O") == true)
    }

    // MARK: - SQLite Inspector

    private static func testSQLitePreviewModel() {
        let dir = FileManager.default.temporaryDirectory
            .appending(path: "valcast-preview-test-\(UUID().uuidString)", directoryHint: .isDirectory)
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }

        let dbURL = dir.appending(path: "sample.sqlite")
        var db: OpaquePointer?
        guard sqlite3_open(dbURL.path, &db) == SQLITE_OK, let handle = db else {
            check("SQLite fixture created", false)
            return
        }
        let setupSQL = """
            CREATE TABLE users (id INTEGER PRIMARY KEY, name TEXT, score REAL, note TEXT);
            INSERT INTO users (name, score, note) VALUES ('Ada', 99.5, 'Pioneer');
            INSERT INTO users (name, score, note) VALUES ('Alan', 98.0, NULL);
            """
        sqlite3_exec(handle, setupSQL, nil, nil, nil)
        sqlite3_close(handle)

        let doc = SQLitePreviewModel.inspect(databaseURL: dbURL)
        check("SQLite opened read-only with no error", doc.errorMessage == nil)
        check("SQLite listed users table with 2 rows",
              doc.tables.count == 1 && doc.tables[0].name == "users" && doc.tables[0].rowCount == 2)
        check("SQLite initial page decoded columns and NULL",
              doc.initialPage?.columns == ["id", "name", "score", "note"]
              && doc.initialPage?.rows.count == 2
              && doc.initialPage?.rows[1].values[3] == "NULL")
    }

    // MARK: - Finder Space Policy

    private static func testFinderSpacePolicy() {
        check(
            "Intercepts unmodified Space when Finder is frontmost",
            FinderSpacePolicy.shouldInterceptKeyDown(
                keyCode: FinderSpacePolicy.spaceKeyCode,
                modifierFlags: 0,
                isAutoRepeat: false,
                isFinderFrontmost: true
            )
        )
        check(
            "Ignores Space when another app is frontmost",
            !FinderSpacePolicy.shouldInterceptKeyDown(
                keyCode: FinderSpacePolicy.spaceKeyCode,
                modifierFlags: 0,
                isAutoRepeat: false,
                isFinderFrontmost: false
            )
        )
        check(
            "Ignores modified Space (Cmd+Space, Shift+Space)",
            !FinderSpacePolicy.shouldInterceptKeyDown(
                keyCode: FinderSpacePolicy.spaceKeyCode,
                modifierFlags: 1 << 20,
                isAutoRepeat: false,
                isFinderFrontmost: true
            )
                && !FinderSpacePolicy.shouldInterceptKeyDown(
                    keyCode: FinderSpacePolicy.spaceKeyCode,
                    modifierFlags: 1 << 17,
                    isAutoRepeat: false,
                    isFinderFrontmost: true
                )
        )
        check(
            "Ignores auto-repeated Space and non-Space keys",
            !FinderSpacePolicy.shouldInterceptKeyDown(
                keyCode: FinderSpacePolicy.spaceKeyCode,
                modifierFlags: 0,
                isAutoRepeat: true,
                isFinderFrontmost: true
            )
                && !FinderSpacePolicy.shouldInterceptKeyDown(
                    keyCode: 36,
                    modifierFlags: 0,
                    isAutoRepeat: false,
                    isFinderFrontmost: true
                )
        )
        check(
            "Blocks text editing and control roles in Finder",
            FinderSpacePolicy.isEditableOrControlRole("AXTextField", subrole: nil)
                && FinderSpacePolicy.isEditableOrControlRole("AXGroup", subrole: "AXSearchField")
                && FinderSpacePolicy.isEditableOrControlRole("AXButton", subrole: nil)
                && !FinderSpacePolicy.isEditableOrControlRole("AXOutline", subrole: nil)
        )
        check(
            "Blocks modal sheets and dialogs",
            FinderSpacePolicy.isModalWindowSubrole("AXDialog")
                && FinderSpacePolicy.isModalWindowSubrole("AXSheet")
                && !FinderSpacePolicy.isModalWindowSubrole("AXStandardWindow")
        )
    }
}
