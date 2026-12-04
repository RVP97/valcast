import Foundation

struct ArchiveEntry: Identifiable, Equatable, Sendable {
    let path: String
    let isDirectory: Bool
    let uncompressedSize: Int64
    let compressedSize: Int64?

    var id: String { path }

    var name: String {
        let clean = path.hasSuffix("/") ? String(path.dropLast()) : path
        return (clean as NSString).lastPathComponent
    }
}

struct ArchiveTreeNode: Identifiable, Equatable, Sendable {
    let id: String
    let name: String
    let fullPath: String
    let isDirectory: Bool
    let uncompressedSize: Int64
    let compressedSize: Int64?
    let children: [ArchiveTreeNode]

    var fileCount: Int {
        if !isDirectory { return 1 }
        return children.reduce(0) { $0 + $1.fileCount }
    }
}

struct ArchiveInspectionDocument: Equatable, Sendable {
    let format: ArchiveFormat
    let entries: [ArchiveEntry]
    let rootNodes: [ArchiveTreeNode]
    let totalUncompressedBytes: Int64
    let totalCompressedBytes: Int64?
    let fileCount: Int
    let directoryCount: Int
    let isTruncated: Bool
    let errorMessage: String?

    var compressionRatioPercent: Int? {
        guard let compressed = totalCompressedBytes, totalUncompressedBytes > 0 else { return nil }
        let ratio = (1.0 - (Double(compressed) / Double(totalUncompressedBytes))) * 100.0
        return max(0, min(100, Int(ratio.rounded())))
    }
}

/// Pure-Swift ZIP central-directory parser and tar/7z listing normalizer; never extracts bytes.
enum ArchiveInspectorModel {
    static func buildDocument(
        format: ArchiveFormat,
        entries: [ArchiveEntry],
        isTruncated: Bool = false,
        errorMessage: String? = nil
    ) -> ArchiveInspectionDocument {
        let limited = entries.count > FilePreviewLimits.maxArchiveEntries
            ? Array(entries.prefix(FilePreviewLimits.maxArchiveEntries))
            : entries
        let truncated = isTruncated || entries.count > FilePreviewLimits.maxArchiveEntries

        var fileCount = 0
        var dirCount = 0
        var totalUncompressed: Int64 = 0
        var totalCompressed: Int64 = 0
        var hasCompressedSizes = false

        for entry in limited {
            if entry.isDirectory {
                dirCount += 1
            } else {
                fileCount += 1
                totalUncompressed += max(0, entry.uncompressedSize)
                if let comp = entry.compressedSize {
                    totalCompressed += max(0, comp)
                    hasCompressedSizes = true
                }
            }
        }

        let (tree, treeTruncated) = buildBoundedTree(from: limited)
        return ArchiveInspectionDocument(
            format: format,
            entries: limited,
            rootNodes: tree,
            totalUncompressedBytes: totalUncompressed,
            totalCompressedBytes: hasCompressedSizes ? totalCompressed : nil,
            fileCount: fileCount,
            directoryCount: dirCount,
            isTruncated: truncated || treeTruncated,
            errorMessage: errorMessage)
    }

