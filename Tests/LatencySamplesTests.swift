import Foundation

@main
struct LatencySamplesTests {
    static func main() {
        var failures = 0

        func check(_ description: String, _ condition: @autoclosure () -> Bool) {
            if condition() {
                print("PASS  \(description)")
            } else {
                print("FAIL  \(description)")
                failures += 1
            }
        }

        var empty = LatencySamples()
        check("empty has no p50", empty.p50 == nil)
        check("empty has no p95", empty.p95 == nil)
        check("empty has no latest", empty.latest == nil)
        check("the default keeps twenty", empty.capacity == 20)

        empty.append(.milliseconds(7))
        check("one sample is its own p50", empty.p50 == .milliseconds(7))
        check("one sample is its own p95", empty.p95 == .milliseconds(7))

        var samples = LatencySamples(capacity: 20)
        for ms in (1...20).reversed() { samples.append(.milliseconds(ms)) }
        check("p50 of 1…20 is 10", samples.p50 == .milliseconds(10))
        check("p95 of 1…20 is 19", samples.p95 == .milliseconds(19))
        check("p100 is the maximum", samples.percentile(1) == .milliseconds(20))
        check("p0 is the minimum", samples.percentile(0) == .milliseconds(1))
        check("latest is the last appended", samples.latest == .milliseconds(1))

        samples.append(.milliseconds(100))
        check("the window stays at capacity", samples.values.count == 20)
        check("the oldest sample is dropped", !samples.values.contains(.milliseconds(20)))
        check("the newest sample is kept", samples.values.last == .milliseconds(100))
        check("an outlier moves p95, not p50", samples.p95 == .milliseconds(19))
        check("p50 after the shift", samples.p50 == .milliseconds(10))

        var small = LatencySamples(capacity: 3)
        for ms in [5, 1, 3, 9] { small.append(.milliseconds(ms)) }
        check("oldest first, oldest evicted", small.values == [1, 3, 9].map { .milliseconds($0) })
        check("p50 of three is the middle", small.p50 == .milliseconds(3))

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) failed")
        if failures > 0 { exit(1) }
    }
}
