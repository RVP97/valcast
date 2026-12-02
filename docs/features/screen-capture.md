# Screen Capture

Three launcher commands, each bindable to a global shortcut like any built-in command: **Capture Text
from Screen** reads the text (or a QR code or barcode) in a region and copies it, **Capture
Screenshot to Clipboard** copies a region or window as a PNG and can also save it to a folder, and
**Ask AI About Screen** opens a new AI Chat with a region or window attached. All three start from
the same full-screen selector. The feature is off by default and lives in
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
`ScreenCaptureRunner` off the main actor, then recognizes, delivers or hands the PNG to
`AIChatCoordinator.askAbout(screenshot:)`. Turning the feature off hides every command and cancels a
run in flight. Ask AI About Screen also needs AI on, so it is listed only while both switches are,
and AppCore re-applies the pane's commands when either moves.

Ask AI About Screen never touches the pasteboard or a folder: the capture goes straight into a new
chat in the AI Chat window as a staged picture, through the same path a pasted image takes, so it
is bounded by `AIAttachmentBudget` and sends nothing until the reader writes a question and sends
it. A chat whose route takes no images opens empty and says so, as pasting a picture would.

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
