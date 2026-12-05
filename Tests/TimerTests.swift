import Foundation

@main
@MainActor
struct TimerTests {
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
        testDurations()
        testLabels()
        testRefusals()
        testItems()
        testOrder()
        testFormatting()
        testKeepAwake()
        print("TimerTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func seconds(_ text: String) -> Int? { TimerRequest.parse(text)?.seconds }

    static func testDurations() {
        let cases: [(String, Int)] = [
            ("25m", 1500), ("25", 1500), ("1h30", 5400), ("1h 30m", 5400), ("90s", 90),
            ("1.5h", 5400), ("1,5 h", 5400), ("5 min", 300), ("2 hours", 7200), ("5m30", 330),
            ("1:30", 90), ("1:00:00", 3600), ("10 Minuten", 600), ("3 minutos", 180),
            ("2 heures", 7200), ("5 минут", 300), ("5分", 300), ("1時間30分", 5400), ("3분", 180),
            ("10分钟", 600), ("45 sec", 45)
        ]
        for (text, expected) in cases {
            expect(seconds(text) == expected, "\"\(text)\" is \(expected)s, got \(String(describing: seconds(text)))")
        }
    }

    static func testLabels() {
        let tea = TimerRequest.parse("5 min tea")
        expect(tea?.seconds == 300 && tea?.label == "tea", "a trailing label is kept")
        let pasta = TimerRequest.parse("pasta 11m")
        expect(pasta?.seconds == 660 && pasta?.label == "pasta", "a leading label is kept")
        let mint = TimerRequest.parse("5 mint tea")
        expect(mint?.seconds == 300 && mint?.label == "mint tea", "a word starting with a unit is a label")
        expect(TimerRequest.parse("25m")?.label == nil, "no label reads as nil")
        let clock = TimerRequest.parse("1:30 eggs")
        expect(clock?.seconds == 90 && clock?.label == "eggs", "a clock keeps its label")
    }

    static func testRefusals() {
        for text in ["", "   ", "tea", "0", "0m", "101h", "m"] {
            expect(TimerRequest.parse(text) == nil, "\"\(text)\" is not a timer")
        }
    }

    static func testItems() {
        let start = Date(timeIntervalSince1970: 1_000)
        var timer = TimerItem(label: nil, duration: 60, startedAt: start)
        expect(timer.remaining(at: start.addingTimeInterval(20)) == 40, "running counts down")
        timer.pause(at: start.addingTimeInterval(20))
        expect(timer.isPaused, "paused")
        expect(timer.remaining(at: start.addingTimeInterval(500)) == 40, "paused holds its time")
        expect(!timer.isFinished(at: start.addingTimeInterval(500)), "a paused timer never finishes")
        timer.resume(at: start.addingTimeInterval(100))
        expect(timer.remaining(at: start.addingTimeInterval(130)) == 10, "resume picks up where it left off")
        expect(timer.isFinished(at: start.addingTimeInterval(140)), "finishes at its end")
        expect(timer.remaining(at: start.addingTimeInterval(200)) == 0, "never negative")

        let data = try? JSONEncoder().encode(timer)
        let decoded = data.flatMap { try? JSONDecoder().decode(TimerItem.self, from: $0) }
        expect(decoded == timer, "a timer survives a round trip to disk")
    }

    static func testOrder() {
        let now = Date(timeIntervalSince1970: 0)
        let long = TimerItem(label: "long", duration: 600, startedAt: now)
        let short = TimerItem(label: "short", duration: 60, startedAt: now)
        var paused = TimerItem(label: "paused", duration: 10, startedAt: now)
        paused.pause(at: now)
        let order = TimerOrder.sorted([long, paused, short], at: now).map(\.label)
        expect(order == ["short", "long", "paused"], "running soonest first, paused last")
        expect(
            TimerOrder.nextDeadline([long, paused, short]) == now.addingTimeInterval(60),
            "the next deadline is the soonest running end")
        expect(TimerOrder.nextDeadline([paused]) == nil, "paused timers set no deadline")
    }

    static func testFormatting() {
        expect(TimerFormatting.clock(299.2) == "5:00", "rounds up")
        expect(TimerFormatting.clock(59) == "0:59", "under a minute")
        expect(TimerFormatting.clock(3723) == "1:02:03", "hours pad minutes")
        expect(TimerFormatting.clock(-5) == "0:00", "never negative")
        let english = TimerFormatting.duration(5400, locale: Locale(identifier: "en_US"))
        expect(english.contains("1") && english.contains("30"), "words: \(english)")
    }

    static func testKeepAwake() {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        let now = Date(timeIntervalSince1970: 10 * 3600)  // 10:00 UTC
        func end(_ text: String) -> Date? { KeepAwakeRequest.end(for: text, now: now, calendar: calendar) }

        expect(end("45m") == now.addingTimeInterval(2700), "a duration counts from now")
        expect(end("1h30") == now.addingTimeInterval(5400), "hours and minutes")
        expect(end("17:30") == now.addingTimeInterval(7.5 * 3600), "a clock time later today")
        expect(end("9:00") == now.addingTimeInterval(23 * 3600), "a clock time already past is tomorrow")
        expect(end("5pm") == now.addingTimeInterval(7 * 3600), "a meridiem time")
        expect(end("5:30 p.m.") == now.addingTimeInterval(7.5 * 3600), "a dotted meridiem")
        expect(end("12am") == now.addingTimeInterval(14 * 3600), "midnight")
        expect(end("until 11") == now.addingTimeInterval(3600), "until makes a bare number an hour")
        expect(end("bis 18 uhr") == now.addingTimeInterval(8 * 3600), "German")
        expect(end("1 hora") == now.addingTimeInterval(3600), "Spanish duration is not a.m.")
        for refused in ["", "tea", "25:00", "13pm", "until", "5 min tea"] {
            expect(end(refused) == nil, "\"\(refused)\" is not an end")
        }
        expect(
            KeepAwakeMode.display.assertionTypes
                == ["PreventUserIdleDisplaySleep", "PreventUserIdleSystemSleep"],
            "display mode holds display and system assertions")
        expect(
            KeepAwakeMode.system.assertionTypes == ["PreventUserIdleSystemSleep"],
            "system mode holds system assertion only")
    }
}
