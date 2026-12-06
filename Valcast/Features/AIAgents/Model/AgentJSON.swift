import Foundation

/// JSON that keeps object key order and number spelling, so an edited file only changes our part.
enum AgentJSON: Equatable, Sendable {
    case null
    case bool(Bool)
    /// The literal as written, so `60` never comes back as `60.0`.
    case number(String)
    case string(String)
    case array([AgentJSON])
    case object([Member])

    struct Member: Equatable, Sendable {
        var key: String
        var value: AgentJSON
    }

    static func int(_ value: Int) -> AgentJSON { .number(String(value)) }

    subscript(key: String) -> AgentJSON? {
        guard case .object(let members) = self else { return nil }
        return members.first { $0.key == key }?.value
    }

    var members: [Member]? {
        guard case .object(let members) = self else { return nil }
        return members
    }

    var items: [AgentJSON]? {
        guard case .array(let items) = self else { return nil }
        return items
    }

    var string: String? {
        guard case .string(let value) = self else { return nil }
        return value
    }

    var bool: Bool? {
        guard case .bool(let value) = self else { return nil }
        return value
    }

    /// Replaces the member in place, or appends it, so the other keys keep their positions.
    func setting(_ key: String, to value: AgentJSON?) -> AgentJSON {
        guard case .object(var members) = self else { return self }
        if let index = members.firstIndex(where: { $0.key == key }) {
            if let value { members[index].value = value } else { members.remove(at: index) }
        } else if let value {
            members.append(Member(key: key, value: value))
        }
        return .object(members)
    }

    // MARK: - Parsing

    enum ParseError: Error, Equatable {
        case invalid(offset: Int)
        case tooDeep
    }

    static func parse(_ data: Data) throws(ParseError) -> AgentJSON {
        var parser = Parser(bytes: Array(data))
        parser.skipWhitespace()
        let value = try parser.value(depth: 0)
        parser.skipWhitespace()
        guard parser.index == parser.bytes.count else { throw .invalid(offset: parser.index) }
        return value
    }

    private struct Parser {
        let bytes: [UInt8]
        var index = 0
        static let maxDepth = 64

        mutating func skipWhitespace() {
            while index < bytes.count, [0x20, 0x09, 0x0A, 0x0D].contains(bytes[index]) { index += 1 }
        }

        mutating func value(depth: Int) throws(ParseError) -> AgentJSON {
            guard depth < Self.maxDepth else { throw .tooDeep }
            guard index < bytes.count else { throw .invalid(offset: index) }
            switch bytes[index] {
            case UInt8(ascii: "{"): return try object(depth: depth)
            case UInt8(ascii: "["): return try array(depth: depth)
            case UInt8(ascii: "\""): return .string(try string())
            case UInt8(ascii: "t"): try literal("true"); return .bool(true)
            case UInt8(ascii: "f"): try literal("false"); return .bool(false)
            case UInt8(ascii: "n"): try literal("null"); return .null
            default: return .number(try number())
            }
        }

        private mutating func literal(_ word: String) throws(ParseError) {
            let expected = Array(word.utf8)
            guard index + expected.count <= bytes.count,
                Array(bytes[index..<index + expected.count]) == expected
            else { throw .invalid(offset: index) }
            index += expected.count
        }

        private mutating func object(depth: Int) throws(ParseError) -> AgentJSON {
            index += 1
            var members: [Member] = []
            skipWhitespace()
            if index < bytes.count, bytes[index] == UInt8(ascii: "}") {
                index += 1
                return .object(members)
            }
            while true {
                skipWhitespace()
                guard index < bytes.count, bytes[index] == UInt8(ascii: "\"") else {
                    throw .invalid(offset: index)
                }
                let key = try string()
                skipWhitespace()
                guard index < bytes.count, bytes[index] == UInt8(ascii: ":") else {
                    throw .invalid(offset: index)
                }
                index += 1
                skipWhitespace()
                members.append(Member(key: key, value: try value(depth: depth + 1)))
                skipWhitespace()
                guard index < bytes.count else { throw .invalid(offset: index) }
                if bytes[index] == UInt8(ascii: ",") {
                    index += 1
                } else if bytes[index] == UInt8(ascii: "}") {
                    index += 1
                    return .object(members)
                } else {
                    throw .invalid(offset: index)
                }
            }
        }

        private mutating func array(depth: Int) throws(ParseError) -> AgentJSON {
            index += 1
            var items: [AgentJSON] = []
            skipWhitespace()
            if index < bytes.count, bytes[index] == UInt8(ascii: "]") {
                index += 1
                return .array(items)
            }
            while true {
                skipWhitespace()
                items.append(try value(depth: depth + 1))
                skipWhitespace()
                guard index < bytes.count else { throw .invalid(offset: index) }
                if bytes[index] == UInt8(ascii: ",") {
                    index += 1
                } else if bytes[index] == UInt8(ascii: "]") {
                    index += 1
                    return .array(items)
                } else {
                    throw .invalid(offset: index)
                }
            }
        }

