# Mouse Scroll

Native macOS smooth scrolling, independent mouse scroll direction, modifier routing, side-button
navigation, and per-app exceptions for external mice — replacing Mos and LinearMouse with zero
third-party dependencies and zero private APIs.

## Invariants

- **Off by default with zero idle overhead.** `AppSettings.mouseScrollEnabled` defaults to `false`.
  While off, `MouseScrollCoordinator` installs no `CGEventTap`, creates no `CADisplayLink`, adds no
  `NSWorkspace` activation observer, allocates no worker thread, and hides its three launcher
  commands. Toggling off or quitting tears down every resource immediately.
- **Zero idle wakeups while enabled.** `MouseScrollDisplayDriver` attaches a display-synchronized
  `CADisplayLink` (bound to the `NSScreen` under the cursor via `NSScreen.displayLink(target:selector:)`,
  up to 120 Hz ProMotion) only when a scroll impulse is queued, and invalidates it as soon as
  remaining displacement settles below `MouseScrollPhysicsEngine.settleEpsilon`.
- **Trackpad and Magic Mouse stay native.** `MouseScrollEventClassifier` only classifies an event as
  `.discreteMouseWheel` when `scrollWheelEventIsContinuous == 0`, `scrollWheelEventScrollPhase == 0`,
  and `scrollWheelEventMomentumPhase == 0`. Continuous trackpad gestures and Magic Mouse momentum
  pass through untouched so macOS Natural scrolling and inertia remain intact.
- **Zero synthetic feedback loops.** Every synthetic scroll event and button-remapped keyboard event
  carries `eventSourceUserData = MouseScrollTag.synthetic` (`0x5443_4D53`). The tap callback ignores
  tagged events before any policy runs.
- **Tap resilience.** On `.tapDisabledByTimeout` or `.tapDisabledByUserInput`, `MouseScrollTap`
  re-enables the tap immediately and resets transient physics, acceleration, and pressed-button state.
- **`Model/` is pure Foundation.** No file under `Tinycast/Features/MouseScroll/Model/` imports
  AppKit, SwiftUI, or CoreGraphics. `MouseScrollTests` compiles the shipped `Model/` files verbatim.
- **Capability grant stays local.** `mouseScrollEnabled` has no `settings.json` key and is excluded
  from settings backups so an import cannot arm global input interception.

## Architecture

| Layer       | Files                                                                                                                      |
| ----------- | -------------------------------------------------------------------------------------------------------------------------- |
| `Model/`    | `MouseScrollPreferences`, `MouseScrollEventClassifier`, `MouseScrollAcceleration`, `MouseScrollPhysicsEngine`, `MouseScrollPolicy` |
| `Service/`  | `MouseScrollDisplayDriver`, `MouseScrollTap`                                                                               |
| `UI/`       | `MouseScrollCoordinator`                                                                                                   |
| `Settings/` | `MouseScrollSettingsLabels`, `MouseScrollSettingsView`                                                                     |

## Physics and modifiers

- **Frame-rate-independent decay.** `MouseScrollPhysicsEngine` integrates remaining displacement with
  an exact exponential step (`1 - exp(-lambda * dt)`) and carries fractional sub-pixel remainders
  across frames, conserving total pixel travel identically at 60 Hz, 120 Hz, and 240 Hz. Reversing
  scroll direction cancels opposing queued displacement immediately.
- **Modifiers.** Configurable horizontal conversion (default `Shift`), speed boost (default
  `Option`, `2×`–`5×`), and raw bypass (default `Command`, keeping `⌘+Scroll` zoom native in
  browsers, editors, and design tools).
- **Mouse buttons.** Optional side-button navigation (`⌘[` / `⌘]` on buttons 4 and 5, standard or
  swapped) and optional middle-click mapping (`Default`, `Close Tab`, `New Tab`, `Navigate Back`).
- **Per-app exceptions.** Blocklist mode supports per-app scopes (`Bypass All`, `No Smooth`,
  `No Reverse`); allowlist mode restricts Mouse Scroll to listed apps.