    static func filterTree(_ nodes: [ArchiveTreeNode], query: String) -> [ArchiveTreeNode] {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return nodes }
        return nodes.compactMap { filterNode($0, needle: needle) }
    }

    private static func filterNode(_ node: ArchiveTreeNode, needle: String) -> ArchiveTreeNode? {
        if node.name.localizedCaseInsensitiveContains(needle) {
            return node
        }
        guard node.isDirectory else { return nil }
        let matched = node.children.compactMap { filterNode($0, needle: needle) }
        guard !matched.isEmpty else { return nil }
        return ArchiveTreeNode(
            id: node.id, name: node.name, fullPath: node.fullPath, isDirectory: true,
            uncompressedSize: node.uncompressedSize, compressedSize: node.compressedSize,
            children: matched)
    }

    /// Reads the ZIP End of Central Directory and entry headers directly from a file handle or buffer.
    static func parseZipCentralDirectory(from data: Data) -> [ArchiveEntry]? {
        guard data.count >= 22 else { return nil }
        let eocdSig: [UInt8] = [0x50, 0x4B, 0x05, 0x06]
        let searchLimit = min(data.count, 65_557)
        let searchStart = data.count - searchLimit

        var eocdOffset: Int?
        for offset in stride(from: data.count - 22, through: searchStart, by: -1) {
            if data[offset] == eocdSig[0], data[offset + 1] == eocdSig[1],
               data[offset + 2] == eocdSig[2], data[offset + 3] == eocdSig[3]
            {
                eocdOffset = offset
                break
            }
        }
        guard let eocd = eocdOffset else { return nil }

        let cdSize = Int(readUInt32LE(data, at: eocd + 12))
        let cdOffset = Int(readUInt32LE(data, at: eocd + 16))
        guard cdOffset >= 0, cdSize >= 0, cdOffset + cdSize <= data.count else { return nil }
        return parseCentralDirectorySlice(data, offset: cdOffset, size: cdSize)
    }

    static func parseCentralDirectorySlice(
        _ data: Data,
        offset: Int,
        size: Int,
        maxEntries: Int = FilePreviewLimits.maxArchiveEntries
    ) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        var cursor = offset
        let end = min(data.count, offset + size)

        while cursor + 46 <= end && entries.count < maxEntries {
            guard data[cursor] == 0x50, data[cursor + 1] == 0x4B,
                  data[cursor + 2] == 0x01, data[cursor + 3] == 0x02
            else { break }

            let compressed = Int64(readUInt32LE(data, at: cursor + 20))
            let uncompressed = Int64(readUInt32LE(data, at: cursor + 24))
            let nameLen = Int(readUInt16LE(data, at: cursor + 28))
            let extraLen = Int(readUInt16LE(data, at: cursor + 30))
            let commentLen = Int(readUInt16LE(data, at: cursor + 32))

            let nameStart = cursor + 46
            let nameEnd = nameStart + nameLen
            guard nameEnd <= end else { break }

            let nameData = data.subdata(in: nameStart..<nameEnd)
            let path = String(data: nameData, encoding: .utf8)
                ?? String(data: nameData, encoding: .isoLatin1)
                ?? ""
            let isDir = path.hasSuffix("/")
            if !path.isEmpty {
                entries.append(
                    ArchiveEntry(
                        path: path, isDirectory: isDir, uncompressedSize: uncompressed,
                        compressedSize: compressed))
            }
            cursor = nameEnd + extraLen + commentLen
        }
        return entries
    }

    /// Parses BSD `tar -tvf` lines (`-rw-r--r-- 0 user group 1234 Jan 1 00:00 path/to/file`).
    static func parseTarVerboseOutput(_ output: String) -> [ArchiveEntry] {
        var entries: [ArchiveEntry] = []
        for rawLine in output.split(whereSeparator: \.isNewline) {
            let line = String(rawLine)
            guard !line.isEmpty else { continue }
            let isDir = line.hasPrefix("d")
            let tokens = line.split(maxSplits: 8, omittingEmptySubsequences: true) {
                $0 == " " || $0 == "\t"
            }
            guard tokens.count >= 9 else { continue }
            let size = Int64(tokens[4]) ?? 0
            var path = String(tokens[8])
            if let arrow = path.range(of: " -> ") {
                path = String(path[..<arrow.lowerBound])
            }
            if path.hasPrefix("./") { path = String(path.dropFirst(2)) }
            guard !path.isEmpty, path != "." else { continue }
            entries.append(
                ArchiveEntry(
                    path: path, isDirectory: isDir || path.hasSuffix("/"),
                    uncompressedSize: size, compressedSize: nil))
        }
        return entries
    }

    static let maxTreeDepth = 64
    static let maxTreeNodes = 20_000

    static func buildTree(from entries: [ArchiveEntry]) -> [ArchiveTreeNode] {
        buildBoundedTree(from: entries).nodes
    }

    static func buildBoundedTree(
        from entries: [ArchiveEntry]
    ) -> (nodes: [ArchiveTreeNode], truncated: Bool) {
        final class Builder {
            var id: String
            var name: String
            var fullPath: String
            var isDirectory: Bool
            var uncompressedSize: Int64 = 0
            var compressedSize: Int64?
            var children: [String: Builder] = [:]

            init(id: String, name: String, fullPath: String, isDirectory: Bool) {
                self.id = id
                self.name = name
                self.fullPath = fullPath
                self.isDirectory = isDirectory
            }

            func freeze() -> ArchiveTreeNode {
                let frozenChildren = children.values
                    .map { $0.freeze() }
                    .sorted { lhs, rhs in
                        if lhs.isDirectory != rhs.isDirectory { return lhs.isDirectory }
                        return lhs.name.localizedStandardCompare(rhs.name) == .orderedAscending
                    }
                let size = isDirectory
                    ? frozenChildren.reduce(0) { $0 + $1.uncompressedSize }
                    : uncompressedSize
                let comp: Int64?
                if isDirectory {
                    let known = frozenChildren.compactMap(\.compressedSize)
                    comp = known.isEmpty ? nil : known.reduce(0, +)
                } else {
                    comp = compressedSize
                }
                return ArchiveTreeNode(
                    id: id, name: name, fullPath: fullPath, isDirectory: isDirectory,
                    uncompressedSize: size, compressedSize: comp, children: frozenChildren)
            }
        }

        let root = Builder(id: "", name: "", fullPath: "", isDirectory: true)
        var totalNodes = 0
        var truncated = false
        for entry in entries {
            let clean = entry.path.trimmingCharacters(in: CharacterSet(charactersIn: "/"))
            guard !clean.isEmpty else { continue }
            let rawParts = clean.split(separator: "/")
            if rawParts.count > maxTreeDepth {
                truncated = true
            }
            let parts = rawParts.prefix(maxTreeDepth).map(String.init)
            var current = root
            for (index, part) in parts.enumerated() {
                let isLast = index == parts.count - 1
                let dirFlag = !isLast || entry.isDirectory
                if let existing = current.children[part] {
                    if !isLast { existing.isDirectory = true }
                    current = existing
                } else {
                    if totalNodes >= maxTreeNodes {
                        truncated = true
                        break
                    }
                    totalNodes += 1
                    let childPath = current.fullPath.isEmpty ? part : "\(current.fullPath)/\(part)"
                    let child = Builder(
                        id: "\(totalNodes):\(part)", name: part, fullPath: childPath,
                        isDirectory: dirFlag)
                    current.children[part] = child
                    current = child
                }
                if isLast && !entry.isDirectory {
                    current.uncompressedSize = entry.uncompressedSize
                    current.compressedSize = entry.compressedSize
                }
            }
        }
        return (root.freeze().children, truncated)
    }

    static func readUInt16LE(_ data: Data, at offset: Int) -> UInt16 {
        UInt16(data[offset]) | (UInt16(data[offset + 1]) << 8)
    }

    static func readUInt32LE(_ data: Data, at offset: Int) -> UInt32 {
        UInt32(data[offset])
            | (UInt32(data[offset + 1]) << 8)
            | (UInt32(data[offset + 2]) << 16)
            | (UInt32(data[offset + 3]) << 24)
    }
}
