import Foundation

enum StructuredValue: Equatable, Sendable {
    case object([StructuredNode])
    case array([StructuredNode])
    case string(String)
    case number(String)
    case bool(Bool)
    case date(String)
    case data(Int)
    case null

    var typeBadge: String {
        switch self {
        case .object: "Object"
        case .array: "Array"
        case .string: "String"
        case .number: "Number"
        case .bool: "Bool"
        case .date: "Date"
        case .data: "Data"
        case .null: "Null"
        }
    }

    var children: [StructuredNode]? {
        switch self {
        case .object(let children), .array(let children): children
        default: nil
        }
    }

    var scalarPreview: String {
        switch self {
        case .object(let items):
            String(localized: "\(items.count) keys")
        case .array(let items):
            String(localized: "\(items.count) items")
        case .string(let text): text
        case .number(let num): num
        case .bool(let flag): flag ? "true" : "false"
        case .date(let iso): iso
        case .data(let byteCount): HexDumpModel.formatByteCount(Int64(byteCount))
        case .null: "null"
        }
    }
}

struct StructuredNode: Identifiable, Equatable, Sendable {
    let id: String
    let key: String
    let path: String
    let value: StructuredValue

    var isContainer: Bool { value.children != nil }

    var copyableValue: String {
        switch value {
        case .string(let text): text
        case .number(let num): num
        case .bool(let flag): flag ? "true" : "false"
        case .date(let iso): iso
        case .null: "null"
        case .data(let bytes): "<\(bytes) bytes>"
        case .object, .array:
            StructuredDataTree.prettyJSON(from: self)
        }
    }
}

struct StructuredDataDocument: Equatable, Sendable {
    let format: StructuredDataFormat
    let root: StructuredNode?
    let prettySource: String
    let parseError: String?
    let nodeCount: Int
    let isTruncated: Bool
    let totalByteCount: Int64
}

/// Parses JSON, JSON5/JSONC, YAML, TOML, XML, and binary/XML plists into an inspectable tree.
enum StructuredDataTree {
    static func parse(
        data: Data,
        format: StructuredDataFormat,
        isTruncated: Bool = false,
        totalByteCount: Int64 = 0
    ) -> StructuredDataDocument {
        let total = totalByteCount > 0 ? totalByteCount : Int64(data.count)
        switch format {
        case .json:
            return parseJSON(data: data, format: .json, stripComments: false, isTruncated: isTruncated, total: total)
        case .json5:
            return parseJSON(data: data, format: .json5, stripComments: true, isTruncated: isTruncated, total: total)
        case .plist:
            return parsePlist(data: data, isTruncated: isTruncated, total: total)
        case .xml:
            return parseXML(data: data, isTruncated: isTruncated, total: total)
        case .yaml:
            return parseYAML(data: data, isTruncated: isTruncated, total: total)
        case .toml:
            return parseTOML(data: data, isTruncated: isTruncated, total: total)
        }
    }

    static func filter(_ node: StructuredNode, query: String) -> StructuredNode? {
        let needle = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !needle.isEmpty else { return node }
        let selfMatches = node.key.localizedCaseInsensitiveContains(needle)
            || (!node.isContainer && node.value.scalarPreview.localizedCaseInsensitiveContains(needle))

        switch node.value {
        case .object(let children):
            if selfMatches { return node }
            let matched = children.compactMap { filter($0, query: needle) }
            guard !matched.isEmpty else { return nil }
            return StructuredNode(id: node.id, key: node.key, path: node.path, value: .object(matched))
        case .array(let children):
            if selfMatches { return node }
            let matched = children.compactMap { filter($0, query: needle) }
            guard !matched.isEmpty else { return nil }
            return StructuredNode(id: node.id, key: node.key, path: node.path, value: .array(matched))
        default:
            return selfMatches ? node : nil
        }
    }

