import Foundation

/// Pure JSON-RPC 2.0 and MCP framing for Valcast's local agent MCP server.
enum AgentMCPProtocol {
    static let supportedVersions = ["2024-11-05", "2025-03-26", "2025-06-18"]
    static let defaultVersion = "2025-06-18"
    static let maxLineBytes = 16 * 1024 * 1024
    static let maxHTTPBodyBytes = 8 * 1024 * 1024

    struct Request: Equatable, Sendable {
        let id: JSONValue?
        let method: String
        let params: [String: JSONValue]

        var isNotification: Bool { id == nil }
    }

    enum ParseResult: Equatable, Sendable {
        case request(Request)
        case error(id: JSONValue?, code: Int, message: String)
    }

    struct HTTPRequest: Equatable, Sendable {
        let method: String
        let path: String
        let headers: [String: String]
        let body: Data
    }

    enum HTTPParseResult: Equatable, Sendable {
        case incomplete
        case complete(HTTPRequest)
        case failure(status: String)
    }

    static func parseRequest(_ data: Data) -> ParseResult {
        guard let root = JSONValue(data: data) else {
            return .error(id: nil, code: -32_700, message: "Parse error: invalid JSON.")
        }
        guard let object = root.objectValue else {
            return .error(id: nil, code: -32_600, message: "Invalid Request: expected a JSON object.")
        }
        let id: JSONValue? =
            if let raw = object["id"], raw != .null { raw } else { nil }
        guard object["jsonrpc"]?.stringValue == "2.0",
            let method = object["method"]?.stringValue, !method.isEmpty
        else {
            return .error(id: id, code: -32_600, message: "Invalid Request: missing jsonrpc 2.0 or method.")
        }
        let params: [String: JSONValue]
        if let rawParams = object["params"], rawParams != .null {
            guard let dict = rawParams.objectValue else {
                return .error(id: id, code: -32_602, message: "Invalid params: expected an object.")
            }
            params = dict
        } else {
            params = [:]
        }
        return .request(Request(id: id, method: method, params: params))
    }

    static func negotiatedVersion(from params: [String: JSONValue]) -> String {
        let requested = params["protocolVersion"]?.stringValue ?? ""
        return supportedVersions.contains(requested) ? requested : defaultVersion
    }

    static func encodeResult(
        id: JSONValue, result: JSONValue, newlineTerminated: Bool = false
    ) -> Data {
        encodeObject(
            ["jsonrpc": "2.0", "id": id.jsonObject, "result": result.jsonObject],
            newlineTerminated: newlineTerminated)
    }

    static func encodeError(
        id: JSONValue?, code: Int, message: String, newlineTerminated: Bool = false
    ) -> Data {
        encodeObject(
            [
                "jsonrpc": "2.0",
                "id": id?.jsonObject ?? NSNull(),
                "error": ["code": code, "message": message]
            ],
            newlineTerminated: newlineTerminated)
    }

    static func toolResult(text: String, isError: Bool = false) -> JSONValue {
        var object: [String: JSONValue] = [
            "content": .array([.object(["type": .string("text"), "text": .string(text)])])
        ]
        if isError { object["isError"] = .bool(true) }
        return .object(object)
    }

    static func toolResult(json value: JSONValue, isError: Bool = false) -> JSONValue {
        let text = prettyJSONString(value)
        var object: [String: JSONValue] = [
            "content": .array([.object(["type": .string("text"), "text": .string(text)])]),
            "structuredContent": value
        ]
        if isError { object["isError"] = .bool(true) }
        return .object(object)
    }

    static func prettyJSONString(_ value: JSONValue) -> String {
        guard
            let data = try? JSONSerialization.data(
                withJSONObject: value.jsonObject,
                options: [.prettyPrinted, .sortedKeys, .fragmentsAllowed]),
            let string = String(bytes: data, encoding: .utf8)
        else { return "{}" }
        return string
    }

