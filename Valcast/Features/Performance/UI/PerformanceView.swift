import SwiftUI

/// Live readings of the main app, refreshed once a second only while the window is open.
struct PerformanceView: View {
    let openTimer: PaletteOpenTimer

    static let size = CGSize(width: 440, height: 640)
    static let minimumSize = CGSize(width: 380, height: 360)

    @State private var usage = ProcessUsage.current()
    @State private var cpuLoad: Double?
    @State private var latencies = LatencySamples()

    var body: some View {
        Form {
            Section {
                LabeledContent("Memory") {
                    Text(Int64(usage.footprintBytes), format: .byteCount(style: .memory))
                }
                LabeledContent("CPU") {
                    Text(cpuLoad.map { $0.formatted(.percent.precision(.fractionLength(1))) } ?? "–")
                }
                LabeledContent("CPU time") { Text(Self.format(usage.cpuTime)) }
                LabeledContent("Uptime") { Text(uptime) }
            } header: {
                Text("This app")
            } footer: {
                Text("Memory is the footprint Activity Monitor shows. CPU counts one full core as 100 percent.")
            }
            Section {
                LabeledContent("Last") { Text(Self.milliseconds(latencies.latest)) }
                LabeledContent("Median (p50)") { Text(Self.milliseconds(latencies.p50)) }
                LabeledContent("p95") { Text(Self.milliseconds(latencies.p95)) }
                LabeledContent("Samples") { Text(latencies.values.count, format: .number) }
                if !latencies.values.isEmpty {
                    Text(verbatim: latencies.values.reversed().map { Self.milliseconds($0) }
                        .joined(separator: "  "))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .textSelection(.enabled)
                }
            } header: {
                Text("Palette open to first frame")
            } footer: {
                Text("From the moment the palette starts to show until the next screen refresh, over the last 20 opens.")
            }
        }
        .formStyle(.grouped)
        .monospacedDigit()
        .task { await refreshWhileVisible() }
    }

    private var uptime: String {
        guard let start = usage.startDate else { return "–" }
        let seconds = max(0, Date.now.timeIntervalSince(start))
        return Self.format(.seconds(seconds), units: [.days, .hours, .minutes, .seconds])
    }

    private func refreshWhileVisible() async {
        while !Task.isCancelled {
            let next = ProcessUsage.current()
            cpuLoad = next.cpuLoad(since: usage) ?? cpuLoad
            usage = next
            latencies = openTimer.samples
            try? await Task.sleep(for: .seconds(1))
        }
    }

    private static func milliseconds(_ value: Duration?) -> String {
        guard let value else { return "–" }
        return value.formatted(
            .units(allowed: [.milliseconds], width: .narrow, fractionalPart: .show(length: 1)))
    }

    private static func format(
        _ value: Duration, units: Set<Duration.UnitsFormatStyle.Unit> = [.minutes, .seconds]
    ) -> String {
        value.formatted(.units(allowed: units, width: .abbreviated, maximumUnitCount: 2))
    }
}