    static func stripJSON5CommentsAndTrailingCommas(_ source: String) -> String {
        var output = ""
        output.reserveCapacity(source.count)
        var index = source.startIndex
        var inString = false
        var quoteChar: Character = "\""

        while index < source.endIndex {
            let ch = source[index]
            if inString {
                output.append(ch)
                if ch == "\\" {
                    let next = source.index(after: index)
                    if next < source.endIndex {
                        output.append(source[next])
                        index = source.index(after: next)
                        continue
                    }
                } else if ch == quoteChar {
                    inString = false
                }
                index = source.index(after: index)
                continue
            }

            if ch == "\"" || ch == "'" {
                inString = true
                quoteChar = ch
                output.append("\"")
                index = source.index(after: index)
                continue
            }

            if source[index...].hasPrefix("//") {
                while index < source.endIndex && source[index] != "\n" {
                    index = source.index(after: index)
                }
                continue
            }

            if source[index...].hasPrefix("/*") {
                index = source.index(index, offsetBy: 2)
                while index < source.endIndex {
                    if source[index...].hasPrefix("*/") {
                        index = source.index(index, offsetBy: 2)
                        break
                    }
                    index = source.index(after: index)
                }
                continue
            }

            output.append(ch)
            index = source.index(after: index)
        }

        // Remove trailing commas immediately before `]` or `}` outside strings.
        var cleaned = ""
        cleaned.reserveCapacity(output.count)
        let chars = Array(output)
        var i = 0
        var inside = false
        while i < chars.count {
            let ch = chars[i]
            if inside {
                cleaned.append(ch)
                if ch == "\\" && i + 1 < chars.count {
                    cleaned.append(chars[i + 1])
                    i += 2
                    continue
                }
                if ch == "\"" { inside = false }
                i += 1
                continue
            }
            if ch == "\"" {
                inside = true
                cleaned.append(ch)
                i += 1
                continue
            }
            if ch == "," {
                var look = i + 1
                while look < chars.count && chars[look].isWhitespace { look += 1 }
                if look < chars.count && (chars[look] == "}" || chars[look] == "]") {
                    i += 1
                    continue
                }
            }
            cleaned.append(ch)
            i += 1
        }
        return cleaned
    }

    static func prettyJSON(from node: StructuredNode) -> String {
        let obj = toJSONObject(node.value)
        guard JSONSerialization.isValidJSONObject(obj),
              let data = try? JSONSerialization.data(
                withJSONObject: obj, options: [.prettyPrinted, .sortedKeys]),
              let text = String(data: data, encoding: .utf8)
        else { return node.value.scalarPreview }
        return text
    }

    private static func toJSONObject(_ value: StructuredValue) -> Any {
        switch value {
        case .object(let children):
            var dict: [String: Any] = [:]
            for child in children { dict[child.key] = toJSONObject(child.value) }
            return dict
        case .array(let children):
            return children.map { toJSONObject($0.value) }
        case .string(let s): return s
        case .number(let n): return Double(n) ?? n
        case .bool(let b): return b
        case .date(let d): return d
        case .data(let bytes): return "<\(bytes) bytes>"
        case .null: return NSNull()
        }
    }

    private static func parseJSON(
        data: Data,
        format: StructuredDataFormat,
        stripComments: Bool,
        isTruncated: Bool,
        total: Int64
    ) -> StructuredDataDocument {
        let rawText = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let candidateData: Data
        if stripComments {
            candidateData = Data(stripJSON5CommentsAndTrailingCommas(rawText).utf8)
        } else {
            candidateData = data
        }

        do {
            let object = try JSONSerialization.jsonObject(
                with: candidateData, options: [.fragmentsAllowed])
            var count = 0
            let root = buildNode(
                key: "$", path: "$", from: object, nodeCount: &count,
                limit: FilePreviewLimits.maxStructuredNodes)
            let pretty: String
            if JSONSerialization.isValidJSONObject(object),
               let prettyData = try? JSONSerialization.data(
                withJSONObject: object, options: [.prettyPrinted, .sortedKeys]),
               let formatted = String(data: prettyData, encoding: .utf8)
            {
                pretty = formatted
            } else {
                pretty = rawText
            }
            return StructuredDataDocument(
                format: format, root: root, prettySource: pretty, parseError: nil,
                nodeCount: count, isTruncated: isTruncated, totalByteCount: total)
        } catch {
            return StructuredDataDocument(
                format: format, root: nil, prettySource: rawText,
                parseError: error.localizedDescription, nodeCount: 0,
                isTruncated: isTruncated, totalByteCount: total)
        }
    }

