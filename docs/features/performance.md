# Performance

The **Show Performance** command opens a window with the main app's live cost: memory, CPU, CPU
time, uptime, and how long the palette took to reach the screen over its last 20 opens, with the
median and p95. It is a launcher command rather than a Settings pane because Settings runs in its own
process, and the numbers that matter are the main app's.

## Invariants

- **Measuring costs nothing while nobody is looking.** The window samples once a second from a
  SwiftUI `.task`, so sampling ends when it closes. The palette timer is the only always-on part: one
  `ContinuousClock` read per summon and one `CADisplayLink` tick, invalidated on that tick.
- **Readings stay in memory.** Nothing is persisted, logged or sent; quitting clears the history.
- **Every number is what macOS reports.** Memory is `phys_footprint` from `task_info`, Activity
  Monitor's Memory column. CPU is `getrusage` time over wall time between samples, where 100% is one
  core. Uptime is from the process start time `sysctl` reports.

## How the palette is timed

`PaletteWindowController.show()` calls `PaletteOpenTimer.begin()` when the panel was hidden, so a mode
switch over an open palette is not counted, and `awaitFirstFrame(in:)` after ordering it front. The
first display-link tick after that is the first refresh the panel can appear on; the interval between
the two goes into `LatencySamples`, a pure ring of the last 20 with nearest-rank percentiles, so every
percentile is a latency that was actually measured. The first open after launch is slower, about
100 ms on an M5 Pro, because it builds the palette's views.

| Piece              | Layer   | Role                                                  |
| ------------------ | ------- | ----------------------------------------------------- |
| `LatencySamples`   | Model   | The last 20 latencies and their percentiles           |
| `ProcessUsage`     | Service | One reading of footprint, CPU time and start time     |
| `PaletteOpenTimer` | Service | Owned by `AppCore`; times each summon to first frame  |
| `PerformanceView`  | UI      | The window's grouped form, refreshed once a second    |

For comparing launchers on one Mac, see
[development.md](../development.md#benchmarking-launchers).
