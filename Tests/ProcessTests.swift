import Foundation

@main
@MainActor
struct ProcessTests {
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
        testRows()
        testRanking()
        testProtection()
        testFormatting()
        testPorts()
        print("ProcessTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func sample(_ pid: Int32, _ name: String, cpu: UInt64?, memory: UInt64?) -> ProcessSample {
        ProcessSample(pid: pid, name: name, path: "/usr/bin/\(name)", cpuTime: cpu, memory: memory)
    }

    static func testRows() {
        let rows = ProcessRanking.rows(
            samples: [
                sample(10, "busy", cpu: 3_000_000_000, memory: 100),
                sample(11, "new", cpu: 50, memory: 200),
                sample(12, "foreign", cpu: nil, memory: nil)
            ],
            previousCPU: [10: 1_000_000_000], elapsed: 2_000_000_000,
            appNames: [11: "New App"], ownPID: 99)
        expect(rows[0].cpuPercent == 100, "one core busy for the whole interval is 100%")
        expect(rows[1].cpuPercent == nil, "a process first seen this sample has no rate yet")
        expect(rows[1].name == "New App" && rows[1].isApplication, "apps take their display name")
        expect(rows[2].cpuPercent == nil && rows[2].memory == nil, "unreadable stays unknown")

        let wrapped = ProcessRanking.rows(
            samples: [sample(10, "reused", cpu: 5, memory: 1)], previousCPU: [10: 500],
            elapsed: 1_000, appNames: [:], ownPID: 99)
        expect(wrapped[0].cpuPercent == 0, "a reused PID with less CPU time reads as idle")
    }

    static func process(_ pid: Int32, _ name: String, cpu: Double?, memory: UInt64?) -> RunningProcess {
        RunningProcess(
            pid: pid, name: name, path: "/Applications/\(name).app", cpuPercent: cpu, memory: memory,
            isApplication: false, isProtected: false)
    }

    static func testRanking() {
        let all = [
            process(1, "Alpha", cpu: 5, memory: 900),
            process(2, "Beta", cpu: 50, memory: 100),
            process(3, "Gamma", cpu: nil, memory: nil),
            process(4, "alphabet", cpu: 5, memory: 50)
        ]
        let byCPU = ProcessRanking.ranked(all, query: "", sort: .cpu).map(\.pid)
        expect(byCPU == [2, 1, 4, 3], "CPU heaviest first, ties by name, unknown last: \(byCPU)")
        let byMemory = ProcessRanking.ranked(all, query: "", sort: .memory).map(\.pid)
        expect(byMemory == [1, 2, 4, 3], "memory heaviest first: \(byMemory)")
        let alpha = ProcessRanking.ranked(all, query: "alpha", sort: .cpu).map(\.pid)
        expect(alpha == [1, 4], "a name query filters, case-insensitively")
        expect(ProcessRanking.ranked(all, query: "3", sort: .cpu).map(\.pid) == [3], "a PID matches")
    }

    static func testProtection() {
        for (pid, name) in [(Int32(0), "kernel_task"), (1, "launchd"), (300, "WindowServer"),
            (400, "loginwindow"), (77, "Valcast")]
        {
            expect(ProcessProtection.isProtected(pid: pid, name: name, ownPID: 77), "\(name) is protected")
        }
        expect(!ProcessProtection.isProtected(pid: 500, name: "node", ownPID: 77), "node is fair game")
    }

    static func testFormatting() {
        let locale = Locale(identifier: "en_US")
        expect(ProcessFormatting.cpu(12.34, locale: locale) == "12.3%", "one decimal")
        expect(ProcessFormatting.cpu(nil, locale: locale) == "–", "unknown CPU")
        expect(ProcessFormatting.memory(nil, locale: locale) == "–", "unknown memory")
        let memory = ProcessFormatting.memory(1_610_612_736, locale: locale)
        expect(memory.contains("GB"), "memory in gigabytes: \(memory)")
    }

    static func testPorts() {
        expect(PortNumber.parse("3000") == 3000, "a bare port")
        expect(PortNumber.parse(" :8080 ") == 8080, "a leading colon")
        expect(PortNumber.parse("localhost:5173") == 5173, "host and port")
        for refused in ["", "0", "65536", "http", "80a", "-1", ":"] {
            expect(PortNumber.parse(refused) == nil, "\"\(refused)\" is not a port")
        }
        expect(PortNumber.parseInlineQuery(":3000") == 3000, "inline leading colon")
        expect(PortNumber.parseInlineQuery(" :8080 ") == 8080, "inline trimmed leading colon")
        for nonInline in ["3000", "localhost:3000", "10:30", ":0", ":65536", ":", ":abc", ""] {
            expect(
                PortNumber.parseInlineQuery(nonInline) == nil,
                "\"\(nonInline)\" must not trigger inline port lookup")
        }
    }
}
