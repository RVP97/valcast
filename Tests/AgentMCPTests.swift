import Darwin
import Foundation

@main
@MainActor
struct AgentMCPTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() async {
        jsonRPCParsesRequestsNotificationsAndErrors()
        protocolNegotiatesKnownVersions()
        lineBufferFramesSplitAndCoalescedChunks()
        httpParserValidatesHeadersAndBodies()
        codecRoundTripsSettingsAndFlattensMaps()
        catalogNamesAndSchemasAreWellFormed()
        clientConfigsFormatAndEscapePaths()
        await unixSocketServerHandlesConcurrentJSONRPC()

        print("\(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func jsonRPCParsesRequestsNotificationsAndErrors() {
        let reqData = Data(#"{"jsonrpc":"2.0","id":1,"method":"tools/list","params":{}}"#.utf8)
        switch AgentMCPProtocol.parseRequest(reqData) {
        case .request(let request):
            expect(request.id == .number(1), "numeric id preserved")
            expect(request.method == "tools/list", "method preserved")
            expect(!request.isNotification, "request with id is not a notification")
        case .error:
            expect(false, "valid request parses")
        }

        let notifData = Data(#"{"jsonrpc":"2.0","method":"notifications/initialized"}"#.utf8)
        switch AgentMCPProtocol.parseRequest(notifData) {
        case .request(let request):
            expect(request.isNotification, "omitted id is a notification")
            expect(request.params.isEmpty, "omitted params defaults to empty object")
        case .error:
            expect(false, "notification parses")
        }

        let badJSON = Data("{not-json".utf8)
        if case .error(_, let code, _) = AgentMCPProtocol.parseRequest(badJSON) {
            expect(code == -32_700, "invalid JSON yields parse error -32700")
        } else {
            expect(false, "invalid JSON fails")
        }

        let badParams = Data(#"{"jsonrpc":"2.0","id":"abc","method":"ping","params":[1,2]}"#.utf8)
        if case .error(let id, let code, _) = AgentMCPProtocol.parseRequest(badParams) {
            expect(id == .string("abc"), "error preserves string id")
            expect(code == -32_602, "non-object params yields invalid params -32602")
        } else {
            expect(false, "array params rejected")
        }

        let encoded = AgentMCPProtocol.encodeResult(
            id: .string("req-1"), result: .object(["ok": .bool(true)]), newlineTerminated: true)
        expect(encoded.last == 0x0A, "newlineTerminated appends LF")
        let decoded = JSONValue(data: Data(encoded.dropLast()))?.objectValue
        expect(decoded?["jsonrpc"]?.stringValue == "2.0", "encoded result has jsonrpc 2.0")
        expect(decoded?["id"]?.stringValue == "req-1", "encoded result keeps id")
        expect(decoded?["result"]?.objectValue?["ok"]?.boolValue == true, "encoded result keeps payload")
    }

    static func protocolNegotiatesKnownVersions() {
        expect(
            AgentMCPProtocol.negotiatedVersion(from: ["protocolVersion": .string("2024-11-05")])
                == "2024-11-05",
            "echoes supported older protocol version")
        expect(
            AgentMCPProtocol.negotiatedVersion(from: ["protocolVersion": .string("2099-01-01")])
                == AgentMCPProtocol.defaultVersion,
            "falls back to default protocol version for unknown values")
    }

    static func lineBufferFramesSplitAndCoalescedChunks() {
        var buffer = AgentMCPLineBuffer(maxLineBytes: 64)
        let part1 = try? buffer.append(Data("{\"a\":1}\r\n{\"b\":".utf8))
        expect(part1?.count == 1, "emits complete line and keeps partial")
        expect(part1?.first == Data("{\"a\":1}".utf8), "strips trailing CR")

        let part2 = try? buffer.append(Data("2}\n{\"c\":3}\n".utf8))
        expect(part2?.count == 2, "emits both lines from coalesced chunk")
        expect(part2?[0] == Data("{\"b\":2}".utf8), "reassembles split line")
        expect(part2?[1] == Data("{\"c\":3}".utf8), "keeps second line intact")

        _ = try? buffer.append(Data("{\"tail\":true}".utf8))
        expect(buffer.flushRemainder() == Data("{\"tail\":true}".utf8), "flush returns trailing frame")

        var small = AgentMCPLineBuffer(maxLineBytes: 8)
        var overflowed = false
        do {
            _ = try small.append(Data("123456789\n".utf8))
        } catch {
            overflowed = true
        }
        expect(overflowed, "rejects line exceeding maxLineBytes")
    }

    static func httpParserValidatesHeadersAndBodies() {
        let body = Data(#"{"jsonrpc":"2.0","id":1,"method":"ping"}"#.utf8)
        let raw = Data(
            ("POST /mcp HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer tok\r\n"
                + "Content-Length: \(body.count)\r\n\r\n").utf8) + body
        switch AgentMCPProtocol.parseHTTPRequest(from: raw) {
        case .complete(let request):
            expect(request.method == "POST", "parses POST method")
            expect(request.path == "/mcp", "parses /mcp path")
            expect(request.headers["authorization"] == "Bearer tok", "lowercases header names")
            expect(request.body == body, "extracts exact body bytes")
        default:
            expect(false, "valid HTTP request parses")
        }

        let partial = Data(raw.dropLast(5))
        expect(
            AgentMCPProtocol.parseHTTPRequest(from: partial) == .incomplete,
            "incomplete body waits for more bytes")

        let dupHeader = Data(
            "POST /mcp HTTP/1.1\r\nAuthorization: a\r\nAuthorization: b\r\nContent-Length: 0\r\n\r\n"
                .utf8)
        if case .failure(let status) = AgentMCPProtocol.parseHTTPRequest(from: dupHeader) {
            expect(status.hasPrefix("400"), "duplicate headers fail with 400")
        } else {
            expect(false, "duplicate headers rejected")
        }

        let tooLarge = Data("POST /mcp HTTP/1.1\r\nContent-Length: 999\r\n\r\n".utf8)
        if case .failure(let status) = AgentMCPProtocol.parseHTTPRequest(
            from: tooLarge, maxBodyBytes: 100)
        {
            expect(status.hasPrefix("413"), "oversized Content-Length fails with 413")
        } else {
            expect(false, "oversized body rejected")
        }
    }

    static func codecRoundTripsSettingsAndFlattensMaps() {
        let sample: JSONValue = .object([
            "flag": .bool(true),
            "count": .number(42),
            "list": .array([.string("a"), .null])
        ])
        let roundTripped = AgentMCPCodec.fromSettingsFileJSON(
            AgentMCPCodec.toSettingsFileJSON(sample))
        expect(roundTripped == sample, "JSONValue <-> SettingsFileJSON round-trips losslessly")

        let mixed: [String: JSONValue] = [
            "general": .object(["language": .string("en"), "showInMenuBar": .bool(false)]),
            "appearance.theme": .string("dark")
        ]
        let flat = AgentMCPCodec.flattenSettingsMap(mixed)
        expect(flat["general.language"] == .string("en"), "flattens nested section keys")
        expect(flat["general.showInMenuBar"] == .bool(false), "flattens all nested keys")
        expect(flat["appearance.theme"] == .string("dark"), "keeps already-flat keys")
    }

    static func catalogNamesAndSchemasAreWellFormed() {
        let names = AgentMCPToolCatalog.tools.map(\.name)
        expect(names.count >= 15, "catalog exposes comprehensive toolset")
        expect(Set(names).count == names.count, "every tool name is unique")
        for tool in AgentMCPToolCatalog.tools {
            expect(
                tool.inputSchema.objectValue?["type"]?.stringValue == "object",
                "tool \(tool.name) declares an object inputSchema")
        }
        let uris = AgentMCPToolCatalog.resources.map(\.uri)
        expect(uris.count == 4, "catalog exposes 4 core resources")
        expect(Set(uris).count == uris.count, "every resource uri is unique")
    }

    static func clientConfigsFormatAndEscapePaths() {
        let path = "/Applications/Valcast Dev.app/Contents/MacOS/Valcast"
        let cli = AgentMCPClientConfig.claudeCodeCLI(executablePath: path)
        expect(cli.contains("--role=mcp"), "Claude Code CLI includes --role=mcp")
        expect(cli.contains("'\(path)'"), "Claude Code CLI shell-quotes paths with spaces")

        let json = AgentMCPClientConfig.mcpServersJSON(executablePath: path)
        let parsed = JSONValue(data: Data(json.utf8))?.objectValue
        let valcast = parsed?["mcpServers"]?.objectValue?["valcast"]?.objectValue
        expect(valcast?["command"]?.stringValue == path, "JSON config carries exact executable path")
        expect(
            valcast?["args"]?.arrayValue?.first?.stringValue == "--role=mcp",
            "JSON config starts with --role=mcp")

        let toml = AgentMCPClientConfig.codexTOML(executablePath: path)
        expect(toml.contains("[mcp_servers.valcast]"), "Codex TOML uses mcp_servers.valcast")
    }

    static func unixSocketServerHandlesConcurrentJSONRPC() async {
        let tempDir = URL(filePath: "/tmp")
            .appending(path: "valcast-mcp-\(UUID().uuidString.prefix(8))", directoryHint: .isDirectory)
        let sockURL = tempDir.appending(path: "mcp.sock", directoryHint: .notDirectory)
        defer { try? FileManager.default.removeItem(at: tempDir) }

        let server = AgentMCPSocketServer(socketURL: sockURL) { requestData in
            guard case .request(let request) = AgentMCPProtocol.parseRequest(requestData),
                let id = request.id
            else { return nil }
            return AgentMCPProtocol.encodeResult(
                id: id, result: .object(["echoMethod": .string(request.method)]),
                newlineTerminated: true)
        }
        server.start()
        expect(server.isRunning, "UNIX socket server starts cleanly")
        expect(FileManager.default.fileExists(atPath: sockURL.path), "socket file exists on disk")

        let reply: String? = await Task.detached {
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            guard fd >= 0 else { return nil }
            defer { Darwin.close(fd) }
            var addr = sockaddr_un()
            addr.sun_family = sa_family_t(AF_UNIX)
            withUnsafeMutableBytes(of: &addr.sun_path) { dest in
                let bytes = Array(sockURL.path.utf8)
                dest.copyBytes(from: bytes)
                dest[bytes.count] = 0
            }
            let connected = withUnsafePointer(to: &addr) { ptr in
                ptr.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size))
                }
            }
            guard connected == 0 else { return nil }
            let msg = Data("{\"jsonrpc\":\"2.0\",\"id\":42,\"method\":\"ping\"}\n".utf8)
            _ = msg.withUnsafeBytes { Darwin.write(fd, $0.baseAddress!, msg.count) }
            var buf = [UInt8](repeating: 0, count: 4096)
            let readCount = Darwin.read(fd, &buf, buf.count)
            guard readCount > 0 else { return nil }
            return String(bytes: buf[..<readCount], encoding: .utf8)
        }.value

        if let reply, let parsed = JSONValue(data: Data(reply.utf8))?.objectValue {
            expect(parsed["id"]?.intValue == 42, "socket reply echoes request id")
            expect(
                parsed["result"]?.objectValue?["echoMethod"]?.stringValue == "ping",
                "socket reply carries handler result")
        } else {
            expect(false, "client received valid JSON-RPC reply over UNIX socket")
        }

        server.stop()
        expect(!server.isRunning, "UNIX socket server stops cleanly")
        expect(!FileManager.default.fileExists(atPath: sockURL.path), "stop unlinks socket file")
    }
}
