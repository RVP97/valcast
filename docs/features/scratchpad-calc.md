# Calculator Scratchpad

A native natural-language multi-line notepad calculator with live split-aligned results, variables, block aggregates, comprehensive unit conversions, live currencies, dates/timezones, math functions, number bases, bitwise operators, and color conversions.

## Invariants

- **Zero-cost opt-in:** `scratchpadCalcEnabled` defaults to `false` and is excluded from `settings.json` (`SettingsFileKey`) and settings backups (`SettingsBackupCoverage`). While disabled, no sheets are loaded into memory, no status item or popover exists, no window is allocated, and the launcher commands are hidden. Toggling off flushes pending edits synchronously, tears down every UI surface, and releases all sheet state.
- **Pure Foundation `Model/`:** Everything under `Tinycast/Features/ScratchpadCalc/Model/` imports only `Foundation`, takes the clock, calendar, timezone, CSS context, and currency rate table as injected parameters, and compiles standalone in `Tests/ScratchpadCalcTests.swift`.
- **Single currency rate source:** `ScratchpadCalcCoordinator` projects `AppCore.currencyRates.rates` into `ScratchpadRateTable`. The scratchpad never performs its own network requests and never modifies `Tinycast/Features/Calculator/`.
- **Flush before release:** Every sheet edit is debounced (300 ms) and written atomically to `AppPaths.applicationSupport()/scratchpad-calc.json`. Closing the window, closing the menu bar popover, disabling the feature, or terminating the app calls `store.flush()` synchronously first.
- **Line-locked split alignment:** The right-hand results column reads `NSLayoutManager.lineFragmentUsedRect` and the glyph baseline for each logical line's first glyph inside one shared scroll view, and draws each answer on that baseline, so results stay aligned even when long lines wrap or the font size changes.
- **Typing cost is one line:** syntax colouring restyles only lines whose text or spans changed (a font change or a replaced string restyles all), and the split relayouts synchronously once per keystroke so the caret can scroll; every other relayout coalesces into the next layout pass.

## Syntax & Capabilities

- **Prose & Labels:** Blank lines, `# Headings`, `//` comments, and `--` comments pass through cleanly. Leading labels (`Rent: $1800 / 2`) and inline prose (`3 coffees at $4.50 + 15% tip`, `100 plus 20 times 3`, `half of 480`, `double 35`, `12k + 3.5M`) evaluate naturally.
- **Variables & Reactivity:** Assignments (`tax = 16%`, `price = $250`, `total = price + tax`) support Unicode, `_`, and `$` identifiers. Editing any line re-evaluates all downstream lines in under a millisecond; self-references and circular references fail cleanly. Reassigning `em = 20px` or `ppi = 326` updates CSS conversions for subsequent lines.
- **Block Aggregates & `prev`:** `prev` references the previous calculated line. `sum` / `total` and `avg` / `average` aggregate consecutive calculated lines since the last blank line or heading, converting compatible units and currencies automatically.
- **Percentages:** Supports `20% of 150`, `150 + 20%`, `150 - 20%`, `20% off 150`, `20% on 150`, `50 as a % of 200`, `50 is what % of 200`, `30 is 20% of what`, and `120 to 150 as %`.
- **Units & Compound Arithmetic:** Length, Area, Volume, Mass, Temperature (exact affine), Time, Speed, Data / Storage (SI & IEC), Data Rate, CSS (`px`, `pt`, `em`, `rem`, `pc` via base font size and PPI), Angles, Energy, Power, Pressure, and Frequency, plus smart arithmetic (`5 m + 30 cm`, `100 km / 2 hours`, `5 m * 4 m`).
- **Currencies:** ISO codes (`USD`, `MXN`, `EUR`, `GBP`, `JPY`, `BTC`, `ETH`, …) and currency symbols (`$`, `€`, `£`, `¥`, `₹`, `₽`, `₩`, `₺`, `R$`, `MX$`, …), with configurable default currency for bare `$`.
- **Dates & Timezones:** `now`, `today`, `tomorrow`, `yesterday`, date arithmetic (`today + 3 weeks`, `now + 2 days 5 hours`), date differences (`Dec 25 2026 - today in weeks`), world clocks (`time in London`, `time in Mexico City`), timezone conversions (`3:30pm EST in CDMX`, `14:00 UTC in Tokyo`), and `fromunix(...)`.
- **Math, Bases & Bitwise:** Standard math and trig functions (`sqrt`, `cbrt`, `abs`, `round`, `floor`, `ceil`, `sin`, `cos`, `tan`, `asin`, `acos`, `atan`, `sinh`, `cosh`, `tanh`, `ln`, `log`, `log10`, `log2`, `exp`, `pow`, `fact`, `5!`, `min`, `max`, `mod`), constants (`pi`, `e`, `tau`, `phi`), bases (`0xff`, `0b1010`, `0o77`, `in hex`/`bin`/`oct`/`dec`/`sci`), and bitwise `&`, `|`, `xor`, `~`, `<<`, `>>`.
- **Colors:** `#ff5733 in rgb`, `#ff5733 in hsl`, `rgb(255, 87, 51) in hex`, rendered with a live color swatch beside the result.

## Surfaces & Shortcuts

- **Floating Window (`ScratchpadCalcWindowController`):** Pinnable above other apps, collapsible sheets sidebar (`⌘\`), new sheet (`⌘N`), quick sheet switch (`⌘1`–`⌘9`), copy all with results (`⌘⇧C`), zoom font (`⌘+`/`⌘-`), click any result to copy, and Export as Markdown or Plain Text.
- **Menu Bar Popover (`ScratchpadCalcMenuBarController`):** Optional status item opening a compact live scratchpad popover on left-click and quick actions menu on right-click.
- **Launcher Commands:** `Calculator Scratchpad` (`command:scratchpad-calc`) and `New Calculation Sheet` (`command:new-calculation-sheet`), bindable to global hotkeys in Settings › Scratchpad Calc.
