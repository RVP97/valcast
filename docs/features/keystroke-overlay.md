# Keystroke Overlay

Native macOS keystroke, shortcut, and mouse-click visualizer for demos, screencasts, tutorials, and
pairing. Code lives in `Valcast/Features/KeystrokeOverlay/`.

## Invariants

- **Off by default, zero overhead when disabled or on standby.** `keystrokeOverlayEnabled` defaults
  to `false` and is excluded from `settings.json` and backups as a local opt-in switch. While
  disabled, Valcast creates zero `NSEvent` monitors, zero overlay panels, zero click-ring panels,
  zero timers, zero menu bar items, and hides its launcher commands (`Toggle Keystroke Overlay`,
  `Toggle Keystroke Shortcuts-Only Mode`). Even when enabled, **no event capture runs on standby** —
  `KeystrokeEventMonitor` only installs global and local monitors while the user actively toggles
  Casting on. Disabling the feature or quitting performs complete teardown (an active casting session
  resumes only across an explicit in-app update/relaunch via a one-shot relaunch marker).
- **Automatic Secure Input suppression on every key event.** `KeystrokeEventMonitor` checks
  `IsSecureEventInputEnabled()` (`Carbon.HIToolbox`) on every `.keyDown` event before reading any
  characters, ensuring passwords, passkeys, 1Password/Keychain prompts, and terminal `sudo` entries
  are never decoded or displayed.
- **Per-app privacy exclusion list.** Defaults to excluding major password managers
  (`com.apple.Passwords`, `com.1password.1password`, `com.agilebits.onepassword7`,
  `com.bitwarden.desktop`, `com.apple.keychainaccess`) and lets users exclude any additional app.
  Matched case-insensitively against the frontmost app's bundle ID on every key and mouse event.
- **Click-through, non-activating 120 Hz HUD.** `KeystrokeOverlayPanel` uses
  `.borderless` + `.nonactivatingPanel`, `canBecomeKey = false`, `canBecomeMain = false`,
  `ignoresMouseEvents = true` (toggled to `false` only while the user explicitly unlocks drag
  positioning in Settings), `level = .statusBar + 1`, and
  `[.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]`.
- **Deep-link consent required.** Both `Toggle Keystroke Overlay` and
  `Toggle Keystroke Shortcuts-Only Mode` require consent in `DeepLinkConsentPolicy`, so an external
  URL can never silently start keystroke observation.
- **Pure `Model/` layer.** `KeystrokeOverlayModels`, `KeystrokeGlyphFormatter`,
  `KeystrokeExclusionPolicy`, `KeystrokeTimelineEngine`, and `KeystrokeOverlayPlacement` import only
  `Foundation` (and `CoreGraphics` for placement geometry); `Tests/KeystrokeOverlayTests.swift`
  compiles them verbatim.

## Capture & coalescing

- **Shortcuts Only** (default): displays chords containing ⌘, ⌃, or ⌥ as well as special keys
  (`⎋`, `⏎`, `⇥`, `⌫`, `⌦`, arrows, Home/End/PageUp/PageDown, and F1–F20), hiding ordinary typed
  prose during coding demos. Modifiers format in canonical Apple order (`⌃⌥⇧⌘`), and macOS's
  implicit Fn flag on arrows and function keys is stripped.
- **All Keystrokes**: coalesces consecutive printable characters within `0.65s` into a readable
  pill, splitting on shortcuts, Return/Delete, pauses, or length cap.
- **Repeat aggregation**: identical consecutive shortcuts, arrows, special keys, or mouse badges
  within `1.2s` increment a live repeat badge (`×2`, `×3`, …) and extend the line's linger timer.
- **Lines fade out inside the panel.** A line grows in from 0.9 at the anchored corner (opacity only
  under Reduce Motion) and fades on expiry; the panel grows at once but shrinks, or orders out after
  the last line, only once `KeystrokeOverlayView.exitDuration` has passed, so no fade is clipped.
- **Optional mouse click visualizer**: when enabled, draws a subtle 120 Hz expanding click ring at
  the cursor (`MouseClickRingController`) and shows badges for modifier+clicks (`⌘ Click`),
  right-clicks (`Right Click`), and double/triple-clicks without cluttering the stack on plain left
  clicks.

## Appearance, positioning & menu bar

Three native visual themes adapt cleanly to both Dark and Light appearances: **Liquid Glass**
(native macOS 26/27 `GlassEffectView` over `Theme.Colors.panelScrim`), **Keycaps** (sculpted tactile
key caps with SF Symbols), and **Minimal Pill** (compact streamer pill). Size (`Small`, `Medium`,
`Large`), opacity (`40%–100%`), linger duration (`0.8s–4.0s`), max stacked lines (`1–5`), target
display (`Active Display` / `Primary Display`), 6 screen anchors, and an unlockable draggable custom
position are configured in **Settings › Keystroke Overlay**.

An optional menu bar status item (`KeystrokeOverlayMenuBarController`) appears while enabled,
highlighting active casting with a red recording indicator, offering one-click casting toggle,
capture mode switching, mouse-click toggle, and a direct jump to Settings.
