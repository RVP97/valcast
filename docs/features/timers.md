# Timers

Countdown timers started from typed text ("25m", "1h30", "90s", "5 min tea"), any number at once.
Its commands live in Settings › Utilities.

## Invariants

- **A timer outlives the palette and the app.** `TimerStore` owns the timers, not the screen, and
  writes them to `timers.json` in Application Support after every change; a relaunch reloads them, and
  one that ended while Valcast was closed is announced at launch. The file is deleted when empty.
- **One wake-up for all timers.** The store schedules a single task for the soonest deadline and
  reschedules on every change, rather than one task per timer.
- **End times are wall-clock dates**, so a Mac that slept finishes the timer on wake, not late.
- **Notification permission is asked on the first timer started**, never at launch, and only while
  macOS has no answer yet. Denied, the HUD and sound still announce the end.
- **`Model/` stays Foundation-only**; `TimerTests` compiles it. Parsing takes no locale: the unit
  words of all eight UI languages are always understood.

## Behaviour

Start Timer and Show Timers open the same screen. Typing a duration puts a "Start Timer" row first;
the rest are running timers (soonest first, paused last) with a live countdown that ticks on each
deadline's own second marks, so rows flip together and 0:00 lands when the timer ends; paused rows
hold still. ↵ pauses or resumes,
⌃X cancels. A finished timer shows a HUD, posts a notification and, unless Settings › Utilities turns
it off, plays the Glass sound.

A bare number is minutes ("25"); a number after a unit is the next smaller unit ("1h30" is 90
minutes); "4:30" and "1:02:03" read as a clock. What is left after the duration becomes the label. The
longest timer is 100 hours.

## Layout

| Path                             | Role                                          |
| -------------------------------- | --------------------------------------------- |
| `Model/TimerRequest.swift`       | Duration and label parsing                    |
| `Model/TimerItem.swift`          | One timer, ordering, and the countdown text   |
| `Service/TimerStore.swift`       | Running timers, persistence, the wake-up task |
| `Service/TimerAlertRunner.swift` | Sound, notification permission and posting    |
| `UI/TimerCoordinator.swift`      | Start, pause, cancel, announce                |
| `UI/TimersScreen.swift`          | The palette screen                            |
| `Settings/TimersSettingsSection` | The sound switch, in `UtilitiesSettingsView`  |