    private static func parsePlist(
        data: Data,
        isTruncated: Bool,
        total: Int64
    ) -> StructuredDataDocument {
        do {
            var plistFormat: PropertyListSerialization.PropertyListFormat = .xml
            let object = try PropertyListSerialization.propertyList(
                from: data, options: [], format: &plistFormat)
            var count = 0
            let root = buildNode(
                key: "Root", path: "$", from: object, nodeCount: &count,
                limit: FilePreviewLimits.maxStructuredNodes)
            let pretty: String
            if let xmlData = try? PropertyListSerialization.data(
                fromPropertyList: object, format: .xml, options: 0),
               let xmlText = String(data: xmlData, encoding: .utf8)
            {
                pretty = xmlText
            } else {
                pretty = String(decoding: data, as: UTF8.self)
            }
            return StructuredDataDocument(
                format: .plist, root: root, prettySource: pretty, parseError: nil,
                nodeCount: count, isTruncated: isTruncated, totalByteCount: total)
        } catch {
            let fallback = String(data: data, encoding: .utf8) ?? ""
            return StructuredDataDocument(
                format: .plist, root: nil, prettySource: fallback,
                parseError: error.localizedDescription, nodeCount: 0,
                isTruncated: isTruncated, totalByteCount: total)
        }
    }

    private static func parseXML(
        data: Data,
        isTruncated: Bool,
        total: Int64
    ) -> StructuredDataDocument {
        let rawText = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let builder = XMLTreeBuilder(limit: FilePreviewLimits.maxStructuredNodes)
        let parser = XMLParser(data: data)
        parser.delegate = builder
        if parser.parse(), let root = builder.root {
            return StructuredDataDocument(
                format: .xml, root: root, prettySource: rawText, parseError: nil,
                nodeCount: builder.nodeCount, isTruncated: isTruncated, totalByteCount: total)
        }
        return StructuredDataDocument(
            format: .xml, root: nil, prettySource: rawText,
            parseError: parser.parserError?.localizedDescription, nodeCount: 0,
            isTruncated: isTruncated, totalByteCount: total)
    }

    private static func parseYAML(
        data: Data,
        isTruncated: Bool,
        total: Int64
    ) -> StructuredDataDocument {
        let rawText = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let lines = rawText.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var lineIndex = 0
        var count = 0
        let children = parseYAMLBlock(
            lines: lines, index: &lineIndex, baseIndent: -1, parentPath: "$",
            nodeCount: &count, limit: FilePreviewLimits.maxStructuredNodes)
        let rootValue: StructuredValue = children.allSatisfy({ $0.key.hasPrefix("[") })
            ? .array(children) : .object(children)
        let root = children.isEmpty
            ? nil : StructuredNode(id: "$", key: "$", path: "$", value: rootValue)
        return StructuredDataDocument(
            format: .yaml, root: root, prettySource: rawText, parseError: nil,
            nodeCount: count, isTruncated: isTruncated, totalByteCount: total)
    }

