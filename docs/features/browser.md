# Browser

Three palette screens search the user's web browsers: `Search Open Tabs`, `Search Bookmarks` and
`Search Browser History`. They cover Safari, Chrome, Arc, Brave, Edge, Vivaldi and Orion (tabs only).
Open tabs come over Apple Events. Bookmarks and history come from the browsers' own files, read off
the main actor. The feature ships **off** and is turned on in Settings › Browser.

## Invariants

- **A browser is never launched to be searched.** `BrowserTabAccess.running` asks
  `NSRunningApplication` first, and every script `BrowserTabScript` builds is wrapped in
  `if application id "…" is running`. A browser that quits between the check and the send is
  therefore not relaunched. Opening a bookmark or history row is the one place a browser may start,
  because that is what the user asked for.
- **Only ids and indexes are spliced into a script.** Page titles and URLs travel back as
  descriptors and are never sent out. `windowReference` leaves an integer id bare and quotes and
  escapes any other id, so Arc's string ids cannot end the literal early.
- **A missing permission is a row, never silence.** Error -1743 from a browser becomes an
  `automationDenied` notice. An unreadable Safari file, or a Chromium data folder macOS refuses to
  list (it can guard other apps' folders as it does Safari's), becomes a `fullDiskAccessRequired` notice.
  `BrowserRow.rows` puts notices before the pages, so they show whatever the query is, and
  activating one opens the matching Privacy & Security pane.
- **History is read from a private copy, never from the live file.** `BrowserLibraryScanner` copies
  `History` / `History.db` together with their `-wal` and `-journal` files into a fresh `0700`
  temp folder and removes the folder when the read ends. SQLite opens the copy read-write so that
  it can fold in the copied write-ahead log. The browser's own file is never locked or touched.
- **Every read is capped.** `BrowserBookmarkParser.limit` (20,000 per file),
  `BrowserHistoryReader.limit` (5,000 per profile) and `BrowserQuery.resultLimit` (200 rows) keep a
  pathological library from stalling the screen.
- **Results for an old open are dropped.** `BrowserSession.begin` bumps a generation, and
  `present` ignores results from an older one. Hiding the palette or leaving the screen calls
  `stop()`, which cancels the load and empties the session. `AppCore` tracks `PaletteState`, so no
  view needs to remember to do it.
- **Every open reads anew.** Like Menu Search, `onScreenOpening` calls `load`, so a restored
  screen does not show a stale tab list.
- **Habit can lift a row one match tier, never more.** `BrowserQuery.habit` (frequency plus a
  two-week recency half-life) is capped by `habitCeiling`, so a well-used page can outrank a
  slightly better match but never a title prefix or an exact match.
- **Turning the feature on is a capability grant.** `browserEnabled` has no `settings.json` key and
  is excluded from backups, because it leads to Automation prompts and file reads. The list of
  browsers (`browser.browsers`) and the commands' shortcuts and aliases (`browser.commands`) do
  travel with the file.
- **No network and no favicons.** Each row shows its browser's app icon. Nothing is fetched.

## Layout

| File                                     | Holds                                                                    |
| ---------------------------------------- | ------------------------------------------------------------------------ |
| `Model/BrowserApp.swift`                 | The supported browsers: bundle id, script dialect, Chromium data path   |
| `Model/BrowserItem.swift`                | One tab, bookmark or history row, and its search fields                 |
| `Model/BrowserTabScript.swift`           | The list, switch and close AppleScript, and tab-index bookkeeping       |
| `Model/BrowserBookmarkParser.swift`      | Chromium `Bookmarks` JSON and Safari `Bookmarks.plist`                  |
| `Model/BrowserHistoryReader.swift`       | Chromium and Safari history queries over libsqlite3                     |
| `Model/ChromiumProfiles.swift`           | Which folders are profiles, and their names from `Local State`          |
| `Model/BrowserQuery.swift`               | Ranking: match quality plus habit; merging and de-duplication           |
| `Model/BrowserNotice.swift`              | The permission notices and their text                                   |
| `Model/BrowserRow.swift`                 | A screen row: a notice or a page                                         |
| `Service/BrowserTabAccess.swift`         | Runs the scripts off-main and parses their descriptors                  |
| `Service/BrowserLibraryScanner.swift`    | Finds the files, copies history, reports Full Disk Access               |
| `Service/BrowserSession.swift`           | The screen's observable rows, filtered per query                        |
| `UI/BrowserCoordinator.swift`            | Commands, loading, activation, ⌘W close, copy actions                   |
| `UI/BrowserScreen.swift`, `BrowserList`  | The palette screen and its rows                                         |
| `Settings/BrowserSettingsView.swift`     | The switch, the browser list and the permission status                  |

## Behaviour

- **Activating a tab** brings its window to the front and selects the tab, then activates the
  browser. Safari and Orion set `current tab`, Chromium browsers set `active tab index`, and Arc
  `select`s the tab.
- **⌘W** on Search Open Tabs closes the selected tab, and the later tabs' indexes shift down in
  place (`BrowserTabScript.removing`). On any other screen, ⌘W still closes the palette.
- **⌘↵ copies the URL**; ⇧⌘T copies the title. Both are also in the ⌘K menu.
- **Profiles** are labelled only when a browser has more than one, using the name from Chromium's
  `Local State`.
- **Safari's built-in lists** (`BookmarksBar`, `BookmarksMenu`, `com.apple.ReadingList`) are shown
  under their localized names.
- **Deep links** that pass text open each screen with the text already typed in the query field.

## In the launcher

With **Show open tabs in launcher** on (`browserTabsShowInLauncher`, off by default), every launcher
summon reads the tabs of running browsers that Automation already allows, never prompting
(`BrowserTabAccess.listAuthorized`), and a query of two
characters or more adds an **Open Tabs** section of up to three hits after Files and Contacts. The
copy is dropped synchronously when the palette hides or the switch turns off, and a read that
finishes after either is discarded. A tab row is not an
`AppEntry`: like a file hit it has no `Kind`, alias, learned ranking or Hide from Search. ↵ switches
to the tab, ⌘↵ copies the URL, ⇧⌘T copies the title, and ⌘K offers the same menu as Search Open
Tabs; there ⌘W still closes the palette, so Close Tab is offered without it.

## Not done

- The browsers' Favicons databases are not read.