        private mutating func number() throws(ParseError) -> String {
            let start = index
            let allowed = Set("+-0123456789.eE".utf8)
            while index < bytes.count, allowed.contains(bytes[index]) { index += 1 }
            guard let text = String(bytes: bytes[start..<index], encoding: .utf8), !text.isEmpty,
                Double(text) != nil
            else { throw .invalid(offset: start) }
            return text
        }

        private mutating func string() throws(ParseError) -> String {
            index += 1
            var scalars = String.UnicodeScalarView()
            var raw: [UInt8] = []
            func flush() throws(ParseError) {
                guard !raw.isEmpty else { return }
                guard let text = String(bytes: raw, encoding: .utf8) else { throw .invalid(offset: index) }
                scalars.append(contentsOf: text.unicodeScalars)
                raw.removeAll(keepingCapacity: true)
            }
            while index < bytes.count {
                let byte = bytes[index]
                if byte == UInt8(ascii: "\"") {
                    index += 1
                    try flush()
                    return String(scalars)
                }
                guard byte >= 0x20 else { throw .invalid(offset: index) }
                if byte != UInt8(ascii: "\\") {
                    raw.append(byte)
                    index += 1
                    continue
                }
                try flush()
                index += 1
                guard index < bytes.count else { throw .invalid(offset: index) }
                let escape = bytes[index]
                index += 1
                switch escape {
                case UInt8(ascii: "\""): scalars.append("\"")
                case UInt8(ascii: "\\"): scalars.append("\\")
                case UInt8(ascii: "/"): scalars.append("/")
                case UInt8(ascii: "b"): scalars.append("\u{08}")
                case UInt8(ascii: "f"): scalars.append("\u{0C}")
                case UInt8(ascii: "n"): scalars.append("\n")
                case UInt8(ascii: "r"): scalars.append("\r")
                case UInt8(ascii: "t"): scalars.append("\t")
                case UInt8(ascii: "u"):
                    var code = try hex4()
                    if (0xD800..<0xDC00).contains(code), index + 1 < bytes.count,
                        bytes[index] == UInt8(ascii: "\\"), bytes[index + 1] == UInt8(ascii: "u")
                    {
                        index += 2
                        let low = try hex4()
                        code = 0x10000 + ((code - 0xD800) << 10) + (low - 0xDC00)
                    }
                    scalars.append(Unicode.Scalar(code) ?? "\u{FFFD}")
                default:
                    throw .invalid(offset: index - 1)
                }
            }
            throw .invalid(offset: index)
        }

        private mutating func hex4() throws(ParseError) -> UInt32 {
            guard index + 4 <= bytes.count,
                let digits = String(bytes: bytes[index..<index + 4], encoding: .utf8),
                let code = UInt32(digits, radix: 16)
            else { throw .invalid(offset: index) }
            index += 4
            return code
        }
    }

    // MARK: - Printing

    /// Two-space indentation, the shape Claude Code itself writes `settings.json` in.
    func pretty() -> String {
        var out = ""
        write(to: &out, indent: 0, pretty: true)
        return out
    }

    /// One line, for the socket's newline-delimited frames.
    func compact() -> String {
        var out = ""
        write(to: &out, indent: 0, pretty: false)
        return out
    }

    private func write(to out: inout String, indent: Int, pretty: Bool) {
        let pad = String(repeating: "  ", count: indent + 1)
        let closePad = String(repeating: "  ", count: indent)
        switch self {
        case .null: out += "null"
        case .bool(let value): out += value ? "true" : "false"
        case .number(let literal): out += literal
        case .string(let value): out += Self.quoted(value)
        case .array(let items):
            guard !items.isEmpty else {
                out += "[]"
                return
            }
            out += pretty ? "[\n" : "["
            for (offset, item) in items.enumerated() {
                if pretty { out += pad }
                item.write(to: &out, indent: indent + 1, pretty: pretty)
                if offset < items.count - 1 { out += "," }
                if pretty { out += "\n" }
            }
            out += pretty ? closePad + "]" : "]"
        case .object(let members):
            guard !members.isEmpty else {
                out += "{}"
                return
            }
            out += pretty ? "{\n" : "{"
            for (offset, member) in members.enumerated() {
                if pretty { out += pad }
                out += Self.quoted(member.key) + (pretty ? ": " : ":")
                member.value.write(to: &out, indent: indent + 1, pretty: pretty)
                if offset < members.count - 1 { out += "," }
                if pretty { out += "\n" }
            }
            out += pretty ? closePad + "}" : "}"
        }
    }

    private static func quoted(_ string: String) -> String {
        var result = "\""
        for scalar in string.unicodeScalars {
            switch scalar {
            case "\"": result += "\\\""
            case "\\": result += "\\\\"
            case "\n": result += "\\n"
            case "\r": result += "\\r"
            case "\t": result += "\\t"
            case _ where scalar.value < 0x20: result += String(format: "\\u%04x", scalar.value)
            default: result.unicodeScalars.append(scalar)
            }
        }
        return result + "\""
    }
}