    private static func parseYAMLBlock(
        lines: [String],
        index: inout Int,
        baseIndent: Int,
        parentPath: String,
        nodeCount: inout Int,
        limit: Int
    ) -> [StructuredNode] {
        var nodes: [StructuredNode] = []
        var seqIndex = 0

        while index < lines.count && nodeCount < limit {
            let raw = lines[index]
            let stripped = stripInlineComment(raw)
            let trimmed = stripped.trimmingCharacters(in: .whitespaces)
            if trimmed.isEmpty || trimmed == "---" || trimmed == "..." {
                index += 1
                continue
            }
            let indent = raw.prefix { $0 == " " }.count
            if indent <= baseIndent { break }

            if trimmed.hasPrefix("- ") || trimmed == "-" {
                let itemKey = "[\(seqIndex)]"
                let itemPath = "\(parentPath)\(itemKey)"
                seqIndex += 1
                let rest = trimmed == "-" ? "" : String(trimmed.dropFirst(2)).trimmingCharacters(in: .whitespaces)
                index += 1
                nodeCount += 1
                if rest.isEmpty {
                    let sub = parseYAMLBlock(
                        lines: lines, index: &index, baseIndent: indent, parentPath: itemPath,
                        nodeCount: &nodeCount, limit: limit)
                    nodes.append(StructuredNode(id: itemPath, key: itemKey, path: itemPath, value: .object(sub)))
                } else if let (k, v) = splitYAMLKeyValue(rest) {
                    var sub: [StructuredNode] = []
                    let firstPath = "\(itemPath).\(k)"
                    sub.append(StructuredNode(id: firstPath, key: k, path: firstPath, value: parseYAMLScalar(v)))
                    nodeCount += 1
                    let extra = parseYAMLBlock(
                        lines: lines, index: &index, baseIndent: indent, parentPath: itemPath,
                        nodeCount: &nodeCount, limit: limit)
                    sub.append(contentsOf: extra)
                    nodes.append(StructuredNode(id: itemPath, key: itemKey, path: itemPath, value: .object(sub)))
                } else {
                    nodes.append(StructuredNode(id: itemPath, key: itemKey, path: itemPath, value: parseYAMLScalar(rest)))
                }
                continue
            }

            if let (key, rest) = splitYAMLKeyValue(trimmed) {
                let path = "\(parentPath).\(key)"
                index += 1
                nodeCount += 1
                if rest.isEmpty || rest == "|" || rest == ">" || rest == "|-" || rest == ">-" {
                    if rest.hasPrefix("|") || rest.hasPrefix(">") {
                        var blockLines: [String] = []
                        while index < lines.count {
                            let next = lines[index]
                            if next.trimmingCharacters(in: .whitespaces).isEmpty {
                                blockLines.append("")
                                index += 1
                                continue
                            }
                            let nextIndent = next.prefix { $0 == " " }.count
                            if nextIndent <= indent { break }
                            blockLines.append(String(next.dropFirst(min(nextIndent, indent + 2))))
                            index += 1
                        }
                        let joined = blockLines.joined(separator: rest.hasPrefix(">") ? " " : "\n")
                            .trimmingCharacters(in: .whitespacesAndNewlines)
                        nodes.append(StructuredNode(id: path, key: key, path: path, value: .string(joined)))
                    } else {
                        let sub = parseYAMLBlock(
                            lines: lines, index: &index, baseIndent: indent, parentPath: path,
                            nodeCount: &nodeCount, limit: limit)
                        let val: StructuredValue = sub.isEmpty
                            ? .null
                            : (sub.allSatisfy({ $0.key.hasPrefix("[") }) ? .array(sub) : .object(sub))
                        nodes.append(StructuredNode(id: path, key: key, path: path, value: val))
                    }
                } else {
                    nodes.append(
                        StructuredNode(
                            id: path, key: key, path: path,
                            value: parseYAMLInlineValue(rest, path: path, nodeCount: &nodeCount)))
                }
                continue
            }

            index += 1
        }
        return nodes
    }

    private static func splitYAMLKeyValue(_ line: String) -> (String, String)? {
        var inQuote: Character?
        for idx in line.indices {
            let ch = line[idx]
            if let q = inQuote {
                if ch == q { inQuote = nil }
                continue
            }
            if ch == "\"" || ch == "'" {
                inQuote = ch
                continue
            }
            if ch == ":" {
                let next = line.index(after: idx)
                if next == line.endIndex || line[next] == " " || line[next] == "\t" {
                    let key = String(line[..<idx])
                        .trimmingCharacters(in: .whitespaces)
                        .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
                    let value = String(line[next...]).trimmingCharacters(in: .whitespaces)
                    return key.isEmpty ? nil : (key, value)
                }
            }
        }
        return nil
    }

    private static func parseYAMLInlineValue(
        _ raw: String,
        path: String,
        nodeCount: inout Int
    ) -> StructuredValue {
        if raw.hasPrefix("[") && raw.hasSuffix("]") {
            let inner = String(raw.dropFirst().dropLast()).trimmingCharacters(in: .whitespaces)
            guard !inner.isEmpty else { return .array([]) }
            let parts = splitInlineCommaList(inner)
            let items = parts.enumerated().map { idx, part -> StructuredNode in
                nodeCount += 1
                let childPath = "\(path)[\(idx)]"
                return StructuredNode(
                    id: childPath, key: "[\(idx)]", path: childPath, value: parseYAMLScalar(part))
            }
            return .array(items)
        }
        return parseYAMLScalar(raw)
    }