    static func parseHTTPRequest(from buffer: Data, maxBodyBytes: Int = maxHTTPBodyBytes) -> HTTPParseResult {
        guard let separator = buffer.range(of: Data("\r\n\r\n".utf8)) else {
            return buffer.count > 16_384 ? .failure(status: "431 Request Header Fields Too Large") : .incomplete
        }
        guard separator.lowerBound <= 16_384,
            let headerText = String(bytes: buffer[..<separator.lowerBound], encoding: .utf8)
        else { return .failure(status: "400 Bad Request") }
        let lines = headerText.components(separatedBy: "\r\n")
        guard let requestLine = lines.first else { return .failure(status: "400 Bad Request") }
        let parts = requestLine.split(separator: " ", omittingEmptySubsequences: false)
        guard parts.count == 3, parts[2] == "HTTP/1.1" || parts[2] == "HTTP/1.0" else {
            return .failure(status: "400 Bad Request")
        }
        var headers: [String: String] = [:]
        for line in lines.dropFirst() where !line.isEmpty {
            guard let colon = line.firstIndex(of: ":") else {
                return .failure(status: "400 Bad Request")
            }
            let key = line[..<colon].lowercased()
            guard headers[key] == nil else { return .failure(status: "400 Bad Request") }
            headers[key] = line[line.index(after: colon)...].trimmingCharacters(in: .whitespaces)
        }
        guard headers["transfer-encoding"] == nil else {
            return .failure(status: "411 Length Required")
        }
        let contentLength: Int
        if let rawLength = headers["content-length"] {
            guard let parsed = Int(rawLength), parsed >= 0, parsed <= maxBodyBytes else {
                return .failure(status: "413 Content Too Large")
            }
            contentLength = parsed
        } else {
            contentLength = 0
        }
        let bodyStart = separator.upperBound
        guard buffer.count >= bodyStart + contentLength else { return .incomplete }
        let body = Data(buffer[bodyStart..<(bodyStart + contentLength)])
        return .complete(
            HTTPRequest(
                method: String(parts[0]), path: String(parts[1]), headers: headers, body: body))
    }

    static func encodeHTTPResponse(
        status: String, body: Data?, contentType: String = "application/json"
    ) -> Data {
        var header = "HTTP/1.1 \(status)\r\nConnection: close\r\n"
        if let body {
            header += "Content-Type: \(contentType)\r\nContent-Length: \(body.count)\r\n\r\n"
            return Data(header.utf8) + body
        }
        header += "Content-Length: 0\r\n\r\n"
        return Data(header.utf8)
    }

    private static func encodeObject(_ object: [String: Any], newlineTerminated: Bool) -> Data {
        var data = (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
        if newlineTerminated { data.append(0x0A) }
        return data
    }
}

/// Accumulates stream chunks into complete newline-delimited JSON-RPC messages.
struct AgentMCPLineBuffer: Sendable {
    private var buffer = Data()
    private let maxLineBytes: Int

    init(maxLineBytes: Int = AgentMCPProtocol.maxLineBytes) {
        self.maxLineBytes = maxLineBytes
    }

    enum Overflow: Error { case lineTooLong }

    mutating func append(_ chunk: Data) throws -> [Data] {
        buffer.append(chunk)
        var lines: [Data] = []
        while let newline = buffer.firstIndex(of: 0x0A) {
            let line = Data(buffer[buffer.startIndex..<newline])
            buffer.removeSubrange(buffer.startIndex...newline)
            if line.count > maxLineBytes { throw Overflow.lineTooLong }
            let trimmed = line.last == 0x0D ? Data(line.dropLast()) : line
            if !trimmed.isEmpty { lines.append(trimmed) }
        }
        if buffer.count > maxLineBytes {
            buffer.removeAll(keepingCapacity: false)
            throw Overflow.lineTooLong
        }
        return lines
    }

    mutating func flushRemainder() -> Data? {
        guard !buffer.isEmpty else { return nil }
        let rest = buffer
        buffer.removeAll(keepingCapacity: false)
        let trimmed = rest.last == 0x0D ? Data(rest.dropLast()) : rest
        return trimmed.isEmpty ? nil : trimmed
    }
}
