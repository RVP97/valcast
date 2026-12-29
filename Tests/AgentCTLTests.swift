import Foundation

@main
@MainActor
struct AgentCTLTests {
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

    static func main() {
        testParseSearch()
        testParseRun()
        testParseStatusAndHelp()
        testRequestAndUnwrap()
        print("AgentCTLTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func testParseSearch() {
        let direct = AgentCTLCommand.parse(["valcast", "ctl", "search", "safari", "--limit", "5"])
        expect(
            direct == .command(.search(query: "safari", kind: nil, limit: 5, autoLaunch: false)),
            "parses direct ctl search")

        let role = AgentCTLCommand.parse([
            "Valcast", "--role=ctl", "search", "screen", "shot", "--kind", "command", "--launch"
        ])
        expect(
            role == .command(
                .search(query: "screen shot", kind: "command", limit: nil, autoLaunch: true)),
            "parses multi-word query with --role=ctl and flags")

        if case .error = AgentCTLCommand.parse(["valcast", "ctl", "search", "--limit", "0"]) {
            passes += 1
        } else {
            failures += 1
            print("FAIL: zero limit must fail")
        }
    }

    static func testParseRun() {
        let byQuery = AgentCTLCommand.parse(["valcast", "ctl", "run", "Safari", "--launch"])
        expect(
            byQuery == .command(.run(target: .query("Safari", kind: nil), autoLaunch: true)),
            "parses run by query")

        let byCommand = AgentCTLCommand.parse([
            "valcast", "--role=ctl", "run", "--command", "command:weather"
        ])
        expect(
            byCommand == .command(.run(target: .commandID("command:weather"), autoLaunch: false)),
            "parses run by --command")

        let conflict = AgentCTLCommand.parse([
            "valcast", "ctl", "run", "Safari", "--command", "command:weather"
        ])
        if case .error = conflict { passes += 1 } else {
            failures += 1
            print("FAIL: mixing query and flag must error")
        }
    }

    static func testParseStatusAndHelp() {
        expect(
            AgentCTLCommand.parse(["valcast", "ctl", "status", "--launch"])
                == .command(.status(autoLaunch: true)),
            "parses status")
        expect(
            AgentCTLCommand.parse(["valcast", "ctl", "commands"])
                == .command(.commands(autoLaunch: false)),
            "parses commands")
        expect(AgentCTLCommand.parse(["valcast", "ctl"]) == .command(.help), "bare ctl shows help")
    }

    static func testRequestAndUnwrap() {
        let search = AgentCTLCommand.search(query: "safari", kind: "application", limit: 3, autoLaunch: false)
        guard let req = search.jsonRPCRequest(),
            case .request(let parsed) = AgentMCPProtocol.parseRequest(req)
        else {
            failures += 1
            print("FAIL: search must build valid JSON-RPC request")
            return
        }
        expect(parsed.method == "tools/call", "uses tools/call")
        expect(parsed.params["name"]?.stringValue == "valcast_launcher_items", "targets launcher tool")

        let okReply = AgentMCPProtocol.encodeResult(
            id: .number(1),
            result: AgentMCPProtocol.toolResult(json: .object(["returned": .number(1)])))
        if case .ok(let text) = AgentCTLCommand.unwrapResponse(okReply) {
            expect(text.contains("\"returned\""), "unwraps structuredContent JSON")
        } else {
            failures += 1
            print("FAIL: expected ok unwrap")
        }

        let errReply = AgentMCPProtocol.encodeResult(
            id: .number(1),
            result: AgentMCPProtocol.toolResult(text: "No match", isError: true))
        expect(AgentCTLCommand.unwrapResponse(errReply) == .error("No match"), "unwraps tool error")

        let aliasWithSpace = AgentMCPClientConfig.ctlAlias(
            executablePath: "/Applications/Valcast Dev.app/Contents/MacOS/Valcast")
        expect(
            aliasWithSpace.contains("Valcast Dev.app") && aliasWithSpace.contains("'\\''"),
            "CLI alias preserves inner quoting for paths with spaces")
    }
}
