# Keep Awake

Stops the Mac from sleeping, indefinitely, for 15 minutes, 1 or 2 hours, or until a typed duration or
time of day. Its commands live in Settings › Utilities.

## Invariants

- **One assertion at most, released on every way out.** `KeepAwakeSession` holds a single
  `IOPMAssertionCreateWithName` assertion; `stop()`, the end time, a mode change (which swaps it) and
  `AppCore.prepareForTermination()` all release it. A crash releases it too: power assertions die with
  the process.
- **The end time is wall-clock.** The expiry task sleeps in slices of at most 30 seconds and re-reads
  the clock, so a Mac that slept past the end turns Keep Awake off when it wakes rather than late.
- **`Model/KeepAwakeRequest` stays Foundation-only** and takes `now` and the calendar as parameters;
  `TimerTests` compiles it with the Timers model, whose duration parser it reuses.
- **Starting or stopping always says so** with a HUD; ending on its own says "Keep Awake Ended".

## Behaviour

| Command                       | Does                                                          |
| ----------------------------- | ------------------------------------------------------------- |
| Toggle Keep Awake             | On indefinitely, or off when on                               |
| Keep Awake for 15 Minutes / … | On until that much time has passed                            |
| Keep Awake Until…             | Opens the Keep Awake screen; the search field is the end time |

The screen reads "45m", "1h30", "17:30", "5pm" or "until 9" (in the eight UI languages): a duration
counts from now, a time of day is today if still ahead, otherwise tomorrow. Settings › Utilities picks
what is prevented (display and system sleep, or system sleep only) and whether a cup shows in the menu
bar while active; its menu shows the end time and turns Keep Awake off.

The toggle and the timed commands ask before a deeplink runs them (`DeepLinkConsentPolicy`): they act
outside Valcast. Keep Awake Until… only opens a screen.

## Layout

| Path                                  | Role                                                   |
| ------------------------------------- | ------------------------------------------------------ |
| `Model/KeepAwakeRequest.swift`        | `KeepAwakeMode` and typed-text → end date              |
| `Service/KeepAwakeSession.swift`      | The IOKit assertion and its expiry                     |
| `UI/KeepAwakeCoordinator.swift`       | Commands, HUDs, menu bar item, termination             |
| `UI/KeepAwakeMenuBarController.swift` | The status item                                        |
| `UI/KeepAwakeScreen.swift`            | The palette screen                                     |
| `Settings/KeepAwakeSettingsSection`   | Mode and menu bar switches, in `UtilitiesSettingsView` |
