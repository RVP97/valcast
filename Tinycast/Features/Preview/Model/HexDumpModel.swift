import Foundation

struct HexDumpRow: Identifiable, Equatable, Sendable {
    let offset: Int64
    let offsetLabel: String
    let hexLeft: String
    let hexRight: String
    let ascii: String

    var id: Int64 { offset }
}

struct HexDumpSlice: Equatable, Sendable {
    let rows: [HexDumpRow]
    let pageIndex: Int
    let pageSize: Int
    let totalBytes: Int64
    let sliceByteCount: Int

    var totalPages: Int {
        guard totalBytes > 0, pageSize > 0 else { return 1 }
        return Int((totalBytes + Int64(pageSize) - 1) / Int64(pageSize))
    }

    var startOffset: Int64 { Int64(pageIndex) * Int64(pageSize) }
    var endOffset: Int64 { startOffset + Int64(sliceByteCount) }
}

/// Formats bounded byte slices into 16-byte hex/ASCII rows, POSIX permission masks, and file magic.
enum HexDumpModel {
    private static let hexDigits: [UInt8] = Array("0123456789ABCDEF".utf8)

    static func formatSlice(
        _ data: Data,
        pageIndex: Int = 0,
        pageSize: Int = FilePreviewLimits.hexPageBytes,
        totalBytes: Int64? = nil
    ) -> HexDumpSlice {
        let total = totalBytes ?? Int64(data.count)
        let baseOffset = Int64(pageIndex) * Int64(pageSize)
        let bytes = Array(data)
        var rows: [HexDumpRow] = []
        rows.reserveCapacity((bytes.count + 15) / 16)

        var cursor = 0
        while cursor < bytes.count {
            let rowEnd = min(cursor + 16, bytes.count)
            let rowOffset = baseOffset + Int64(cursor)
            let offsetLabel = formatOffset(rowOffset)

            var left = ""
            var right = ""
            var ascii = ""
            left.reserveCapacity(23)
            right.reserveCapacity(23)
            ascii.reserveCapacity(16)

            for i in 0..<16 {
                if cursor + i < rowEnd {
                    let b = bytes[cursor + i]
                    let pair = formatHexByte(b)
                    if i < 8 {
                        if !left.isEmpty { left.append(" ") }
                        left.append(pair)
                    } else {
                        if !right.isEmpty { right.append(" ") }
                        right.append(pair)
                    }
                    if b >= 0x20 && b <= 0x7E {
                        ascii.append(Character(UnicodeScalar(b)))
                    } else {
                        ascii.append(".")
                    }
                } else {
                    if i < 8 {
                        if !left.isEmpty { left.append(" ") }
                        left.append("  ")
                    } else {
                        if !right.isEmpty { right.append(" ") }
                        right.append("  ")
                    }
                    ascii.append(" ")
                }
            }

            rows.append(
                HexDumpRow(
                    offset: rowOffset, offsetLabel: offsetLabel,
                    hexLeft: left, hexRight: right, ascii: ascii))
            cursor += 16
        }

        return HexDumpSlice(
            rows: rows, pageIndex: pageIndex, pageSize: pageSize,
            totalBytes: total, sliceByteCount: bytes.count)
    }

    static func formatOffset(_ offset: Int64) -> String {
        let hex = String(max(0, offset), radix: 16, uppercase: true)
        if hex.count >= 8 { return hex }
        return String(repeating: "0", count: 8 - hex.count) + hex
    }

    static func formatHexByte(_ byte: UInt8) -> String {
        let hi = hexDigits[Int(byte >> 4)]
        let lo = hexDigits[Int(byte & 0x0F)]
        return String(bytes: [hi, lo], encoding: .ascii) ?? "00"
    }

    static func formatByteCount(_ bytes: Int64) -> String {
        ByteCountFormatter.string(fromByteCount: max(0, bytes), countStyle: .file)
    }

    static func formatPOSIXPermissions(_ mode: Int) -> String {
        let bits = mode & 0o777
        let chars: [(Int, Character)] = [
            (0o400, "r"), (0o200, "w"), (0o100, "x"),
            (0o040, "r"), (0o020, "w"), (0o010, "x"),
            (0o004, "r"), (0o002, "w"), (0o001, "x")
        ]
        let symbolic = String(chars.map { (bits & $0.0) != 0 ? $0.1 : "-" })
        let octal = String(bits, radix: 8)
        let paddedOctal = String(repeating: "0", count: max(0, 3 - octal.count)) + octal
        return "\(symbolic) (\(paddedOctal))"
    }

    static func magicDescription(for header: Data) -> String? {
        guard header.count >= 4 else { return nil }
        if PreviewFileKind.matchesPrefix(header, bytes: [0xCF, 0xFA, 0xED, 0xFE]) {
            return "Mach-O 64-bit little-endian binary"
        }
        if PreviewFileKind.matchesPrefix(header, bytes: [0xCA, 0xFE, 0xBA, 0xBE]) {
            return "Mach-O Universal / Java Class"
        }
        if PreviewFileKind.matchesPrefix(header, bytes: [0x7F, 0x45, 0x4C, 0x46]) {
            return "ELF Executable"
        }
        if PreviewFileKind.matchesPrefix(header, bytes: [0x00, 0x61, 0x73, 0x6D]) {
            return "WebAssembly Module (WASM)"
        }
        if PreviewFileKind.matchesPrefix(header, ascii: "SQLite format 3\0") {
            return "SQLite 3 Database"
        }
        if PreviewFileKind.matchesPrefix(header, ascii: "bplist00") {
            return "Apple Binary Property List"
        }
        if PreviewFileKind.matchesPrefix(header, ascii: "%PDF-") {
            return "PDF Document"
        }
        if PreviewFileKind.matchesPrefix(header, bytes: [0x89, 0x50, 0x4E, 0x47]) {
            return "PNG Image"
        }
        if PreviewFileKind.matchesPrefix(header, bytes: [0xFF, 0xD8, 0xFF]) {
            return "JPEG Image"
        }
        if PreviewFileKind.matchesPrefix(header, ascii: "GIF89a")
            || PreviewFileKind.matchesPrefix(header, ascii: "GIF87a")
        {
            return "GIF Image"
        }
        if PreviewFileKind.matchesPrefix(header, bytes: [0x50, 0x4B, 0x03, 0x04]) {
            return "ZIP Archive Container"
        }
        if PreviewFileKind.matchesPrefix(header, bytes: [0x1F, 0x8B]) {
            return "Gzip Compressed Stream"
        }
        if PreviewFileKind.matchesPrefix(header, bytes: [0xFD, 0x37, 0x7A, 0x58, 0x5A, 0x00]) {
            return "XZ Compressed Stream"
        }
        if PreviewFileKind.matchesPrefix(header, ascii: "OTTO") {
            return "OpenType Font (CFF)"
        }
        if PreviewFileKind.matchesPrefix(header, ascii: "wOF2") {
            return "WOFF2 Web Font"
        }
        if PreviewFileKind.matchesPrefix(header, ascii: "fLaC") {
            return "FLAC Lossless Audio"
        }
        return nil
    }
}
