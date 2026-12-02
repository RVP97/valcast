# Screen Capture

Two launcher commands, each bindable to a global shortcut like any built-in command: **Capture Text
from Screen** reads the text (or a QR code or barcode) in a region and copies it, and **Capture
Screenshot to Clipboard** copies a region or window as a PNG and can also save it to a folder. Both
start from the same full-screen selector. The feature is off by default and lives in
`Tinycast/Features/ScreenCapture/`.

## Invariants

- **Off by default, and only the pane turns it on.** `screenCaptureEnabled` is a capability grant: it
  has no `settings.json` key and is excluded from backups, so neither a file nor an import can switch
  screen reading on. `SettingsFileTests` and `SettingsBackupCoverage` hold that line.
- **The screen is read only when the user asks.** Nothing captures without a command run, and
  nothing runs while a selector is up. Without the Screen Recording grant the command explains it
  through `DialogController` (`core.confirm`) and opens System Settings; never `NSAlert`.
- **ScreenCaptureKit only.** A region goes through `SCScreenshotManager.captureScreenshot(rect:)`, a
  window through `SCContentFilter(desktopIndependentWindow:)`; never `CGWindowListCreateImage`.
- **Vision never runs in the app.** Recognition is the clipboard's `ClipboardTextHelper` in its
  `screen` mode, reached through `ClipboardTextWorker.run`, so OCR shares one implementation and its
  memory leaves with the helper. The capture reaches it as a scratch PNG that is removed either way.
- **The overlay is never in the capture.** The panels order out, then the capture waits
  `overlayClearance` (60 ms) for the window server to composite a frame without them.
- **A screenshot enters Clipboard History like any copy.** The PNG goes on the pasteboard unmarked;
  recognized text is copied only if the pasteboard has not changed since the run began.
- **Model is pure.** `Model/` imports Foundation and CoreGraphics only and takes the clock, calendar,
  screens and windows as parameters; `ScreenCaptureTests` compiles it directly.

## Flow

`ScreenCaptureCoordinator` (on `AppCore`) owns one run at a time: it hides the palette, checks the
grant, asks `ScreenCaptureOverlayController` for a `ScreenCaptureTarget`, captures with
`ScreenCaptureRunner` off the main actor, then either recognizes or delivers. Turning the feature off
hides both commands and cancels a run in flight.

## The selector

One borderless `ScreenCaptureOverlayPanel` per display at `WindowLevel.screenCaptureOverlay`, all
sharing one `@Observable` `ScreenCaptureSelectionSession`. The panel under the pointer becomes key so
Esc (and right-click) cancels; the outside is dimmed with `Theme.Colors.screenCaptureDim`, and the
selection shows its size in pixels. In the screenshot command Space toggles window-pick mode, which
highlights the frontmost normal-layer window under the pointer (read once with
`CGWindowListCopyWindowInfo`, which needs no grant). A drag shorter than
`ScreenCaptureGeometry.minimumSide` is a stray click and selects nothing.

Coordinates: the session works in AppKit global space (bottom-left origin); `end(at:)` pixel-aligns the
region on its screen's scale and flips it to the display space ScreenCaptureKit expects.

## Recognition

The helper's `screen <path> <codes|text>` mode answers with `ScreenCaptureReading.encoded`: a tag line
(`code` or `text`) and the payload, truncated on a character boundary to fit the worker's 32 KB pipe
cap. With **Copy QR codes and barcodes** on, `DetectBarcodesRequest` runs first and its first payload
wins; otherwise, or with no code found, the text extractor runs with automatic language detection.
Text keeps its line breaks; `ScreenCaptureReading.cleaned` trims trailing spaces and collapses blank
runs.

## Delivery

`ScreenCaptureHUDController` shows its own pill on `AppCore.pillPresenter`, leading with a small
thumbnail decoded from the PNG (never the full capture) or a checkmark, and a text preview or the
folder a screenshot was saved in. Failures go through `showMessage` with a tone.

Saving names the file `Screenshot <yyyy-MM-dd> at <HH.mm.ss>.png` (localized) and never overwrites:
`ScreenCaptureFileName.unique` appends ` (2)` and up. The folder is the chosen one or the Desktop;
`screenCapture.folder` is `null` for the Desktop and is a per-Mac setting that iCloud Sync does not
carry.

## Settings

The Screen Capture pane: the enable switch and a Screen Recording status row, **Copy QR codes and
barcodes** (on by default), **Save screenshots to a folder** (off) with its folder row, and the two
commands. `settings.json` carries `screenCapture.detectsCodes`, `.savesScreenshots`, `.folder` and
`.commands`.
