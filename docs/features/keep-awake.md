# Keep Awake

Full replacement for Caffeine and Amphetamine: keeps the Mac awake indefinitely, for editable preset
durations, until a typed duration or time of day, while a chosen app runs, while downloads finish, or
automatically via triggers — including optional closed-lid (clamshell) mode without an external
display or power adapter. Lives in its own Settings › Keep Awake tab and can be turned completely
off.

## Invariants

- **One assertion at most, released on every way out.** `KeepAwakeSession` holds a single
  `IOPMAssertionCreateWithName` assertion; `stop()`, the end time, a mode change (which swaps it),
  disabling the feature, and termination all release it. A crash releases it too: power assertions die
  with the process.
- **Zero overhead when off or idle.** Disabling Keep Awake (`keepAwakeEnabled == false`) hides its
  commands, removes the status item, stops any active session, and tears down every IOKit power
  listener, `NSWorkspace` observer, display observer, `DispatchSource` file monitor, and timer. Even
  when enabled, each monitor attaches only when an active session or enabled trigger actually needs
  it.
- **The end time is wall-clock.** The expiry, pre-end warning, and schedule tasks sleep in slices of
  at most 30–60 seconds and re-read the clock, so a Mac that slept past a boundary catches up on wake.
- **Closed-lid mode always restores `disablesleep 0`.** Leaving `pmset -a disablesleep 1` enabled
  outlives the process, so Valcast restores `disablesleep 0` when the session ends, on app termination
  (`stopKeepAwakeForTermination()`), when Keep Awake is disabled, when battery drops below the
  closed-lid battery limit, and on next launch if the persisted `keepAwake.closedLidOwned` marker says
  a prior process exited unexpectedly while holding it. Current state is always read from `pmset -g`
  (`SleepDisabled`) rather than trusted from a local flag.
- **Battery heat warning once.** Enabling closed-lid mode while on battery prompts once via
  `DialogController` about heat buildup and ventilation before changing `disablesleep`.
- **Manual sessions always win over triggers.** An active manual session is never replaced or stopped
  by a trigger. Manually turning off a trigger-started session suppresses that trigger until it stops
  matching, so it never bounces immediately back on.
- **Active sessions survive updates and relaunches.** Manual sessions (`keepAwake.activeManualSession`)
  and active trigger suppressions (`keepAwake.suppressedTriggerIDs`) stay persisted across updates and
  relaunches until turned off, disabled, or expired; closed-lid mode still restores `disablesleep 0`
  before exiting and re-enables automatically on an explicit relaunch only when the approved privileged
  helper is installed.
- **`Model/` stays Foundation-only** and takes `now`, `calendar`, and system snapshots as injected
  parameters; `KeepAwakeTests` and `TimerTests` compile the shipped sources verbatim.