    private static func parseYAMLScalar(_ raw: String) -> StructuredValue {
        let trimmed = raw.trimmingCharacters(in: .whitespaces)
        if trimmed.isEmpty || trimmed == "null" || trimmed == "~" { return .null }
        if (trimmed.hasPrefix("\"") && trimmed.hasSuffix("\""))
            || (trimmed.hasPrefix("'") && trimmed.hasSuffix("'"))
        {
            return .string(String(trimmed.dropFirst().dropLast()))
        }
        if trimmed == "true" { return .bool(true) }
        if trimmed == "false" { return .bool(false) }
        if Double(trimmed) != nil { return .number(trimmed) }
        return .string(trimmed)
    }

    private static func parseTOML(
        data: Data,
        isTruncated: Bool,
        total: Int64
    ) -> StructuredDataDocument {
        let rawText = String(data: data, encoding: .utf8) ?? String(decoding: data, as: UTF8.self)
        let lines = rawText.replacingOccurrences(of: "\r\n", with: "\n").components(separatedBy: "\n")
        var sections: [(name: String, entries: [StructuredNode])] = [("", [])]
        var currentSectionIndex = 0
        var count = 0

        for raw in lines where count < FilePreviewLimits.maxStructuredNodes {
            let line = stripInlineComment(raw).trimmingCharacters(in: .whitespaces)
            guard !line.isEmpty else { continue }
            if line.hasPrefix("[") && line.hasSuffix("]") {
                let header = line.trimmingCharacters(in: CharacterSet(charactersIn: "[] "))
                sections.append((header, []))
                currentSectionIndex = sections.count - 1
                count += 1
                continue
            }
            guard let eq = line.firstIndex(of: "=") else { continue }
            let key = String(line[..<eq]).trimmingCharacters(in: .whitespaces)
                .trimmingCharacters(in: CharacterSet(charactersIn: "\"'"))
            let valueText = String(line[line.index(after: eq)...]).trimmingCharacters(in: .whitespaces)
            guard !key.isEmpty else { continue }
            let sectionName = sections[currentSectionIndex].name
            let path = sectionName.isEmpty ? "$.\(key)" : "$.\(sectionName).\(key)"
            count += 1
            let val = parseYAMLInlineValue(valueText, path: path, nodeCount: &count)
            sections[currentSectionIndex].entries.append(
                StructuredNode(id: "\(path)#\(count)", key: key, path: path, value: val))
        }

        var topNodes: [StructuredNode] = []
        for (idx, section) in sections.enumerated() {
            if section.name.isEmpty {
                topNodes.append(contentsOf: section.entries)
            } else {
                let path = "$.\(section.name)"
                topNodes.append(
                    StructuredNode(
                        id: "\(path)#\(idx)", key: section.name, path: path,
                        value: .object(section.entries)))
            }
        }
        let root = topNodes.isEmpty
            ? nil : StructuredNode(id: "$", key: "$", path: "$", value: .object(topNodes))
        return StructuredDataDocument(
            format: .toml, root: root, prettySource: rawText, parseError: nil,
            nodeCount: count, isTruncated: isTruncated, totalByteCount: total)
    }

    private static func stripInlineComment(_ line: String) -> String {
        var inQuote: Character?
        for idx in line.indices {
            let ch = line[idx]
            if let q = inQuote {
                if ch == q { inQuote = nil }
                continue
            }
            if ch == "\"" || ch == "'" {
                inQuote = ch
            } else if ch == "#" {
                return String(line[..<idx])
            }
        }
        return line
    }

    private static func splitInlineCommaList(_ text: String) -> [String] {
        var parts: [String] = []
        var current = ""
        var inQuote: Character?
        for ch in text {
            if let q = inQuote {
                current.append(ch)
                if ch == q { inQuote = nil }
                continue
            }
            if ch == "\"" || ch == "'" {
                inQuote = ch
                current.append(ch)
            } else if ch == "," {
                parts.append(current.trimmingCharacters(in: .whitespaces))
                current = ""
            } else {
                current.append(ch)
            }
        }
        let last = current.trimmingCharacters(in: .whitespaces)
        if !last.isEmpty { parts.append(last) }
        return parts
    }