- **Starting or stopping always says so** with a HUD; ending on its own says why (or "Keep Awake
  Ended").

## Behaviour

### Menu bar item

Controlled by Settings › Keep Awake › Menu Bar:

- **Visibility:** Always, Only while active (default), or Never.
- **Icon & countdown:** Distinct inactive (`cup.and.saucer`) vs active (`cup.and.heat.waves.fill`)
  cup icon, with optional monospaced remaining-time countdown text beside it during timed sessions
  (wakes once per minute while ≥ 1 minute remains, once per second in the final minute).
- **Click action:** Either left-click toggles with the default duration and right/Option/Control-click
  opens the menu (Caffeine style), or left-click opens the menu and right/Option/Control-click toggles
  (Amphetamine style).
- **Menu:** Rebuilt lazily in `menuNeedsUpdate`: status line (including active trigger or closed-lid
  state), Turn Off & Extend (+15m / +1h) when active, Indefinitely, user-editable preset durations,
  Custom Duration / Until Time… (opens `KeepAwakeScreen`), While App Is Running submenu (running
  regular apps with icons), While Downloading (watches `~/Downloads` for `.download`, `.crdownload`,
  `.part`, `.opdownload`, `.filepart` with a 10-second grace period), per-session Allow Display Sleep
  and Keep Awake With Lid Closed toggles, and Keep Awake Settings….

### Commands

| Command                            | Does                                                          |
| ---------------------------------- | ------------------------------------------------------------- |
| Toggle Keep Awake                  | Starts with the default duration, or turns off when active    |
| Keep Awake Indefinitely            | Starts an untimed session                                     |
| Keep Awake for 15 Minutes / 1 / 2h | Starts a timed session                                        |
| Keep Awake Until…                  | Opens the Keep Awake screen; the search field is the end time |
| Keep Awake While Downloading       | Keeps awake until downloads finish                            |
| Toggle Keep Awake Closed-Lid Mode  | Toggles clamshell `disablesleep` for the active session       |
| Turn Off Keep Awake                | Ends the active session (and suppresses an active trigger)    |

All action commands ask before a deeplink runs them (`DeepLinkConsentPolicy`); Keep Awake Until…
only opens a screen.

### Session options & safety

- **Prevent:** Display and system sleep (`PreventUserIdleDisplaySleep`) or system sleep only
  (`PreventUserIdleSystemSleep`).
- **Keep status active:** Periodically calls `IOPMAssertionDeclareUserActivity` every 45 seconds while
  a session is active so chat apps do not mark the user away (never moves the mouse cursor).
- **Warn before ending:** Posts a HUD banner and Notification Center alert N minutes before a timed
  session expires.
- **Battery & power cutoffs:** End session when battery drops below N% (on battery only, observed via
  IOKit `IOPSNotificationCreateRunLoopSource`), end session when power adapter disconnects, and end
  closed-lid mode below its battery threshold.
- **Triggers:** Individually toggleable rules in Settings for running/frontmost application, AC power
  adapter, external display (`CGDisplayIsBuiltin == 0`), and weekly schedules (supporting overnight
  windows such as 22:00–02:00).

### Closed-lid privileged helper

Preventing sleep with the lid closed requires `pmset -a disablesleep 1` as root. Valcast embeds a
minimal launch daemon (`Contents/Helpers/KeepAwakeHelper`) and launchd plist
(`Contents/Library/LaunchDaemons/<bundle-id>.keepawake.plist`), registered on demand with
`SMAppService.daemon(plistName:)`:

1. In Settings › Keep Awake › Closed-Lid Mode, click **Install Helper…** and approve Valcast in
   **System Settings › General › Login Items & Extensions**.
2. Once approved, Valcast talks to `KeepAwakeHelper` over privileged XPC (`KeepAwakeDaemonProtocol`),
   which exposes only two operations (`setSleepDisabled` and `readSleepDisabled`) and validates every
   caller via `NSXPCConnection.setCodeSigningRequirement(_:)` against Valcast's bundle identifier and
   Apple Developer Team ID.
3. If the daemon is not installed, not approved, or unavailable (for example in local self-signed or
   unsigned dev builds — see [signing.md](../signing.md#privileged-keep-awake-helper)), Valcast falls
   back to `NSAppleScript` `do shell script "/usr/bin/pmset -a disablesleep …" with administrator
   privileges`. Valcast never writes `sudoers` files.

## Layout

| Path                                      | Role                                                                |
| ----------------------------------------- | ------------------------------------------------------------------- |
| `Model/KeepAwakeRequest.swift`            | `KeepAwakeMode` and typed-text → end date                           |
| `Model/KeepAwakePreferences.swift`        | Visibility, click action, preset/threshold sanitization             |
| `Model/KeepAwakeTrigger.swift`            | Triggers and weekly schedule matching (including overnight spans)   |
| `Model/KeepAwakePolicy.swift`             | Precedence, suppression, battery/power cutoffs, download tracker    |
| `Model/PmsetParser.swift`                 | Pure `pmset -g` `SleepDisabled` parser                              |
| `Model/KeepAwakeCountdown.swift`          | Compact menu-bar countdown label and minute/second tick cadence     |
| `Helper/KeepAwakeHelper.swift`            | Privileged `SMAppService` XPC daemon (`pmset -a disablesleep` only) |
| `Service/KeepAwakeDaemonProtocol.swift`   | Shared XPC contract and channel-keyed service/plist names           |
| `Service/KeepAwakeSession.swift`          | Single IOKit assertion, user-activity nudge, wall-clock expiry      |
| `Service/KeepAwakeClosedLidService.swift` | `SMAppService` daemon XPC, AppleScript fallback, crash recovery     |
| `Service/KeepAwakePowerMonitor.swift`     | Lazy IOKit power-source listener                                    |
| `Service/KeepAwakeDisplayMonitor.swift`   | Lazy screen-parameter display listener                              |
| `Service/KeepAwakeAppMonitor.swift`       | Lazy `NSWorkspace` launch/quit/frontmost listener                   |
| `Service/KeepAwakeDownloadMonitor.swift`  | Active-only `~/Downloads` `DispatchSource` watcher                  |
| `Service/KeepAwakeAlertRunner.swift`      | Pre-end `UNUserNotificationCenter` alert                            |
| `UI/KeepAwakeCoordinator.swift`           | Commands, lifecycle, triggers, closed-lid safety, HUDs              |
| `UI/KeepAwakeMenuBarController.swift`     | Status item, click routing, dynamic `NSMenu`                        |
| `UI/KeepAwakeScreen.swift`                | Palette screen for custom durations, presets, and downloads         |
| `Settings/KeepAwakeSettingsView.swift`    | Dedicated Settings › Keep Awake pane                                |
| `Settings/KeepAwakeTriggerEditorSheet.swift` | Sheet for adding and editing automatic triggers                  |