    private static func buildNode(
        key: String,
        path: String,
        from value: Any,
        nodeCount: inout Int,
        limit: Int
    ) -> StructuredNode {
        nodeCount += 1
        if value is NSNull {
            return StructuredNode(id: path, key: key, path: path, value: .null)
        }
        if let dict = value as? [String: Any] {
            let sortedKeys = dict.keys.sorted()
            var children: [StructuredNode] = []
            children.reserveCapacity(min(sortedKeys.count, max(0, limit - nodeCount)))
            for childKey in sortedKeys {
                if nodeCount >= limit { break }
                let childPath = path == "$" ? "$.\(childKey)" : "\(path).\(childKey)"
                if let childVal = dict[childKey] {
                    children.append(
                        buildNode(
                            key: childKey, path: childPath, from: childVal,
                            nodeCount: &nodeCount, limit: limit))
                }
            }
            return StructuredNode(id: path, key: key, path: path, value: .object(children))
        }
        if let array = value as? [Any] {
            var children: [StructuredNode] = []
            children.reserveCapacity(min(array.count, max(0, limit - nodeCount)))
            for (index, item) in array.enumerated() {
                if nodeCount >= limit { break }
                let childKey = "[\(index)]"
                let childPath = "\(path)\(childKey)"
                children.append(
                    buildNode(
                        key: childKey, path: childPath, from: item,
                        nodeCount: &nodeCount, limit: limit))
            }
            return StructuredNode(id: path, key: key, path: path, value: .array(children))
        }
        if let number = value as? NSNumber {
            if CFGetTypeID(number) == CFBooleanGetTypeID() {
                return StructuredNode(id: path, key: key, path: path, value: .bool(number.boolValue))
            }
            return StructuredNode(id: path, key: key, path: path, value: .number(number.stringValue))
        }
        if let text = value as? String {
            return StructuredNode(id: path, key: key, path: path, value: .string(text))
        }
        if let date = value as? Date {
            return StructuredNode(
                id: path, key: key, path: path, value: .date(date.ISO8601Format()))
        }
        if let data = value as? Data {
            return StructuredNode(id: path, key: key, path: path, value: .data(data.count))
        }
        return StructuredNode(id: path, key: key, path: path, value: .string(String(describing: value)))
    }
}

private final class XMLTreeBuilder: NSObject, XMLParserDelegate {
    private struct Frame {
        let name: String
        let path: String
        var children: [StructuredNode]
        var text: String
    }

    private let limit: Int
    private var stack: [Frame] = []
    private(set) var root: StructuredNode?
    private(set) var nodeCount = 0

    init(limit: Int) {
        self.limit = limit
    }

    func parser(
        _ parser: XMLParser,
        didStartElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?,
        attributes attributeDict: [String: String] = [:]
    ) {
        guard nodeCount < limit else { return }
        nodeCount += 1
        let siblingIndex = stack.last?.children.count ?? 0
        let parentPath = stack.last?.path ?? "$"
        let path = "\(parentPath).\(elementName)[\(siblingIndex)]"
        var attrNodes: [StructuredNode] = []
        for (attrKey, attrValue) in attributeDict.sorted(by: { $0.key < $1.key }) {
            let attrPath = "\(path).@\(attrKey)"
            attrNodes.append(
                StructuredNode(id: attrPath, key: "@\(attrKey)", path: attrPath, value: .string(attrValue)))
            nodeCount += 1
        }
        stack.append(Frame(name: elementName, path: path, children: attrNodes, text: ""))
    }

    func parser(_ parser: XMLParser, foundCharacters string: String) {
        guard !stack.isEmpty else { return }
        stack[stack.count - 1].text.append(string)
    }

    func parser(
        _ parser: XMLParser,
        didEndElement elementName: String,
        namespaceURI: String?,
        qualifiedName qName: String?
    ) {
        guard let frame = stack.popLast() else { return }
        let trimmed = frame.text.trimmingCharacters(in: .whitespacesAndNewlines)
        let node: StructuredNode
        if frame.children.isEmpty {
            node = StructuredNode(
                id: frame.path, key: frame.name, path: frame.path,
                value: trimmed.isEmpty ? .null : .string(trimmed))
        } else {
            var children = frame.children
            if !trimmed.isEmpty {
                let textPath = "\(frame.path).#text"
                children.append(
                    StructuredNode(id: textPath, key: "#text", path: textPath, value: .string(trimmed)))
            }
            node = StructuredNode(id: frame.path, key: frame.name, path: frame.path, value: .object(children))
        }

        if stack.isEmpty {
            root = node
        } else {
            stack[stack.count - 1].children.append(node)
        }
    }
}
