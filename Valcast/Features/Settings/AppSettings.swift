import SwiftUI

/// Delay before a closed palette pops to root; an unset key reads as `.immediately`.
enum PopToRootTimeout: Int, CaseIterable, Identifiable, Sendable {
    case immediately = 0
    case afterFive = 5
    case afterFifteen = 15
    case afterThirty = 30
    case afterSixty = 60
    case afterNinety = 90

    var id: Int { rawValue }

    var title: String {
        self == .immediately
            ? String(localized: "Immediately") : String(localized: "After \(rawValue) seconds")
    }

    var interval: TimeInterval { TimeInterval(rawValue) }
}

/// How early the join card appears, and how long past the start it stays. See UpcomingWindow.
enum JoinWindow: Int, CaseIterable, Identifiable, Sendable {
    case one = 1
    case two = 2
    case five = 5
    case ten = 10
    case fifteen = 15

    var id: Int { rawValue }

    var title: String { String(localized: "\(rawValue) minutes") }
}

/// How early the calendar item picks the next event up. Zero, which `integer(forKey:)` also
/// returns unset, keeps it for the rest of today.
enum MenuBarEvents: Int, CaseIterable, Identifiable, Sendable {
    case today = 0
    case two = 2
    case five = 5
    case ten = 10
    case thirty = 30

    var id: Int { rawValue }

    var title: String {
        self == .today ? String(localized: "Today") : String(localized: "\(rawValue) minutes before")
    }
}

/// The calendar's independent menu-bar presence. Zero matches an unset preference.
enum CalendarMenuBarDisplay: Int, CaseIterable, Identifiable, Sendable {
    case disabled = 0
    case meetingIcon = 1
    case meetingTitle = 2

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .disabled: String(localized: "Disabled")
        case .meetingIcon: String(localized: "Meeting Icon")
        case .meetingTitle: String(localized: "Meeting Title")
        }
    }
}

enum CalendarLauncherLimit: Int, CaseIterable, Identifiable, Sendable {
    case one = 1
    case three = 3
    case five = 5
    case all = 0

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .one, .three, .five: String(localized: "\(rawValue) next")
        case .all: String(localized: "All")
        }
    }

    var maximum: Int? { self == .all ? nil : rawValue }
}

/// Whether a started event remains in the menu bar long enough to show its time left.
enum HideCurrentEvent: Int, CaseIterable, Identifiable, Sendable {
    case dontHide = -1
    case automatically = 0
    case afterFive = 5
    case afterTen = 10
    case afterThirty = 30

    var id: Int { rawValue }

    var title: String {
        switch self {
        case .dontHide: String(localized: "Keep visible — show time left")
        case .automatically: String(localized: "Automatically")
        default: String(localized: "After \(rawValue) minutes")
        }
    }

    var hidesAtStart: Bool { self == .automatically }
    var minutes: Int? { rawValue > 0 ? rawValue : nil }
}

@MainActor
@Observable
final class AppSettings {
    @ObservationIgnored private let defaults = UserDefaults.standard
    private typealias Key = AppSettingsKey

    /// What `AppIndex` scans, in scan order; editing it re-indexes, being observed.
    var searchScopes: [String] {
        didSet { defaults.set(searchScopes, forKey: Key.searchScopes.rawValue) }
    }

    var launcherShowsSuggestions: Bool {
        didSet {
            defaults.set(launcherShowsSuggestions, forKey: Key.launcherShowsSuggestions.rawValue)
        }
    }

    /// How loose a fuzzy root-search hit may be and still show.
    var rootSearchSensitivity: SearchSensitivity {
        didSet {
            defaults.set(rootSearchSensitivity.rawValue, forKey: Key.rootSearchSensitivity.rawValue)
        }
    }

    /// Ships on, unlike every other feature switch: a launcher is expected to keep history.
    var clipboardEnabled: Bool {
        didSet { defaults.set(clipboardEnabled, forKey: Key.clipboardEnabled.rawValue) }
    }

    var clipboardTextSearchEnabled: Bool {
        didSet { defaults.set(clipboardTextSearchEnabled, forKey: Key.clipboardTextSearchEnabled.rawValue) }
    }

    /// Off by default: it sends each copied link's address to that link's own website.
    var clipboardLinkPreviewsEnabled: Bool {
        didSet {
            defaults.set(clipboardLinkPreviewsEnabled, forKey: Key.clipboardLinkPreviewsEnabled.rawValue)
        }
    }

    var clipboardRetention: ClipboardRetention {
        didSet {
            defaults.set(clipboardRetention.rawValue, forKey: Key.clipboardRetention.rawValue)
        }
    }

    /// Bundle IDs never recorded from; ordered, so the Settings list stays stable.
    var clipboardDisabledApps: [String] {
        didSet { defaults.set(clipboardDisabledApps, forKey: Key.clipboardDisabledApps.rawValue) }
    }

    /// What ↵ does on a clipboard entry; Paste takes the chord the chosen action leaves free.
    var clipboardDefaultAction: ClipboardDefaultAction {
        didSet {
            defaults.set(
                clipboardDefaultAction.rawValue, forKey: Key.clipboardDefaultAction.rawValue)
        }
    }

    var launchAtLogin: Bool {
        didSet { LaunchAtLogin.set(launchAtLogin) }
    }

    /// The launcher icon's visibility; dragging the icon out of the menu bar turns it off.
    var showInMenuBar: Bool {
        didSet { defaults.set(showInMenuBar, forKey: Key.showInMenuBar.rawValue) }
    }

    var showInDock: Bool {
        didSet { defaults.set(showInDock, forKey: Key.showInDock.rawValue) }
    }

    var automaticallyCheckForUpdates: Bool {
        didSet {
            defaults.set(
                automaticallyCheckForUpdates, forKey: Key.automaticallyCheckForUpdates.rawValue)
        }
    }

    /// The physical key remapped to the Hyper chord; `HyperKeyManager` reacts via its observer.
    var hyperKey: HyperKeyPhysicalKey {
        didSet { defaults.set(hyperKey.rawValue, forKey: Key.hyperKey.rawValue) }
    }

    var hyperKeyIncludesShift: Bool {
        didSet { defaults.set(hyperKeyIncludesShift, forKey: Key.hyperKeyIncludesShift.rawValue) }
    }

    var hyperKeyQuickPress: HyperKeyQuickPress {
        didSet {
            defaults.set(hyperKeyQuickPress.rawValue, forKey: Key.hyperKeyQuickPress.rawValue)
        }
    }

    var hyperKeySecureInputCompatibility: Bool {
        didSet {
            defaults.set(
                hyperKeySecureInputCompatibility,
                forKey: Key.hyperKeySecureInputCompatibility.rawValue)
        }
    }

    /// Preferred skin tone applied to modifier-capable emoji at render and copy time.
    var emojiSkinTone: EmojiSkinTone {
        didSet { defaults.set(emojiSkinTone.rawValue, forKey: Key.emojiSkinTone.rawValue) }
    }

    /// Grid density used when the emoji picker opens; in-session zoom remains temporary.
    var emojiGridColumns: EmojiGridColumns {
        didSet { defaults.set(emojiGridColumns.rawValue, forKey: Key.emojiGridColumns.rawValue) }
    }

    /// How long a closed palette keeps its state before popping back to the root launcher.
    var popToRootTimeout: PopToRootTimeout {
        didSet { defaults.set(popToRootTimeout.rawValue, forKey: Key.popToRootTimeout.rawValue) }
    }

    var escapeKeyBehavior: EscapeKeyBehavior {
        didSet { defaults.set(escapeKeyBehavior.rawValue, forKey: Key.escapeKeyBehavior.rawValue) }
    }

    /// Follow macOS, or pin Valcast to one appearance. Applied by `AppCore.applyAppearance()`.
    var appearance: AppAppearance {
        didSet { defaults.set(appearance.rawValue, forKey: Key.appearance.rawValue) }
    }

    /// The per-app key System Settings writes too, so the two never disagree.
    var language: AppLanguage {
        didSet { defaults.set([language.rawValue], forKey: Key.language.rawValue) }
    }

    /// Which separators the calculator reads and writes; `.system` follows Language & Region.
    var calcNumberStyle: CalcNumberStyle {
        didSet { defaults.set(calcNumberStyle.rawValue, forKey: Key.calcNumberStyle.rawValue) }
    }

    /// Which format lands on the pasteboard when pressing Return or Paste Answer in Calculator.
    var calcCopyFormat: CalcCopyFormat {
        didSet { defaults.set(calcCopyFormat.rawValue, forKey: Key.calcCopyFormat.rawValue) }
    }

    /// Scales the palette and its floating siblings only. Read through `InterfaceSize.metrics`.
    var interfaceSize: InterfaceSize {
        didSet {
            defaults.set(interfaceSize.rawValue, forKey: Key.interfaceSize.rawValue)
            let shift = Double(
                (oldValue.metrics.size.panelWidth - interfaceSize.metrics.size.panelWidth) / 2)
            if shift != 0 {
                palettePositions = palettePositions.mapValues { offset in
                    offset.count == 2 ? [offset[0] + shift, offset[1]] : offset
                }
            }
        }
    }

    /// Summon the launcher as a slim search bar that expands into the full list on typing.
    var compactMode: Bool {
        didSet { defaults.set(compactMode, forKey: Key.compactMode.rawValue) }
    }

    var compactBarCommands: [CommandID] {
        didSet { defaults.set(compactBarCommands.map(\.rawValue), forKey: Key.compactBarCommands.rawValue) }
    }

    /// Summon the palette on the display under the pointer instead of the one holding the menu bar.
    var openOnCursorScreen: Bool {
        didSet { defaults.set(openOnCursorScreen, forKey: Key.openOnCursorScreen.rawValue) }
    }

    var autoSwitchInputSourceID: String? {
        didSet {
            guard let autoSwitchInputSourceID else {
                defaults.removeObject(forKey: Key.autoSwitchInputSource.rawValue)
                return
            }
            defaults.set(autoSwitchInputSourceID, forKey: Key.autoSwitchInputSource.rawValue)
        }
    }

    /// Lets the panel be dragged by its top edge; off by default, so most launches never grab it.
    var paletteDraggable: Bool {
        didSet { defaults.set(paletteDraggable, forKey: Key.paletteDraggable.rawValue) }
    }

    /// Off, every surface changes at once; on, Reduce Motion still trims movement where it did.
    var animationsEnabled: Bool {
        didSet { defaults.set(animationsEnabled, forKey: Key.animationsEnabled.rawValue) }
    }

    var iconStyle: IconStyle {
        didSet { defaults.set(iconStyle.rawValue, forKey: Key.iconStyle.rawValue) }
    }

    /// Where a drag left the panel's top-left, per display and relative to it.
    var palettePositions: [String: [Double]] {
        didSet { defaults.set(palettePositions, forKey: Key.palettePosition.rawValue) }
    }

    var paletteExpandedCenterDisplays: Set<String> {
        didSet {
            defaults.set(
                Array(paletteExpandedCenterDisplays),
                forKey: Key.paletteExpandedCenterDisplays.rawValue)
        }
    }

    func palettePosition(on display: String) -> CGPoint? {
        palettePositions[display].flatMap { $0.count == 2 ? CGPoint(x: $0[0], y: $0[1]) : nil }
    }

    func setPalettePosition(_ offset: CGPoint?, on display: String, expandedCenter: Bool) {
        if offset != nil && expandedCenter {
            paletteExpandedCenterDisplays.insert(display)
        } else {
            paletteExpandedCenterDisplays.remove(display)
        }
        guard let offset else {
            palettePositions.removeValue(forKey: display)
            return
        }
        palettePositions[display] = [offset.x, offset.y]
    }

    // Feature switches, off out of the box, and off means fully off.
    var fileSearchEnabled: Bool {
        didSet { defaults.set(fileSearchEnabled, forKey: Key.fileSearchEnabled.rawValue) }
    }

    var colorPickerEnabled: Bool {
        didSet { defaults.set(colorPickerEnabled, forKey: Key.colorPickerEnabled.rawValue) }
    }

    var colorPickerFormat: String {
        didSet { defaults.set(colorPickerFormat, forKey: Key.colorPickerFormat.rawValue) }
    }

    /// Tilde-abbreviated, so a backup taken on one machine still points somewhere on another.
    var fileSearchScopes: [String] {
        didSet { defaults.set(fileSearchScopes, forKey: Key.fileSearchScopes.rawValue) }
    }

    /// Only what the user added; the shipped rules are compiled into `FileSearchIgnoreList`.
    var fileSearchIgnorePatterns: [String] {
        didSet {
            defaults.set(fileSearchIgnorePatterns, forKey: Key.fileSearchIgnorePatterns.rawValue)
        }
    }

    var fileSearchRemovedDefaultPatterns: [String] {
        didSet {
            defaults.set(
                fileSearchRemovedDefaultPatterns,
                forKey: Key.fileSearchRemovedDefaultPatterns.rawValue)
        }
    }

    var fileSearchEffectiveIgnorePatterns: [String] {
        FileSearchIgnoreList.patterns(
            added: fileSearchIgnorePatterns, removedDefaults: fileSearchRemovedDefaultPatterns)
    }

    var fileSearchShowInLauncher: Bool {
        didSet {
            defaults.set(fileSearchShowInLauncher, forKey: Key.fileSearchShowInLauncher.rawValue)
        }
    }

    var fileSearchIncludesHiddenFiles: Bool {
        didSet {
            defaults.set(
                fileSearchIncludesHiddenFiles, forKey: Key.fileSearchIncludesHiddenFiles.rawValue)
        }
    }

    var notesEnabled: Bool {
        didSet { defaults.set(notesEnabled, forKey: Key.notesEnabled.rawValue) }
    }

    var dictationEnabled: Bool {
        didSet { defaults.set(dictationEnabled, forKey: Key.dictationEnabled.rawValue) }
    }

    var dictationMode: DictationMode {
        didSet { defaults.set(dictationMode.rawValue, forKey: Key.dictationMode.rawValue) }
    }

    var dictationModel: DictationModel {
        didSet { defaults.set(dictationModel.rawValue, forKey: Key.dictationModel.rawValue) }
    }

    /// Nil lets macOS follow the system input device as it changes.
    var dictationMicrophone: String? {
        didSet { defaults.set(dictationMicrophone, forKey: Key.dictationMicrophone.rawValue) }
    }

    var dictationDestination: DictationDestination {
        didSet { defaults.set(dictationDestination.rawValue, forKey: Key.dictationDestination.rawValue) }
    }

    var dictationAdaptsCapitalization: Bool {
        didSet {
            defaults.set(dictationAdaptsCapitalization, forKey: Key.dictationAdaptsCapitalization.rawValue)
        }
    }

    /// Off by default: chunked transcription costs extra inference while recording.
    var dictationLiveInsertion: Bool {
        didSet { defaults.set(dictationLiveInsertion, forKey: Key.dictationLiveInsertion.rawValue) }
    }

    var dictationPlaysSounds: Bool {
        didSet { defaults.set(dictationPlaysSounds, forKey: Key.dictationPlaysSounds.rawValue) }
    }

    var dictationIdleRelease: DictationIdleRelease {
        didSet { defaults.set(dictationIdleRelease.rawValue, forKey: Key.dictationIdleRelease.rawValue) }
    }

    var dictationLanguage: String? {
        didSet { defaults.set(dictationLanguage, forKey: Key.dictationLanguage.rawValue) }
    }

    var notesRendersMarkdown: Bool {
        didSet { defaults.set(notesRendersMarkdown, forKey: Key.notesRendersMarkdown.rawValue) }
    }

    var notesShowsFormattingBar: Bool {
        didSet { defaults.set(notesShowsFormattingBar, forKey: Key.notesShowsFormattingBar.rawValue) }
    }

    var notesShowsInMenuBar: Bool {
        didSet { defaults.set(notesShowsInMenuBar, forKey: Key.notesShowsInMenuBar.rawValue) }
    }

    /// The notes folder as the user wrote it, `~` allowed; nil keeps it in Application Support.
    var notesFolder: String? {
        didSet { defaults.set(notesFolder, forKey: Key.notesFolder.rawValue) }
    }

    /// Off by default: connecting a server is consent to run code Valcast did not write.
    var mcpEnabled: Bool {
        didSet { defaults.set(mcpEnabled, forKey: Key.mcpEnabled.rawValue) }
    }
    var aiEnabled: Bool {
        didSet { defaults.set(aiEnabled, forKey: Key.aiEnabled.rawValue) }
    }

    var customCommandsEnabled: Bool {
        didSet { defaults.set(customCommandsEnabled, forKey: Key.customCommandsEnabled.rawValue) }
    }

    /// With the feature on, controls only whether its launcher section appears.
    var customCommandsShowInLauncher: Bool {
        didSet {
            defaults.set(
                customCommandsShowInLauncher, forKey: Key.customCommandsShowInLauncher.rawValue)
        }
    }

    /// Also keyword-expansion consent, so it confirms first and never rides a backup.
    var snippetsEnabled: Bool {
        didSet { defaults.set(snippetsEnabled, forKey: Key.snippetsEnabled.rawValue) }
    }

    /// Off out of the box: on means Valcast may read a selection anywhere and type over it.
    var quickActionsEnabled: Bool {
        didSet { defaults.set(quickActionsEnabled, forKey: Key.quickActionsEnabled.rawValue) }
    }

    var snippetsShowInLauncher: Bool {
        didSet { defaults.set(snippetsShowInLauncher, forKey: Key.snippetsShowInLauncher.rawValue) }
    }

    /// The snippets folder as the user wrote it, `~` allowed; nil keeps it in Application Support.
    var snippetsFolder: String? {
        didSet { defaults.set(snippetsFolder, forKey: Key.snippetsFolder.rawValue) }
    }

    var snippetDefaultAction: SnippetDefaultAction {
        didSet { defaults.set(snippetDefaultAction.rawValue, forKey: Key.snippetDefaultAction.rawValue) }
    }

    var navigationEnabled: Bool {
        didSet { defaults.set(navigationEnabled, forKey: Key.navigationEnabled.rawValue) }
    }

    var menuSearchDisabledApps: [String] {
        didSet { defaults.set(menuSearchDisabledApps, forKey: Key.menuSearchDisabledApps.rawValue) }
    }

    /// Off: the Apple menu is the same on every app, so it would only pad every snapshot.
    var windowSwitcherStyle: WindowSwitcherStyle {
        didSet { defaults.set(windowSwitcherStyle.rawValue, forKey: Key.windowSwitcherStyle.rawValue) }
    }

    var menuSearchShowsAppleMenu: Bool {
        didSet {
            defaults.set(menuSearchShowsAppleMenu, forKey: Key.menuSearchShowsAppleMenu.rawValue)
        }
    }

    /// Consent to run third-party JavaScript: it confirms, defaults off, rides no backup.
    var extensionsEnabled: Bool {
        didSet { defaults.set(extensionsEnabled, forKey: Key.extensionsEnabled.rawValue) }
    }

    var extensionsShowInLauncher: Bool {
        didSet {
            defaults.set(extensionsShowInLauncher, forKey: Key.extensionsShowInLauncher.rawValue)
        }
    }

    /// Only an install from GitHub needs one — the store serves extensions already built.
    var extensionPackageManager: ExtensionPackageManager {
        didSet {
            defaults.set(
                extensionPackageManager.rawValue, forKey: Key.extensionPackageManager.rawValue)
        }
    }

    /// For a toolchain Valcast doesn't know — mise or Nix shims are the common case.
    var extensionCustomSearchPaths: [String] {
        didSet {
            defaults.set(
                extensionCustomSearchPaths, forKey: Key.extensionCustomSearchPaths.rawValue)
        }
    }

    /// Doubles as calendar-access consent, so only `CalendarCoordinator` may write it.
    var calendarEnabled: Bool {
        didSet { defaults.set(calendarEnabled, forKey: Key.calendarEnabled.rawValue) }
    }

    var calendarShowInLauncher: Bool {
        didSet {
            defaults.set(calendarShowInLauncher, forKey: Key.calendarShowInLauncher.rawValue)
        }
    }

    var calendarLauncherLimit: CalendarLauncherLimit {
        didSet {
            defaults.set(calendarLauncherLimit.rawValue, forKey: Key.calendarLauncherLimit.rawValue)
        }
    }

    /// Narrows the fetch itself rather than what is shown, so every surface reads the same days.
    var calendarSpan: MeetingSpan {
        didSet { defaults.set(calendarSpan.rawValue, forKey: Key.calendarSpan.rawValue) }
    }

    var joinWindowMinutes: JoinWindow {
        didSet { defaults.set(joinWindowMinutes.rawValue, forKey: Key.joinWindowMinutes.rawValue) }
    }

    /// Arms the app to open meeting links unattended, so only the Calendar pane's switch writes it.
    var autoJoinMeetings: Bool {
        didSet { defaults.set(autoJoinMeetings, forKey: Key.autoJoinMeetings.rawValue) }
    }

    var autoJoinConfirms: Bool {
        didSet { defaults.set(autoJoinConfirms, forKey: Key.autoJoinConfirms.rawValue) }
    }

    var autoJoinNamedProvidersOnly: Bool {
        didSet {
            defaults.set(
                autoJoinNamedProvidersOnly, forKey: Key.autoJoinNamedProvidersOnly.rawValue)
        }
    }

    /// Doubles as camera consent, so only the Calendar pane's switch writes it.
    var cameraPreview: Bool {
        didSet { defaults.set(cameraPreview, forKey: Key.cameraPreview.rawValue) }
    }

    /// Nil opens meeting links in the default browser.
    var meetingBrowserBundleID: String? {
        didSet {
            guard let meetingBrowserBundleID else {
                defaults.removeObject(forKey: Key.meetingBrowser.rawValue)
                return
            }
            defaults.set(meetingBrowserBundleID, forKey: Key.meetingBrowser.rawValue)
        }
    }

    var menuBarEvents: MenuBarEvents {
        didSet { defaults.set(menuBarEvents.rawValue, forKey: Key.menuBarEvents.rawValue) }
    }

    var calendarMenuBarDisplay: CalendarMenuBarDisplay {
        didSet {
            defaults.set(
                calendarMenuBarDisplay.rawValue, forKey: Key.calendarMenuBarDisplay.rawValue)
        }
    }

    var menuBarLinkedEventsOnly: Bool {
        didSet {
            defaults.set(
                menuBarLinkedEventsOnly, forKey: Key.menuBarLinkedEventsOnly.rawValue)
        }
    }

    var calendarMenuBarHidesWhenEmpty: Bool {
        didSet {
            defaults.set(
                calendarMenuBarHidesWhenEmpty, forKey: Key.calendarMenuBarHidesWhenEmpty.rawValue)
        }
    }

    var hideCurrentEvent: HideCurrentEvent {
        didSet { defaults.set(hideCurrentEvent.rawValue, forKey: Key.hideCurrentEvent.rawValue) }
    }

    /// Off means fully off: no launcher entries and no registered shortcut.
    var windowManagementEnabled: Bool {
        didSet {
            defaults.set(windowManagementEnabled, forKey: Key.windowManagementEnabled.rawValue)
        }
    }

    var windowManagementShowInLauncher: Bool {
        didSet {
            defaults.set(
                windowManagementShowInLauncher,
                forKey: Key.windowManagementShowInLauncher.rawValue)
        }
    }

    /// Points between tiled windows and the screen edge; `WindowPlacementEngine` caps it.
    var windowGap: Int {
        didSet { defaults.set(windowGap, forKey: Key.windowGap.rawValue) }
    }

    /// Its own flag: hiding 34 command rows must not also hide the layouts you wrote.
    var windowLayoutsShowInLauncher: Bool {
        didSet {
            defaults.set(
                windowLayoutsShowInLauncher, forKey: Key.windowLayoutsShowInLauncher.rawValue)
        }
    }

    var windowRoomsShowInLauncher: Bool {
        didSet {
            defaults.set(windowRoomsShowInLauncher, forKey: Key.windowRoomsShowInLauncher.rawValue)
        }
    }

    /// What re-triggering a half does: nothing, step its size, or walk it across the displays.
    var windowCycle: WindowCycle {
        didSet { defaults.set(windowCycle.rawValue, forKey: Key.windowCycle.rawValue) }
    }

    var windowWrapsDisplays: Bool {
        didSet { defaults.set(windowWrapsDisplays, forKey: Key.windowWrapsDisplays.rawValue) }
    }

    var windowKeepsProportions: Bool {
        didSet {
            defaults.set(windowKeepsProportions, forKey: Key.windowKeepsProportions.rawValue)
        }
    }

    /// Off means fully off: no launcher entries and no registered shortcut.
    var quicklinksEnabled: Bool {
        didSet { defaults.set(quicklinksEnabled, forKey: Key.quicklinksEnabled.rawValue) }
    }

    var quicklinksShowInLauncher: Bool {
        didSet {
            defaults.set(quicklinksShowInLauncher, forKey: Key.quicklinksShowInLauncher.rawValue)
        }
    }

    /// Off means the Shortcuts tool is never run, down to a bound shortcut running nothing.
    var appleShortcutsEnabled: Bool {
        didSet { defaults.set(appleShortcutsEnabled, forKey: Key.appleShortcutsEnabled.rawValue) }
    }

    /// Ask for a new window rather than a tab; off is the macOS default.
    var quicklinkOpensNewWindow: Bool {
        didSet {
            defaults.set(quicklinkOpensNewWindow, forKey: Key.quicklinkOpensNewWindow.rawValue)
        }
    }

    var quicklinkPassesSelectedText: Bool {
        didSet {
            defaults.set(
                quicklinkPassesSelectedText, forKey: Key.quicklinkPassesSelectedText.rawValue)
        }
    }

    var quicklinkConfirmsBeforeDelete: Bool {
        didSet {
            defaults.set(
                quicklinkConfirmsBeforeDelete, forKey: Key.quicklinkConfirmsBeforeDelete.rawValue)
        }
    }

    /// Whether the support window may reopen itself; off means never ask again.
    var supportRemindersEnabled: Bool {
        didSet { defaults.set(supportRemindersEnabled, forKey: Key.supportReminders.rawValue) }
    }

    /// Whether settings.json mirrors these settings; `AppCore` starts and stops the mirror.
    var settingsFileEnabled: Bool {
        didSet { defaults.set(settingsFileEnabled, forKey: Key.settingsFileEnabled.rawValue) }
    }

    /// Sends this Mac's data to iCloud, so only the iCloud Sync pane may turn it on.
    var iCloudSyncEnabled: Bool {
        didSet { defaults.set(iCloudSyncEnabled, forKey: Key.iCloudSyncEnabled.rawValue) }
    }

    /// The categories this Mac leaves out; stored as exclusions, so a new category starts synced.
    var iCloudSyncDisabledCategories: Set<SyncCategory> {
        didSet {
            defaults.set(
                iCloudSyncDisabledCategories.map(\.rawValue).sorted(),
                forKey: Key.iCloudSyncDisabledCategories.rawValue)
        }
    }

    var iCloudSyncOptedInCategories: Set<SyncCategory> {
        didSet {
            defaults.set(
                iCloudSyncOptedInCategories.map(\.rawValue).sorted(),
                forKey: Key.iCloudSyncOptedInCategories.rawValue)
        }
    }

    /// Rows a link from outside may run without asking; only `DeepLinkCoordinator` adds to it.
    var allowedDeepLinks: [String] {
        didSet { defaults.set(allowedDeepLinks, forKey: Key.allowedDeepLinks.rawValue) }
    }

    /// Off by default: reading another app's tabs and history is something the user opts into.
    var browserEnabled: Bool {
        didSet { defaults.set(browserEnabled, forKey: Key.browserEnabled.rawValue) }
    }

    /// `BrowserApp` raw values; every supported browser until the user narrows it.
    var browserApps: [String] {
        didSet { defaults.set(browserApps, forKey: Key.browserApps.rawValue) }
    }

    /// Off by default: reading tabs on every summon asks each browser over Apple Events.
    var browserTabsShowInLauncher: Bool {
        didSet { defaults.set(browserTabsShowInLauncher, forKey: Key.browserTabsShowInLauncher.rawValue) }
    }

    var screenCaptureEnabled: Bool {
        didSet { defaults.set(screenCaptureEnabled, forKey: Key.screenCaptureEnabled.rawValue) }
    }

    var screenCaptureDetectsCodes: Bool {
        didSet {
            defaults.set(screenCaptureDetectsCodes, forKey: Key.screenCaptureDetectsCodes.rawValue)
        }
    }

    var screenCaptureSavesScreenshots: Bool {
        didSet {
            defaults.set(
                screenCaptureSavesScreenshots, forKey: Key.screenCaptureSavesScreenshots.rawValue)
        }
    }

    /// The folder as the user wrote it, `~` allowed; nil saves to the Desktop, as macOS does.
    var screenCaptureFolder: String? {
        didSet { defaults.set(screenCaptureFolder, forKey: Key.screenCaptureFolder.rawValue) }
    }

    var screenCaptureQuickAccess: Bool {
        didSet {
            defaults.set(screenCaptureQuickAccess, forKey: Key.screenCaptureQuickAccess.rawValue)
        }
    }

    var screenCaptureQuickAccessCorner: ScreenCaptureQuickAccessCorner {
        didSet {
            defaults.set(
                screenCaptureQuickAccessCorner.rawValue,
                forKey: Key.screenCaptureQuickAccessCorner.rawValue)
        }
    }

    var screenCaptureTimerDelay: ScreenCaptureTimerDelay {
        didSet {
            defaults.set(screenCaptureTimerDelay.rawValue, forKey: Key.screenCaptureTimerDelay.rawValue)
        }
    }

    var screenCaptureFreezeScreen: Bool {
        didSet {
            defaults.set(screenCaptureFreezeScreen, forKey: Key.screenCaptureFreezeScreen.rawValue)
        }
    }

    var screenCaptureHideDesktopIcons: Bool {
        didSet {
            defaults.set(screenCaptureHideDesktopIcons, forKey: Key.screenCaptureHideDesktopIcons.rawValue)
        }
    }

    var screenCaptureRecordingFormat: ScreenCaptureRecordingFormat {
        didSet {
            defaults.set(
                screenCaptureRecordingFormat.rawValue,
                forKey: Key.screenCaptureRecordingFormat.rawValue)
        }
    }

    var screenCaptureRecordingAudio: Bool {
        didSet {
            defaults.set(screenCaptureRecordingAudio, forKey: Key.screenCaptureRecordingAudio.rawValue)
        }
    }

    /// Off keeps a finished recording out of the folder; it is still copied to the clipboard.
    var screenCaptureSavesRecordings: Bool {
        didSet {
            defaults.set(
                screenCaptureSavesRecordings, forKey: Key.screenCaptureSavesRecordings.rawValue)
        }
    }

    var screenCaptureMicrophone: ScreenCaptureMicrophone {
        didSet {
            defaults.set(screenCaptureMicrophone.rawValue, forKey: Key.screenCaptureMicrophone.rawValue)
        }
    }

    var screenCaptureRecordingCountdown: ScreenCaptureTimerDelay {
        didSet {
            defaults.set(
                screenCaptureRecordingCountdown.rawValue,
                forKey: Key.screenCaptureRecordingCountdown.rawValue)
        }
    }

    /// Off means no script folder is read or watched, and a bound script runs nothing.
    var scriptCommandsEnabled: Bool {
        didSet { defaults.set(scriptCommandsEnabled, forKey: Key.scriptCommandsEnabled.rawValue) }
    }

    /// Kept abbreviated, so a `~` folder survives a home directory that moves.
    var scriptCommandDirectories: [String] {
        didSet {
            defaults.set(scriptCommandDirectories, forKey: Key.scriptCommandDirectories.rawValue)
        }
    }

    var keepAwakeEnabled: Bool {
        didSet { defaults.set(keepAwakeEnabled, forKey: Key.keepAwakeEnabled.rawValue) }
    }

    var keepAwakeMode: KeepAwakeMode {
        didSet { defaults.set(keepAwakeMode.rawValue, forKey: Key.keepAwakeMode.rawValue) }
    }

    var keepAwakeMenuBarVisibility: KeepAwakeMenuBarVisibility {
        didSet {
            defaults.set(
                keepAwakeMenuBarVisibility.rawValue, forKey: Key.keepAwakeMenuBarVisibility.rawValue)
        }
    }

    var keepAwakeShowsCountdown: Bool {
        didSet {
            defaults.set(keepAwakeShowsCountdown, forKey: Key.keepAwakeShowsCountdown.rawValue)
        }
    }

    var keepAwakeClickAction: KeepAwakeClickAction {
        didSet {
            defaults.set(keepAwakeClickAction.rawValue, forKey: Key.keepAwakeClickAction.rawValue)
        }
    }

    var keepAwakeDefaultDuration: Int {
        didSet {
            defaults.set(keepAwakeDefaultDuration, forKey: Key.keepAwakeDefaultDuration.rawValue)
        }
    }

    var keepAwakePresets: [Int] {
        didSet { defaults.set(keepAwakePresets, forKey: Key.keepAwakePresets.rawValue) }
    }

    var keepAwakeStartAtLaunch: Bool {
        didSet {
            defaults.set(keepAwakeStartAtLaunch, forKey: Key.keepAwakeStartAtLaunch.rawValue)
        }
    }

    var keepAwakeNudgeUserActivity: Bool {
        didSet {
            defaults.set(
                keepAwakeNudgeUserActivity, forKey: Key.keepAwakeNudgeUserActivity.rawValue)
        }
    }

    var keepAwakeEndingWarningMinutes: Int {
        didSet {
            defaults.set(
                keepAwakeEndingWarningMinutes, forKey: Key.keepAwakeEndingWarningMinutes.rawValue)
        }
    }

    var keepAwakeEndOnLowBattery: Bool {
        didSet {
            defaults.set(keepAwakeEndOnLowBattery, forKey: Key.keepAwakeEndOnLowBattery.rawValue)
        }
    }

    var keepAwakeLowBatteryThreshold: Int {
        didSet {
            defaults.set(
                keepAwakeLowBatteryThreshold, forKey: Key.keepAwakeLowBatteryThreshold.rawValue)
        }
    }

    var keepAwakeEndOnPowerDisconnect: Bool {
        didSet {
            defaults.set(
                keepAwakeEndOnPowerDisconnect, forKey: Key.keepAwakeEndOnPowerDisconnect.rawValue)
        }
    }

    var keepAwakeClosedLidDefault: Bool {
        didSet {
            defaults.set(keepAwakeClosedLidDefault, forKey: Key.keepAwakeClosedLidDefault.rawValue)
        }
    }

    var keepAwakeEndClosedLidOnLowBattery: Bool {
        didSet {
            defaults.set(
                keepAwakeEndClosedLidOnLowBattery,
                forKey: Key.keepAwakeEndClosedLidOnLowBattery.rawValue)
        }
    }

    var keepAwakeClosedLidBatteryThreshold: Int {
        didSet {
            defaults.set(
                keepAwakeClosedLidBatteryThreshold,
                forKey: Key.keepAwakeClosedLidBatteryThreshold.rawValue)
        }
    }

    var keepAwakeTriggers: [KeepAwakeTrigger] {
        didSet {
            if let data = try? JSONEncoder().encode(keepAwakeTriggers) {
                defaults.set(data, forKey: Key.keepAwakeTriggers.rawValue)
            }
        }
    }

    var timersPlaySound: Bool {
        didSet { defaults.set(timersPlaySound, forKey: Key.timersPlaySound.rawValue) }
    }

    /// Consent as well as a switch: no contact is read while it is off.
    var contactsEnabled: Bool {
        didSet { defaults.set(contactsEnabled, forKey: Key.contactsEnabled.rawValue) }
    }

    var contactsShowInLauncher: Bool {
        didSet { defaults.set(contactsShowInLauncher, forKey: Key.contactsShowInLauncher.rawValue) }
    }

    var notchEnabled: Bool {
        didSet { defaults.set(notchEnabled, forKey: Key.notchEnabled.rawValue) }
    }

    var notchScreenMode: NotchScreenMode {
        didSet { defaults.set(notchScreenMode.rawValue, forKey: Key.notchScreenMode.rawValue) }
    }

    var notchNonNotchStyle: NotchNonNotchStyle {
        didSet {
            defaults.set(notchNonNotchStyle.rawValue, forKey: Key.notchNonNotchStyle.rawValue)
        }
    }

    var notchIslandMaterial: NotchIslandMaterial {
        didSet {
            defaults.set(notchIslandMaterial.rawValue, forKey: Key.notchIslandMaterial.rawValue)
        }
    }

    var notchHomeLayout: NotchHomeLayout {
        didSet { defaults.set(notchHomeLayout.rawValue, forKey: Key.notchHomeLayout.rawValue) }
    }

    /// Off by default: no face view or mood deadline exists while disabled.
    var notchShowsAgentFace: Bool {
        didSet { defaults.set(notchShowsAgentFace, forKey: Key.notchShowsAgentFace.rawValue) }
    }

    var notchShowInFullScreen: Bool {
        didSet { defaults.set(notchShowInFullScreen, forKey: Key.notchShowInFullScreen.rawValue) }
    }

    var notchOpenOnHover: Bool {
        didSet { defaults.set(notchOpenOnHover, forKey: Key.notchOpenOnHover.rawValue) }
    }

    var notchHoverDelay: NotchHoverDelay {
        didSet { defaults.set(notchHoverDelay.rawValue, forKey: Key.notchHoverDelay.rawValue) }
    }

    var notchHapticsEnabled: Bool {
        didSet { defaults.set(notchHapticsEnabled, forKey: Key.notchHapticsEnabled.rawValue) }
    }

    var notchShowsNowPlaying: Bool {
        didSet { defaults.set(notchShowsNowPlaying, forKey: Key.notchShowsNowPlaying.rawValue) }
    }

    var notchShowsTimers: Bool {
        didSet { defaults.set(notchShowsTimers, forKey: Key.notchShowsTimers.rawValue) }
    }

    var notchShowsKeepAwake: Bool {
        didSet { defaults.set(notchShowsKeepAwake, forKey: Key.notchShowsKeepAwake.rawValue) }
    }

    var notchShowsCharging: Bool {
        didSet { defaults.set(notchShowsCharging, forKey: Key.notchShowsCharging.rawValue) }
    }

    var notchShowsVolumeHUD: Bool {
        didSet { defaults.set(notchShowsVolumeHUD, forKey: Key.notchShowsVolumeHUD.rawValue) }
    }

    var notchShowsBatteryHUD: Bool {
        didSet { defaults.set(notchShowsBatteryHUD, forKey: Key.notchShowsBatteryHUD.rawValue) }
    }

    var notchShowsTimerFinishedHUD: Bool {
        didSet {
            defaults.set(
                notchShowsTimerFinishedHUD, forKey: Key.notchShowsTimerFinishedHUD.rawValue)
        }
    }

    /// Off by default: no hook socket listens and no agent session is tracked while disabled.
    var notchAIAgentsEnabled: Bool {
        didSet { defaults.set(notchAIAgentsEnabled, forKey: Key.notchAIAgentsEnabled.rawValue) }
    }

    /// Off by default: no process tap, listener or levels file is touched while disabled.
    var notchVolumeMixerEnabled: Bool {
        didSet { defaults.set(notchVolumeMixerEnabled, forKey: Key.notchVolumeMixerEnabled.rawValue) }
    }

    /// Off by default: nothing about the playing track leaves the Mac while disabled.
    var notchLyricsEnabled: Bool {
        didSet { defaults.set(notchLyricsEnabled, forKey: Key.notchLyricsEnabled.rawValue) }
    }

    /// Off by default: no Core Audio listener runs while the microphone indicator is off.
    var notchShowsMicrophone: Bool {
        didSet { defaults.set(notchShowsMicrophone, forKey: Key.notchShowsMicrophone.rawValue) }
    }

    /// Off by default: Downloads is never listed or watched while disabled.
    var notchShowsDownloadsHUD: Bool {
        didSet { defaults.set(notchShowsDownloadsHUD, forKey: Key.notchShowsDownloadsHUD.rawValue) }
    }

    /// Off by default: the screenshot folder is never listed or watched while disabled.
    var notchShowsScreenshotsHUD: Bool {
        didSet { defaults.set(notchShowsScreenshotsHUD, forKey: Key.notchShowsScreenshotsHUD.rawValue) }
    }

    /// Off by default: no IORegistry walk or DDC/CI transfer happens while disabled.
    var notchDisplayControlEnabled: Bool {
        didSet { defaults.set(notchDisplayControlEnabled, forKey: Key.notchDisplayControlEnabled.rawValue) }
    }

    /// Off by default: zero status items, event monitors, or scans run while disabled.
    var menuBarEnabled: Bool {
        didSet { defaults.set(menuBarEnabled, forKey: Key.menuBarEnabled.rawValue) }
    }

    var menuBarDisplayMode: MenuBarDisplayMode {
        didSet { defaults.set(menuBarDisplayMode.rawValue, forKey: Key.menuBarDisplayMode.rawValue) }
    }

    var menuBarAlwaysHiddenEnabled: Bool {
        didSet {
            defaults.set(
                menuBarAlwaysHiddenEnabled, forKey: Key.menuBarAlwaysHiddenEnabled.rawValue)
        }
    }

    var menuBarToggleIcon: MenuBarToggleIcon {
        didSet { defaults.set(menuBarToggleIcon.rawValue, forKey: Key.menuBarToggleIcon.rawValue) }
    }

    var menuBarShowOnHover: Bool {
        didSet { defaults.set(menuBarShowOnHover, forKey: Key.menuBarShowOnHover.rawValue) }
    }

    var menuBarShowOnClick: Bool {
        didSet { defaults.set(menuBarShowOnClick, forKey: Key.menuBarShowOnClick.rawValue) }
    }

    var menuBarShowOnScroll: Bool {
        didSet { defaults.set(menuBarShowOnScroll, forKey: Key.menuBarShowOnScroll.rawValue) }
    }

    var menuBarAutoRehide: Bool {
        didSet { defaults.set(menuBarAutoRehide, forKey: Key.menuBarAutoRehide.rawValue) }
    }

    var menuBarRehideDelay: MenuBarRehideDelay {
        didSet { defaults.set(menuBarRehideDelay.rawValue, forKey: Key.menuBarRehideDelay.rawValue) }
    }

    var shelfEnabled: Bool {
        didSet { defaults.set(shelfEnabled, forKey: Key.shelfEnabled.rawValue) }
    }

    var shelfShakeToSummon: Bool {
        didSet { defaults.set(shelfShakeToSummon, forKey: Key.shelfShakeToSummon.rawValue) }
    }

    var shelfShakeSensitivity: ShelfShakeSensitivity {
        didSet { defaults.set(shelfShakeSensitivity.rawValue, forKey: Key.shelfShakeSensitivity.rawValue) }
    }

    var shelfShakeModifier: ShelfShakeModifier {
        didSet { defaults.set(shelfShakeModifier.rawValue, forKey: Key.shelfShakeModifier.rawValue) }
    }

    var shelfShowsInMenuBar: Bool {
        didSet { defaults.set(shelfShowsInMenuBar, forKey: Key.shelfShowsInMenuBar.rawValue) }
    }

    var shelfAutoCloseWhenEmpty: Bool {
        didSet { defaults.set(shelfAutoCloseWhenEmpty, forKey: Key.shelfAutoCloseWhenEmpty.rawValue) }
    }

    var shelfDefaultLayout: ShelfLayoutMode {
        didSet { defaults.set(shelfDefaultLayout.rawValue, forKey: Key.shelfDefaultLayout.rawValue) }
    }

    var shelfInstantActions: [String] {
        didSet { defaults.set(shelfInstantActions, forKey: Key.shelfInstantActions.rawValue) }
    }

    var shelfDefaultResizePreset: ShelfImageResizePreset {
        didSet {
            defaults.set(shelfDefaultResizePreset.rawValue, forKey: Key.shelfDefaultResizePreset.rawValue)
        }
    }

    /// Consent as well as a switch: no folder is watched or modified while it is off.
    var folderRulesEnabled: Bool {
        didSet { defaults.set(folderRulesEnabled, forKey: Key.folderRulesEnabled.rawValue) }
    }

    var folderRulesPaused: Bool {
        didSet { defaults.set(folderRulesPaused, forKey: Key.folderRulesPaused.rawValue) }
    }

    /// Consent as well as a switch: no event tap or display link exists while it is off.
    var mouseScrollEnabled: Bool {
        didSet { defaults.set(mouseScrollEnabled, forKey: Key.mouseScrollEnabled.rawValue) }
    }

    var mouseScrollSmoothEnabled: Bool {
        didSet { defaults.set(mouseScrollSmoothEnabled, forKey: Key.mouseScrollSmoothEnabled.rawValue) }
    }

    var mouseScrollReverseVertical: Bool {
        didSet { defaults.set(mouseScrollReverseVertical, forKey: Key.mouseScrollReverseVertical.rawValue) }
    }

    var mouseScrollReverseHorizontal: Bool {
        didSet { defaults.set(mouseScrollReverseHorizontal, forKey: Key.mouseScrollReverseHorizontal.rawValue) }
    }

    var mouseScrollPreset: MouseScrollPreset {
        didSet { defaults.set(mouseScrollPreset.rawValue, forKey: Key.mouseScrollPreset.rawValue) }
    }

    var mouseScrollStepSize: Int {
        didSet { defaults.set(mouseScrollStepSize, forKey: Key.mouseScrollStepSize.rawValue) }
    }

    var mouseScrollDurationMs: Int {
        didSet { defaults.set(mouseScrollDurationMs, forKey: Key.mouseScrollDurationMs.rawValue) }
    }

    var mouseScrollAccelerationPercent: Int {
        didSet {
            defaults.set(
                mouseScrollAccelerationPercent, forKey: Key.mouseScrollAccelerationPercent.rawValue)
        }
    }

    var mouseScrollHorizontalModifier: MouseScrollModifier {
        didSet {
            defaults.set(
                mouseScrollHorizontalModifier.rawValue,
                forKey: Key.mouseScrollHorizontalModifier.rawValue)
        }
    }

    var mouseScrollBoostModifier: MouseScrollModifier {
        didSet {
            defaults.set(
                mouseScrollBoostModifier.rawValue, forKey: Key.mouseScrollBoostModifier.rawValue)
        }
    }

    var mouseScrollBoostMultiplier: Int {
        didSet { defaults.set(mouseScrollBoostMultiplier, forKey: Key.mouseScrollBoostMultiplier.rawValue) }
    }

    var mouseScrollBypassModifier: MouseScrollModifier {
        didSet {
            defaults.set(
                mouseScrollBypassModifier.rawValue, forKey: Key.mouseScrollBypassModifier.rawValue)
        }
    }

    var mouseScrollSideButtons: MouseScrollSideButtonMode {
        didSet {
            defaults.set(
                mouseScrollSideButtons.rawValue, forKey: Key.mouseScrollSideButtons.rawValue)
        }
    }

    var mouseScrollMiddleClickAction: MouseScrollMiddleClickAction {
        didSet {
            defaults.set(
                mouseScrollMiddleClickAction.rawValue,
                forKey: Key.mouseScrollMiddleClickAction.rawValue)
        }
    }

    var mouseScrollExceptionMode: MouseScrollExceptionMode {
        didSet {
            defaults.set(
                mouseScrollExceptionMode.rawValue, forKey: Key.mouseScrollExceptionMode.rawValue)
        }
    }

    var mouseScrollAppRules: [MouseScrollAppRule] {
        didSet {
            if let data = try? JSONEncoder().encode(mouseScrollAppRules) {
                defaults.set(data, forKey: Key.mouseScrollAppRules.rawValue)
            }
        }
    }

    var diskUsageEnabled: Bool {
        didSet { defaults.set(diskUsageEnabled, forKey: Key.diskUsageEnabled.rawValue) }
    }

    var diskUsageDefaultVisualization: DiskVisualizationMode {
        didSet {
            defaults.set(
                diskUsageDefaultVisualization.rawValue,
                forKey: Key.diskUsageDefaultVisualization.rawValue)
        }
    }

    var diskUsageSizeMetric: DiskSizeMetric {
        didSet {
            defaults.set(diskUsageSizeMetric.rawValue, forKey: Key.diskUsageSizeMetric.rawValue)
        }
    }

    var diskUsageTreatPackagesAsFiles: Bool {
        didSet {
            defaults.set(
                diskUsageTreatPackagesAsFiles, forKey: Key.diskUsageTreatPackagesAsFiles.rawValue)
        }
    }

    /// Consent as well as a switch: no Bluetooth listeners, timers or status items exist while off.
    var bluetoothEnabled: Bool {
        didSet { defaults.set(bluetoothEnabled, forKey: Key.bluetoothEnabled.rawValue) }
    }

    var bluetoothShowsMenuBarOverview: Bool {
        didSet {
            defaults.set(
                bluetoothShowsMenuBarOverview, forKey: Key.bluetoothShowsMenuBarOverview.rawValue)
        }
    }

    var bluetoothOverviewStyle: BluetoothOverviewStyle {
        didSet {
            defaults.set(bluetoothOverviewStyle.rawValue, forKey: Key.bluetoothOverviewStyle.rawValue)
        }
    }

    var bluetoothPinnedDevices: String {
        didSet { defaults.set(bluetoothPinnedDevices, forKey: Key.bluetoothPinnedDevices.rawValue) }
    }

    var bluetoothFavorite1Address: String {
        didSet {
            defaults.set(bluetoothFavorite1Address, forKey: Key.bluetoothFavorite1Address.rawValue)
        }
    }

    var bluetoothFavorite2Address: String {
        didSet {
            defaults.set(bluetoothFavorite2Address, forKey: Key.bluetoothFavorite2Address.rawValue)
        }
    }

    var bluetoothFavorite3Address: String {
        didSet {
            defaults.set(bluetoothFavorite3Address, forKey: Key.bluetoothFavorite3Address.rawValue)
        }
    }

    var bluetoothConnectionHUDEnabled: Bool {
        didSet {
            defaults.set(
                bluetoothConnectionHUDEnabled, forKey: Key.bluetoothConnectionHUDEnabled.rawValue)
        }
    }

    var bluetoothSoundMode: BluetoothSoundMode {
        didSet { defaults.set(bluetoothSoundMode.rawValue, forKey: Key.bluetoothSoundMode.rawValue) }
    }

    var bluetoothLowBatteryAlertEnabled: Bool {
        didSet {
            defaults.set(
                bluetoothLowBatteryAlertEnabled,
                forKey: Key.bluetoothLowBatteryAlertEnabled.rawValue)
        }
    }

    var bluetoothLowBatteryThreshold: Int {
        didSet {
            defaults.set(
                bluetoothLowBatteryThreshold, forKey: Key.bluetoothLowBatteryThreshold.rawValue)
        }
    }

    /// Off by default: zero timers, status items, or system reads run while disabled.
    var systemStatsEnabled: Bool {
        didSet { defaults.set(systemStatsEnabled, forKey: Key.systemStatsEnabled.rawValue) }
    }

    var systemStatsMenuBarVisible: Bool {
        didSet {
            defaults.set(systemStatsMenuBarVisible, forKey: Key.systemStatsMenuBarVisible.rawValue)
        }
    }

    var systemStatsCombinedMenuBar: Bool {
        didSet {
            defaults.set(
                systemStatsCombinedMenuBar, forKey: Key.systemStatsCombinedMenuBar.rawValue)
        }
    }

    var systemStatsUpdateInterval: SystemStatsUpdateInterval {
        didSet {
            defaults.set(
                systemStatsUpdateInterval.rawValue, forKey: Key.systemStatsUpdateInterval.rawValue)
        }
    }

    var systemStatsDisplayStyle: SystemStatsDisplayStyle {
        didSet {
            defaults.set(
                systemStatsDisplayStyle.rawValue, forKey: Key.systemStatsDisplayStyle.rawValue)
        }
    }

    var systemStatsSensors: [SystemStatsSensorConfig] {
        didSet {
            if let data = try? JSONEncoder().encode(systemStatsSensors) {
                defaults.set(data, forKey: Key.systemStatsSensors.rawValue)
            }
        }
    }

    var audioEnabled: Bool {
        didSet { defaults.set(audioEnabled, forKey: Key.audioEnabled.rawValue) }
    }

    var audioMenuBarStyle: AudioMenuBarStyle {
        didSet { defaults.set(audioMenuBarStyle.rawValue, forKey: Key.audioMenuBarStyle.rawValue) }
    }

    var audioMicMuteMode: AudioMicMuteMode {
        didSet { defaults.set(audioMicMuteMode.rawValue, forKey: Key.audioMicMuteMode.rawValue) }
    }

    var audioPlayMuteSound: Bool {
        didSet { defaults.set(audioPlayMuteSound, forKey: Key.audioPlayMuteSound.rawValue) }
    }

    var audioShowMicMutedBadge: Bool {
        didSet { defaults.set(audioShowMicMutedBadge, forKey: Key.audioShowMicMutedBadge.rawValue) }
    }

    var audioMicBadgeCorner: AudioBadgeCorner {
        didSet { defaults.set(audioMicBadgeCorner.rawValue, forKey: Key.audioMicBadgeCorner.rawValue) }
    }

    var audioUnmuteMicOnQuit: Bool {
        didSet { defaults.set(audioUnmuteMicOnQuit, forKey: Key.audioUnmuteMicOnQuit.rawValue) }
    }

    var audioPreventBluetoothMicHijack: Bool {
        didSet {
            defaults.set(
                audioPreventBluetoothMicHijack, forKey: Key.audioPreventBluetoothMicHijack.rawValue)
        }
    }

    var audioPinSystemAlertsToBuiltIn: Bool {
        didSet {
            defaults.set(
                audioPinSystemAlertsToBuiltIn, forKey: Key.audioPinSystemAlertsToBuiltIn.rawValue)
        }
    }

    var audioPinnedSystemAlertUID: String? {
        didSet { defaults.set(audioPinnedSystemAlertUID, forKey: Key.audioPinnedSystemAlertUID.rawValue) }
    }

    var audioAutoSwitchOutput: Bool {
        didSet { defaults.set(audioAutoSwitchOutput, forKey: Key.audioAutoSwitchOutput.rawValue) }
    }

    var audioAutoSwitchInput: Bool {
        didSet { defaults.set(audioAutoSwitchInput, forKey: Key.audioAutoSwitchInput.rawValue) }
    }

    var audioOutputPriorityUIDs: [String] {
        didSet { defaults.set(audioOutputPriorityUIDs, forKey: Key.audioOutputPriorityUIDs.rawValue) }
    }

    var audioInputPriorityUIDs: [String] {
        didSet { defaults.set(audioInputPriorityUIDs, forKey: Key.audioInputPriorityUIDs.rawValue) }
    }

    var audioFavoriteOutputUIDs: [String] {
        didSet { defaults.set(audioFavoriteOutputUIDs, forKey: Key.audioFavoriteOutputUIDs.rawValue) }
    }

    var audioHiddenDeviceUIDs: [String] {
        didSet { defaults.set(audioHiddenDeviceUIDs, forKey: Key.audioHiddenDeviceUIDs.rawValue) }
    }

    var keystrokeOverlayEnabled: Bool {
        didSet { defaults.set(keystrokeOverlayEnabled, forKey: Key.keystrokeOverlayEnabled.rawValue) }
    }

    var keystrokeOverlayShowMenuBarIcon: Bool {
        didSet {
            defaults.set(
                keystrokeOverlayShowMenuBarIcon,
                forKey: Key.keystrokeOverlayShowMenuBarIcon.rawValue)
        }
    }

    var keystrokeOverlayCaptureMode: KeystrokeCaptureMode {
        didSet {
            defaults.set(
                keystrokeOverlayCaptureMode.rawValue,
                forKey: Key.keystrokeOverlayCaptureMode.rawValue)
        }
    }

    var keystrokeOverlayTheme: KeystrokeOverlayTheme {
        didSet {
            defaults.set(
                keystrokeOverlayTheme.rawValue, forKey: Key.keystrokeOverlayTheme.rawValue)
        }
    }

    var keystrokeOverlaySize: KeystrokeOverlaySize {
        didSet {
            defaults.set(
                keystrokeOverlaySize.rawValue, forKey: Key.keystrokeOverlaySize.rawValue)
        }
    }

    var keystrokeOverlayOpacity: Double {
        didSet {
            defaults.set(keystrokeOverlayOpacity, forKey: Key.keystrokeOverlayOpacity.rawValue)
        }
    }

    var keystrokeOverlayLingerDuration: Double {
        didSet {
            defaults.set(
                keystrokeOverlayLingerDuration,
                forKey: Key.keystrokeOverlayLingerDuration.rawValue)
        }
    }

    var keystrokeOverlayMaxLines: Int {
        didSet {
            defaults.set(keystrokeOverlayMaxLines, forKey: Key.keystrokeOverlayMaxLines.rawValue)
        }
    }

    var keystrokeOverlayAnchor: KeystrokeOverlayAnchor {
        didSet {
            defaults.set(
                keystrokeOverlayAnchor.rawValue, forKey: Key.keystrokeOverlayAnchor.rawValue)
        }
    }

    var keystrokeOverlayDisplayTarget: KeystrokeOverlayDisplayTarget {
        didSet {
            defaults.set(
                keystrokeOverlayDisplayTarget.rawValue,
                forKey: Key.keystrokeOverlayDisplayTarget.rawValue)
        }
    }

    var keystrokeOverlayCustomOrigin: KeystrokeCustomOrigin? {
        didSet {
            if let keystrokeOverlayCustomOrigin,
                let data = try? JSONEncoder().encode(keystrokeOverlayCustomOrigin)
            {
                defaults.set(data, forKey: Key.keystrokeOverlayCustomOrigin.rawValue)
            } else {
                defaults.removeObject(forKey: Key.keystrokeOverlayCustomOrigin.rawValue)
            }
        }
    }

    var keystrokeOverlayShowMouseClicks: Bool {
        didSet {
            defaults.set(
                keystrokeOverlayShowMouseClicks,
                forKey: Key.keystrokeOverlayShowMouseClicks.rawValue)
        }
    }

    var keystrokeOverlayExcludedBundleIDs: [String] {
        didSet {
            defaults.set(
                keystrokeOverlayExcludedBundleIDs,
                forKey: Key.keystrokeOverlayExcludedBundleIDs.rawValue)
        }
    }

    /// Consent as well as a switch: no workspace observers or timers exist while it is off.
    var idleAppsEnabled: Bool {
        didSet { defaults.set(idleAppsEnabled, forKey: Key.idleAppsEnabled.rawValue) }
    }

    var idleAppsPaused: Bool {
        didSet { defaults.set(idleAppsPaused, forKey: Key.idleAppsPaused.rawValue) }
    }

    var idleAppsRules: [IdleAppRule] {
        didSet {
            if let data = try? JSONEncoder().encode(idleAppsRules) {
                defaults.set(data, forKey: Key.idleAppsRules.rawValue)
            }
        }
    }

    var idleAppsSkipAudioApps: Bool {
        didSet { defaults.set(idleAppsSkipAudioApps, forKey: Key.idleAppsSkipAudioApps.rawValue) }
    }

    var idleAppsSkipFullscreenApps: Bool {
        didSet {
            defaults.set(idleAppsSkipFullscreenApps, forKey: Key.idleAppsSkipFullscreenApps.rawValue)
        }
    }

    var idleAppsNotifyHUD: Bool {
        didSet { defaults.set(idleAppsNotifyHUD, forKey: Key.idleAppsNotifyHUD.rawValue) }
    }

    var defaultAppsEnabled: Bool {
        didSet { defaults.set(defaultAppsEnabled, forKey: Key.defaultAppsEnabled.rawValue) }
    }

    var keyboardCleanEnabled: Bool {
        didSet { defaults.set(keyboardCleanEnabled, forKey: Key.keyboardCleanEnabled.rawValue) }
    }

    var keyboardCleanAutoUnlockSeconds: Int {
        didSet {
            defaults.set(
                keyboardCleanAutoUnlockSeconds,
                forKey: Key.keyboardCleanAutoUnlockSeconds.rawValue)
        }
    }

    var keyboardCleanUnlockShortcut: KeyboardCleanUnlockShortcut {
        didSet {
            defaults.set(
                keyboardCleanUnlockShortcut.rawValue,
                forKey: Key.keyboardCleanUnlockShortcut.rawValue)
        }
    }

    var keyboardCleanLockPointerByDefault: Bool {
        didSet {
            defaults.set(
                keyboardCleanLockPointerByDefault,
                forKey: Key.keyboardCleanLockPointerByDefault.rawValue)
        }
    }

    var keyboardCleanOverlayPlacement: KeyboardCleanOverlayPlacement {
        didSet {
            defaults.set(
                keyboardCleanOverlayPlacement.rawValue,
                forKey: Key.keyboardCleanOverlayPlacement.rawValue)
        }
    }

    var keyboardCleanPlaysSound: Bool {
        didSet {
            defaults.set(keyboardCleanPlaysSound, forKey: Key.keyboardCleanPlaysSound.rawValue)
        }
    }

    var keyboardCleanShowInMenuBar: Bool {
        didSet {
            defaults.set(
                keyboardCleanShowInMenuBar, forKey: Key.keyboardCleanShowInMenuBar.rawValue)
        }
    }

    var windowGesturesEnabled: Bool {
        didSet { defaults.set(windowGesturesEnabled, forKey: Key.windowGesturesEnabled.rawValue) }
    }

    var windowGesturesTitlebarEnabled: Bool {
        didSet {
            defaults.set(
                windowGesturesTitlebarEnabled, forKey: Key.windowGesturesTitlebarEnabled.rawValue)
        }
    }

    var windowGesturesMenuBarEnabled: Bool {
        didSet {
            defaults.set(
                windowGesturesMenuBarEnabled, forKey: Key.windowGesturesMenuBarEnabled.rawValue)
        }
    }

    var windowGesturesDockEnabled: Bool {
        didSet {
            defaults.set(windowGesturesDockEnabled, forKey: Key.windowGesturesDockEnabled.rawValue)
        }
    }

    var windowGesturesSuperchargeModifier: WindowGestureModifier {
        didSet {
            defaults.set(
                windowGesturesSuperchargeModifier.rawValue,
                forKey: Key.windowGesturesSuperchargeModifier.rawValue)
        }
    }

    var windowGesturesDisplaySwipeModifier: WindowGestureModifier {
        didSet {
            defaults.set(
                windowGesturesDisplaySwipeModifier.rawValue,
                forKey: Key.windowGesturesDisplaySwipeModifier.rawValue)
        }
    }

    var windowGesturesSensitivity: WindowGestureSensitivity {
        didSet {
            defaults.set(
                windowGesturesSensitivity.rawValue, forKey: Key.windowGesturesSensitivity.rawValue)
        }
    }

    var windowGesturesDiagonalsEnabled: Bool {
        didSet {
            defaults.set(
                windowGesturesDiagonalsEnabled, forKey: Key.windowGesturesDiagonalsEnabled.rawValue)
        }
    }

    var windowGesturesHapticsEnabled: Bool {
        didSet {
            defaults.set(
                windowGesturesHapticsEnabled, forKey: Key.windowGesturesHapticsEnabled.rawValue)
        }
    }

    var windowGesturesPreviewEnabled: Bool {
        didSet {
            defaults.set(
                windowGesturesPreviewEnabled, forKey: Key.windowGesturesPreviewEnabled.rawValue)
        }
    }

    var windowGesturesDragSnapEnabled: Bool {
        didSet {
            defaults.set(
                windowGesturesDragSnapEnabled, forKey: Key.windowGesturesDragSnapEnabled.rawValue)
        }
    }

    var windowGesturesMappings: WindowGestureMappings {
        didSet {
            if let data = try? JSONEncoder().encode(windowGesturesMappings) {
                defaults.set(data, forKey: Key.windowGesturesMappings.rawValue)
            }
        }
    }

    var windowGesturesExcludedBundleIDs: [String] {
        didSet {
            defaults.set(
                windowGesturesExcludedBundleIDs,
                forKey: Key.windowGesturesExcludedBundleIDs.rawValue)
        }
    }

    var scratchpadCalcEnabled: Bool {
        didSet {
            defaults.set(scratchpadCalcEnabled, forKey: Key.scratchpadCalcEnabled.rawValue)
        }
    }

    var scratchpadCalcShowInMenuBar: Bool {
        didSet {
            defaults.set(
                scratchpadCalcShowInMenuBar, forKey: Key.scratchpadCalcShowInMenuBar.rawValue)
        }
    }

    var scratchpadCalcFloatOnTop: Bool {
        didSet {
            defaults.set(scratchpadCalcFloatOnTop, forKey: Key.scratchpadCalcFloatOnTop.rawValue)
        }
    }

    var scratchpadCalcFontSize: Double {
        didSet {
            defaults.set(scratchpadCalcFontSize, forKey: Key.scratchpadCalcFontSize.rawValue)
        }
    }

    var scratchpadCalcDefaultCurrency: String {
        didSet {
            defaults.set(
                scratchpadCalcDefaultCurrency, forKey: Key.scratchpadCalcDefaultCurrency.rawValue)
        }
    }

    var scratchpadCalcPrecision: Int {
        didSet {
            defaults.set(scratchpadCalcPrecision, forKey: Key.scratchpadCalcPrecision.rawValue)
        }
    }

    var scratchpadCalcGroupThousands: Bool {
        didSet {
            defaults.set(
                scratchpadCalcGroupThousands, forKey: Key.scratchpadCalcGroupThousands.rawValue)
        }
    }

    var scratchpadCalcCSSBaseFontSize: Double {
        didSet {
            defaults.set(
                scratchpadCalcCSSBaseFontSize, forKey: Key.scratchpadCalcCSSBaseFontSize.rawValue)
        }
    }

    var scratchpadCalcScreenPPI: Double {
        didSet {
            defaults.set(scratchpadCalcScreenPPI, forKey: Key.scratchpadCalcScreenPPI.rawValue)
        }
    }

    var filePreviewEnabled: Bool {
        didSet { defaults.set(filePreviewEnabled, forKey: Key.filePreviewEnabled.rawValue) }
    }

    var filePreviewReplacesFileSearchQuickLook: Bool {
        didSet {
            defaults.set(
                filePreviewReplacesFileSearchQuickLook,
                forKey: Key.filePreviewReplacesFileSearchQuickLook.rawValue)
        }
    }

    var filePreviewReplacesShelfQuickLook: Bool {
        didSet {
            defaults.set(
                filePreviewReplacesShelfQuickLook,
                forKey: Key.filePreviewReplacesShelfQuickLook.rawValue)
        }
    }

    var filePreviewReplacesFinderSpace: Bool {
        didSet {
            defaults.set(
                filePreviewReplacesFinderSpace,
                forKey: Key.filePreviewReplacesFinderSpace.rawValue)
        }
    }

    var filePreviewCodeFontSize: FilePreviewCodeFontSize {
        didSet {
            defaults.set(
                filePreviewCodeFontSize.rawValue,
                forKey: Key.filePreviewCodeFontSize.rawValue)
        }
    }

    var filePreviewWordWrap: Bool {
        didSet { defaults.set(filePreviewWordWrap, forKey: Key.filePreviewWordWrap.rawValue) }
    }

    var filePreviewShowInspector: Bool {
        didSet {
            defaults.set(filePreviewShowInspector, forKey: Key.filePreviewShowInspector.rawValue)
        }
    }

    var filePreviewImageBackdrop: FilePreviewBackdropStyle {
        didSet {
            defaults.set(
                filePreviewImageBackdrop.rawValue,
                forKey: Key.filePreviewImageBackdrop.rawValue)
        }
    }

    var agentMCPEnabled: Bool {
        didSet { defaults.set(agentMCPEnabled, forKey: Key.agentMCPEnabled.rawValue) }
    }

    var agentMCPHTTPEnabled: Bool {
        didSet { defaults.set(agentMCPHTTPEnabled, forKey: Key.agentMCPHTTPEnabled.rawValue) }
    }

    var agentMCPHTTPPort: Int {
        didSet { defaults.set(agentMCPHTTPPort, forKey: Key.agentMCPHTTPPort.rawValue) }
    }

    var onePasswordEnabled: Bool {
        didSet { defaults.set(onePasswordEnabled, forKey: Key.onePasswordEnabled.rawValue) }
    }

    var onePasswordDefaultAction: OnePasswordDefaultAction {
        didSet {
            defaults.set(
                onePasswordDefaultAction.rawValue,
                forKey: Key.onePasswordDefaultAction.rawValue)
        }
    }

    var onePasswordClipboardClearDelay: OnePasswordClipboardClearDelay {
        didSet {
            defaults.set(
                onePasswordClipboardClearDelay.rawValue,
                forKey: Key.onePasswordClipboardClearDelay.rawValue)
        }
    }

    var onePasswordCLIPath: String? {
        didSet { defaults.set(onePasswordCLIPath, forKey: Key.onePasswordCLIPath.rawValue) }
    }

    var autoOptimizeClipboardEnabled: Bool {
        didSet {
            defaults.set(
                autoOptimizeClipboardEnabled, forKey: Key.autoOptimizeClipboardEnabled.rawValue)
        }
    }

    var batteryChargeGuardTarget: BatteryChargeGuardTarget {
        didSet {
            defaults.set(
                batteryChargeGuardTarget.rawValue, forKey: Key.batteryChargeGuardTarget.rawValue)
        }
    }

    var selectionBarEnabled: Bool {
        didSet { defaults.set(selectionBarEnabled, forKey: Key.selectionBarEnabled.rawValue) }
    }

    var windowDimmerEnabled: Bool {
        didSet { defaults.set(windowDimmerEnabled, forKey: Key.windowDimmerEnabled.rawValue) }
    }

    var windowDimmerOpacity: Double {
        didSet { defaults.set(windowDimmerOpacity, forKey: Key.windowDimmerOpacity.rawValue) }
    }

    var volumesAutoEjectOnSleep: Bool {
        didSet {
            defaults.set(volumesAutoEjectOnSleep, forKey: Key.volumesAutoEjectOnSleep.rawValue)
        }
    }

    var weatherUnit: WeatherUnit {
        didSet { defaults.set(weatherUnit.rawValue, forKey: Key.weatherUnit.rawValue) }
    }

    var weatherLocationJSON: String? {
        didSet { defaults.set(weatherLocationJSON, forKey: Key.weatherLocationJSON.rawValue) }
    }

    /// Adopts what another process stored, through each property, so its observers run here too.
    func reload() {
        let stored = AppSettings()
        for key in Key.allCases { adopt(key, from: stored) }
    }

    /// Not in defaults: the login item is the system's, so it is read back rather than told.
    func reloadLaunchAtLogin() {
        let enabled = LaunchAtLogin.isEnabled
        if launchAtLogin != enabled { launchAtLogin = enabled }
    }

    /// Exhaustive, so a new key can't build unadopted; key order moves size before position.
    private func adopt(_ key: Key, from stored: AppSettings) {
        switch key {
        case .clipboardEnabled: adopt(\.clipboardEnabled, from: stored)
        case .clipboardTextSearchEnabled: adopt(\.clipboardTextSearchEnabled, from: stored)
        case .clipboardLinkPreviewsEnabled: adopt(\.clipboardLinkPreviewsEnabled, from: stored)
        case .clipboardRetention: adopt(\.clipboardRetention, from: stored)
        case .clipboardDefaultAction: adopt(\.clipboardDefaultAction, from: stored)
        case .clipboardDisabledApps: adopt(\.clipboardDisabledApps, from: stored)
        case .hyperKey: adopt(\.hyperKey, from: stored)
        case .hyperKeyIncludesShift: adopt(\.hyperKeyIncludesShift, from: stored)
        case .hyperKeyQuickPress: adopt(\.hyperKeyQuickPress, from: stored)
        case .hyperKeySecureInputCompatibility: adopt(\.hyperKeySecureInputCompatibility, from: stored)
        case .emojiSkinTone: adopt(\.emojiSkinTone, from: stored)
        case .emojiGridColumns: adopt(\.emojiGridColumns, from: stored)
        case .showInMenuBar: adopt(\.showInMenuBar, from: stored)
        case .showInDock: adopt(\.showInDock, from: stored)
        case .automaticallyCheckForUpdates: adopt(\.automaticallyCheckForUpdates, from: stored)
        case .popToRootTimeout: adopt(\.popToRootTimeout, from: stored)
        case .escapeKeyBehavior: adopt(\.escapeKeyBehavior, from: stored)
        case .appearance: adopt(\.appearance, from: stored)
        case .language: adopt(\.language, from: stored)
        case .calcNumberStyle: adopt(\.calcNumberStyle, from: stored)
        case .calcCopyFormat: adopt(\.calcCopyFormat, from: stored)
        case .interfaceSize: adopt(\.interfaceSize, from: stored)
        case .compactMode: adopt(\.compactMode, from: stored)
        case .compactBarCommands: adopt(\.compactBarCommands, from: stored)
        case .searchScopes: adopt(\.searchScopes, from: stored)
        case .launcherShowsSuggestions: adopt(\.launcherShowsSuggestions, from: stored)
        case .rootSearchSensitivity: adopt(\.rootSearchSensitivity, from: stored)
        case .openOnCursorScreen: adopt(\.openOnCursorScreen, from: stored)
        case .autoSwitchInputSource: adopt(\.autoSwitchInputSourceID, from: stored)
        case .paletteDraggable: adopt(\.paletteDraggable, from: stored)
        case .animationsEnabled: adopt(\.animationsEnabled, from: stored)
        case .iconStyle: adopt(\.iconStyle, from: stored)
        case .palettePosition: adopt(\.palettePositions, from: stored)
        case .paletteExpandedCenterDisplays: adopt(\.paletteExpandedCenterDisplays, from: stored)
        case .fileSearchEnabled: adopt(\.fileSearchEnabled, from: stored)
        case .fileSearchScopes: adopt(\.fileSearchScopes, from: stored)
        case .fileSearchIgnorePatterns: adopt(\.fileSearchIgnorePatterns, from: stored)
        case .fileSearchRemovedDefaultPatterns: adopt(\.fileSearchRemovedDefaultPatterns, from: stored)
        case .fileSearchShowInLauncher: adopt(\.fileSearchShowInLauncher, from: stored)
        case .fileSearchIncludesHiddenFiles: adopt(\.fileSearchIncludesHiddenFiles, from: stored)
        case .colorPickerEnabled: adopt(\.colorPickerEnabled, from: stored)
        case .colorPickerFormat: adopt(\.colorPickerFormat, from: stored)
        case .notesEnabled: adopt(\.notesEnabled, from: stored)
        case .notesRendersMarkdown: adopt(\.notesRendersMarkdown, from: stored)
        case .notesShowsFormattingBar: adopt(\.notesShowsFormattingBar, from: stored)
        case .notesShowsInMenuBar: adopt(\.notesShowsInMenuBar, from: stored)
        case .notesFolder: adopt(\.notesFolder, from: stored)
        case .customCommandsEnabled: adopt(\.customCommandsEnabled, from: stored)
        case .customCommandsShowInLauncher: adopt(\.customCommandsShowInLauncher, from: stored)
        case .snippetsEnabled: adopt(\.snippetsEnabled, from: stored)
        case .snippetsShowInLauncher: adopt(\.snippetsShowInLauncher, from: stored)
        case .snippetsFolder: adopt(\.snippetsFolder, from: stored)
        case .snippetDefaultAction: adopt(\.snippetDefaultAction, from: stored)
        case .navigationEnabled: adopt(\.navigationEnabled, from: stored)
        case .menuSearchDisabledApps: adopt(\.menuSearchDisabledApps, from: stored)
        case .menuSearchShowsAppleMenu: adopt(\.menuSearchShowsAppleMenu, from: stored)
        case .windowSwitcherStyle: adopt(\.windowSwitcherStyle, from: stored)
        case .windowManagementEnabled: adopt(\.windowManagementEnabled, from: stored)
        case .windowManagementShowInLauncher: adopt(\.windowManagementShowInLauncher, from: stored)
        case .windowGap: adopt(\.windowGap, from: stored)
        case .windowCycle: adopt(\.windowCycle, from: stored)
        case .windowWrapsDisplays: adopt(\.windowWrapsDisplays, from: stored)
        case .windowKeepsProportions: adopt(\.windowKeepsProportions, from: stored)
        case .windowLayoutsShowInLauncher: adopt(\.windowLayoutsShowInLauncher, from: stored)
        case .windowRoomsShowInLauncher: adopt(\.windowRoomsShowInLauncher, from: stored)
        case .quicklinksEnabled: adopt(\.quicklinksEnabled, from: stored)
        case .quicklinksShowInLauncher: adopt(\.quicklinksShowInLauncher, from: stored)
        case .quicklinkOpensNewWindow: adopt(\.quicklinkOpensNewWindow, from: stored)
        case .quicklinkPassesSelectedText: adopt(\.quicklinkPassesSelectedText, from: stored)
        case .quicklinkConfirmsBeforeDelete: adopt(\.quicklinkConfirmsBeforeDelete, from: stored)
        case .appleShortcutsEnabled: adopt(\.appleShortcutsEnabled, from: stored)
        case .extensionsEnabled: adopt(\.extensionsEnabled, from: stored)
        case .extensionsShowInLauncher: adopt(\.extensionsShowInLauncher, from: stored)
        case .extensionPackageManager: adopt(\.extensionPackageManager, from: stored)
        case .extensionCustomSearchPaths: adopt(\.extensionCustomSearchPaths, from: stored)
        case .calendarEnabled: adopt(\.calendarEnabled, from: stored)
        case .calendarShowInLauncher: adopt(\.calendarShowInLauncher, from: stored)
        case .calendarLauncherLimit: adopt(\.calendarLauncherLimit, from: stored)
        case .calendarSpan: adopt(\.calendarSpan, from: stored)
        case .joinWindowMinutes: adopt(\.joinWindowMinutes, from: stored)
        case .autoJoinMeetings: adopt(\.autoJoinMeetings, from: stored)
        case .autoJoinConfirms: adopt(\.autoJoinConfirms, from: stored)
        case .autoJoinNamedProvidersOnly: adopt(\.autoJoinNamedProvidersOnly, from: stored)
        case .cameraPreview: adopt(\.cameraPreview, from: stored)
        case .meetingBrowser: adopt(\.meetingBrowserBundleID, from: stored)
        case .menuBarEvents: adopt(\.menuBarEvents, from: stored)
        case .calendarMenuBarDisplay: adopt(\.calendarMenuBarDisplay, from: stored)
        case .menuBarLinkedEventsOnly: adopt(\.menuBarLinkedEventsOnly, from: stored)
        case .calendarMenuBarHidesWhenEmpty: adopt(\.calendarMenuBarHidesWhenEmpty, from: stored)
        case .hideCurrentEvent: adopt(\.hideCurrentEvent, from: stored)
        case .aiEnabled: adopt(\.aiEnabled, from: stored)
        case .mcpEnabled: adopt(\.mcpEnabled, from: stored)
        case .quickActionsEnabled: adopt(\.quickActionsEnabled, from: stored)
        case .dictationEnabled: adopt(\.dictationEnabled, from: stored)
        case .dictationMode: adopt(\.dictationMode, from: stored)
        case .dictationModel: adopt(\.dictationModel, from: stored)
        case .dictationMicrophone: adopt(\.dictationMicrophone, from: stored)
        case .dictationDestination: adopt(\.dictationDestination, from: stored)
        case .dictationAdaptsCapitalization: adopt(\.dictationAdaptsCapitalization, from: stored)
        case .dictationLiveInsertion: adopt(\.dictationLiveInsertion, from: stored)
        case .dictationPlaysSounds: adopt(\.dictationPlaysSounds, from: stored)
        case .dictationIdleRelease: adopt(\.dictationIdleRelease, from: stored)
        case .dictationLanguage: adopt(\.dictationLanguage, from: stored)
        case .supportReminders: adopt(\.supportRemindersEnabled, from: stored)
        case .settingsFileEnabled: adopt(\.settingsFileEnabled, from: stored)
        case .iCloudSyncEnabled: adopt(\.iCloudSyncEnabled, from: stored)
        case .iCloudSyncDisabledCategories: adopt(\.iCloudSyncDisabledCategories, from: stored)
        case .iCloudSyncOptedInCategories: adopt(\.iCloudSyncOptedInCategories, from: stored)
        case .allowedDeepLinks: adopt(\.allowedDeepLinks, from: stored)
        case .browserEnabled: adopt(\.browserEnabled, from: stored)
        case .browserApps: adopt(\.browserApps, from: stored)
        case .browserTabsShowInLauncher: adopt(\.browserTabsShowInLauncher, from: stored)
        case .screenCaptureEnabled: adopt(\.screenCaptureEnabled, from: stored)
        case .screenCaptureDetectsCodes: adopt(\.screenCaptureDetectsCodes, from: stored)
        case .screenCaptureSavesScreenshots: adopt(\.screenCaptureSavesScreenshots, from: stored)
        case .screenCaptureFolder: adopt(\.screenCaptureFolder, from: stored)
        case .screenCaptureQuickAccess: adopt(\.screenCaptureQuickAccess, from: stored)
        case .screenCaptureQuickAccessCorner: adopt(\.screenCaptureQuickAccessCorner, from: stored)
        case .screenCaptureTimerDelay: adopt(\.screenCaptureTimerDelay, from: stored)
        case .screenCaptureFreezeScreen: adopt(\.screenCaptureFreezeScreen, from: stored)
        case .screenCaptureHideDesktopIcons: adopt(\.screenCaptureHideDesktopIcons, from: stored)
        case .screenCaptureRecordingFormat: adopt(\.screenCaptureRecordingFormat, from: stored)
        case .screenCaptureRecordingAudio: adopt(\.screenCaptureRecordingAudio, from: stored)
        case .screenCaptureSavesRecordings: adopt(\.screenCaptureSavesRecordings, from: stored)
        case .screenCaptureMicrophone: adopt(\.screenCaptureMicrophone, from: stored)
        case .screenCaptureRecordingCountdown: adopt(\.screenCaptureRecordingCountdown, from: stored)
        case .scriptCommandsEnabled: adopt(\.scriptCommandsEnabled, from: stored)
        case .scriptCommandDirectories: adopt(\.scriptCommandDirectories, from: stored)
        case .keepAwakeEnabled: adopt(\.keepAwakeEnabled, from: stored)
        case .keepAwakeMode: adopt(\.keepAwakeMode, from: stored)
        case .keepAwakeMenuBarVisibility: adopt(\.keepAwakeMenuBarVisibility, from: stored)
        case .keepAwakeShowsCountdown: adopt(\.keepAwakeShowsCountdown, from: stored)
        case .keepAwakeClickAction: adopt(\.keepAwakeClickAction, from: stored)
        case .keepAwakeDefaultDuration: adopt(\.keepAwakeDefaultDuration, from: stored)
        case .keepAwakePresets: adopt(\.keepAwakePresets, from: stored)
        case .keepAwakeStartAtLaunch: adopt(\.keepAwakeStartAtLaunch, from: stored)
        case .keepAwakeNudgeUserActivity: adopt(\.keepAwakeNudgeUserActivity, from: stored)
        case .keepAwakeEndingWarningMinutes: adopt(\.keepAwakeEndingWarningMinutes, from: stored)
        case .keepAwakeEndOnLowBattery: adopt(\.keepAwakeEndOnLowBattery, from: stored)
        case .keepAwakeLowBatteryThreshold: adopt(\.keepAwakeLowBatteryThreshold, from: stored)
        case .keepAwakeEndOnPowerDisconnect: adopt(\.keepAwakeEndOnPowerDisconnect, from: stored)
        case .keepAwakeClosedLidDefault: adopt(\.keepAwakeClosedLidDefault, from: stored)
        case .keepAwakeEndClosedLidOnLowBattery:
            adopt(\.keepAwakeEndClosedLidOnLowBattery, from: stored)
        case .keepAwakeClosedLidBatteryThreshold:
            adopt(\.keepAwakeClosedLidBatteryThreshold, from: stored)
        case .keepAwakeTriggers: adopt(\.keepAwakeTriggers, from: stored)
        case .timersPlaySound: adopt(\.timersPlaySound, from: stored)
        case .contactsEnabled: adopt(\.contactsEnabled, from: stored)
        case .contactsShowInLauncher: adopt(\.contactsShowInLauncher, from: stored)
        case .notchEnabled: adopt(\.notchEnabled, from: stored)
        case .notchScreenMode: adopt(\.notchScreenMode, from: stored)
        case .notchNonNotchStyle: adopt(\.notchNonNotchStyle, from: stored)
        case .notchIslandMaterial: adopt(\.notchIslandMaterial, from: stored)
        case .notchHomeLayout: adopt(\.notchHomeLayout, from: stored)
        case .notchShowsAgentFace: adopt(\.notchShowsAgentFace, from: stored)
        case .notchShowInFullScreen: adopt(\.notchShowInFullScreen, from: stored)
        case .notchOpenOnHover: adopt(\.notchOpenOnHover, from: stored)
        case .notchHoverDelay: adopt(\.notchHoverDelay, from: stored)
        case .notchHapticsEnabled: adopt(\.notchHapticsEnabled, from: stored)
        case .notchShowsNowPlaying: adopt(\.notchShowsNowPlaying, from: stored)
        case .notchShowsTimers: adopt(\.notchShowsTimers, from: stored)
        case .notchShowsKeepAwake: adopt(\.notchShowsKeepAwake, from: stored)
        case .notchShowsCharging: adopt(\.notchShowsCharging, from: stored)
        case .notchShowsVolumeHUD: adopt(\.notchShowsVolumeHUD, from: stored)
        case .notchShowsBatteryHUD: adopt(\.notchShowsBatteryHUD, from: stored)
        case .notchShowsTimerFinishedHUD: adopt(\.notchShowsTimerFinishedHUD, from: stored)
        case .notchAIAgentsEnabled: adopt(\.notchAIAgentsEnabled, from: stored)
        case .notchVolumeMixerEnabled: adopt(\.notchVolumeMixerEnabled, from: stored)
        case .notchLyricsEnabled: adopt(\.notchLyricsEnabled, from: stored)
        case .notchShowsMicrophone: adopt(\.notchShowsMicrophone, from: stored)
        case .notchShowsDownloadsHUD: adopt(\.notchShowsDownloadsHUD, from: stored)
        case .notchShowsScreenshotsHUD: adopt(\.notchShowsScreenshotsHUD, from: stored)
        case .notchDisplayControlEnabled: adopt(\.notchDisplayControlEnabled, from: stored)
        case .menuBarEnabled: adopt(\.menuBarEnabled, from: stored)
        case .menuBarDisplayMode: adopt(\.menuBarDisplayMode, from: stored)
        case .menuBarAlwaysHiddenEnabled: adopt(\.menuBarAlwaysHiddenEnabled, from: stored)
        case .menuBarToggleIcon: adopt(\.menuBarToggleIcon, from: stored)
        case .menuBarShowOnHover: adopt(\.menuBarShowOnHover, from: stored)
        case .menuBarShowOnClick: adopt(\.menuBarShowOnClick, from: stored)
        case .menuBarShowOnScroll: adopt(\.menuBarShowOnScroll, from: stored)
        case .menuBarAutoRehide: adopt(\.menuBarAutoRehide, from: stored)
        case .menuBarRehideDelay: adopt(\.menuBarRehideDelay, from: stored)
        case .shelfEnabled: adopt(\.shelfEnabled, from: stored)
        case .shelfShakeToSummon: adopt(\.shelfShakeToSummon, from: stored)
        case .shelfShakeSensitivity: adopt(\.shelfShakeSensitivity, from: stored)
        case .shelfShakeModifier: adopt(\.shelfShakeModifier, from: stored)
        case .shelfShowsInMenuBar: adopt(\.shelfShowsInMenuBar, from: stored)
        case .shelfAutoCloseWhenEmpty: adopt(\.shelfAutoCloseWhenEmpty, from: stored)
        case .shelfDefaultLayout: adopt(\.shelfDefaultLayout, from: stored)
        case .shelfInstantActions: adopt(\.shelfInstantActions, from: stored)
        case .shelfDefaultResizePreset: adopt(\.shelfDefaultResizePreset, from: stored)
        case .folderRulesEnabled: adopt(\.folderRulesEnabled, from: stored)
        case .folderRulesPaused: adopt(\.folderRulesPaused, from: stored)
        case .mouseScrollEnabled: adopt(\.mouseScrollEnabled, from: stored)
        case .mouseScrollSmoothEnabled: adopt(\.mouseScrollSmoothEnabled, from: stored)
        case .mouseScrollReverseVertical: adopt(\.mouseScrollReverseVertical, from: stored)
        case .mouseScrollReverseHorizontal: adopt(\.mouseScrollReverseHorizontal, from: stored)
        case .mouseScrollPreset: adopt(\.mouseScrollPreset, from: stored)
        case .mouseScrollStepSize: adopt(\.mouseScrollStepSize, from: stored)
        case .mouseScrollDurationMs: adopt(\.mouseScrollDurationMs, from: stored)
        case .mouseScrollAccelerationPercent: adopt(\.mouseScrollAccelerationPercent, from: stored)
        case .mouseScrollHorizontalModifier: adopt(\.mouseScrollHorizontalModifier, from: stored)
        case .mouseScrollBoostModifier: adopt(\.mouseScrollBoostModifier, from: stored)
        case .mouseScrollBoostMultiplier: adopt(\.mouseScrollBoostMultiplier, from: stored)
        case .mouseScrollBypassModifier: adopt(\.mouseScrollBypassModifier, from: stored)
        case .mouseScrollSideButtons: adopt(\.mouseScrollSideButtons, from: stored)
        case .mouseScrollMiddleClickAction: adopt(\.mouseScrollMiddleClickAction, from: stored)
        case .mouseScrollExceptionMode: adopt(\.mouseScrollExceptionMode, from: stored)
        case .mouseScrollAppRules: adopt(\.mouseScrollAppRules, from: stored)
        case .diskUsageEnabled: adopt(\.diskUsageEnabled, from: stored)
        case .diskUsageDefaultVisualization: adopt(\.diskUsageDefaultVisualization, from: stored)
        case .diskUsageSizeMetric: adopt(\.diskUsageSizeMetric, from: stored)
        case .diskUsageTreatPackagesAsFiles: adopt(\.diskUsageTreatPackagesAsFiles, from: stored)
        case .bluetoothEnabled: adopt(\.bluetoothEnabled, from: stored)
        case .bluetoothShowsMenuBarOverview: adopt(\.bluetoothShowsMenuBarOverview, from: stored)
        case .bluetoothOverviewStyle: adopt(\.bluetoothOverviewStyle, from: stored)
        case .bluetoothPinnedDevices: adopt(\.bluetoothPinnedDevices, from: stored)
        case .bluetoothFavorite1Address: adopt(\.bluetoothFavorite1Address, from: stored)
        case .bluetoothFavorite2Address: adopt(\.bluetoothFavorite2Address, from: stored)
        case .bluetoothFavorite3Address: adopt(\.bluetoothFavorite3Address, from: stored)
        case .bluetoothConnectionHUDEnabled: adopt(\.bluetoothConnectionHUDEnabled, from: stored)
        case .bluetoothSoundMode: adopt(\.bluetoothSoundMode, from: stored)
        case .bluetoothLowBatteryAlertEnabled: adopt(\.bluetoothLowBatteryAlertEnabled, from: stored)
        case .bluetoothLowBatteryThreshold: adopt(\.bluetoothLowBatteryThreshold, from: stored)
        case .systemStatsEnabled: adopt(\.systemStatsEnabled, from: stored)
        case .systemStatsMenuBarVisible: adopt(\.systemStatsMenuBarVisible, from: stored)
        case .systemStatsCombinedMenuBar: adopt(\.systemStatsCombinedMenuBar, from: stored)
        case .systemStatsUpdateInterval: adopt(\.systemStatsUpdateInterval, from: stored)
        case .systemStatsDisplayStyle: adopt(\.systemStatsDisplayStyle, from: stored)
        case .systemStatsSensors: adopt(\.systemStatsSensors, from: stored)
        case .audioEnabled: adopt(\.audioEnabled, from: stored)
        case .audioMenuBarStyle: adopt(\.audioMenuBarStyle, from: stored)
        case .audioMicMuteMode: adopt(\.audioMicMuteMode, from: stored)
        case .audioPlayMuteSound: adopt(\.audioPlayMuteSound, from: stored)
        case .audioShowMicMutedBadge: adopt(\.audioShowMicMutedBadge, from: stored)
        case .audioMicBadgeCorner: adopt(\.audioMicBadgeCorner, from: stored)
        case .audioUnmuteMicOnQuit: adopt(\.audioUnmuteMicOnQuit, from: stored)
        case .audioPreventBluetoothMicHijack: adopt(\.audioPreventBluetoothMicHijack, from: stored)
        case .audioPinSystemAlertsToBuiltIn: adopt(\.audioPinSystemAlertsToBuiltIn, from: stored)
        case .audioPinnedSystemAlertUID: adopt(\.audioPinnedSystemAlertUID, from: stored)
        case .audioAutoSwitchOutput: adopt(\.audioAutoSwitchOutput, from: stored)
        case .audioAutoSwitchInput: adopt(\.audioAutoSwitchInput, from: stored)
        case .audioOutputPriorityUIDs: adopt(\.audioOutputPriorityUIDs, from: stored)
        case .audioInputPriorityUIDs: adopt(\.audioInputPriorityUIDs, from: stored)
        case .audioFavoriteOutputUIDs: adopt(\.audioFavoriteOutputUIDs, from: stored)
        case .audioHiddenDeviceUIDs: adopt(\.audioHiddenDeviceUIDs, from: stored)
        case .keystrokeOverlayEnabled: adopt(\.keystrokeOverlayEnabled, from: stored)
        case .keystrokeOverlayShowMenuBarIcon: adopt(\.keystrokeOverlayShowMenuBarIcon, from: stored)
        case .keystrokeOverlayCaptureMode: adopt(\.keystrokeOverlayCaptureMode, from: stored)
        case .keystrokeOverlayTheme: adopt(\.keystrokeOverlayTheme, from: stored)
        case .keystrokeOverlaySize: adopt(\.keystrokeOverlaySize, from: stored)
        case .keystrokeOverlayOpacity: adopt(\.keystrokeOverlayOpacity, from: stored)
        case .keystrokeOverlayLingerDuration: adopt(\.keystrokeOverlayLingerDuration, from: stored)
        case .keystrokeOverlayMaxLines: adopt(\.keystrokeOverlayMaxLines, from: stored)
        case .keystrokeOverlayAnchor: adopt(\.keystrokeOverlayAnchor, from: stored)
        case .keystrokeOverlayDisplayTarget: adopt(\.keystrokeOverlayDisplayTarget, from: stored)
        case .keystrokeOverlayCustomOrigin: adopt(\.keystrokeOverlayCustomOrigin, from: stored)
        case .keystrokeOverlayShowMouseClicks: adopt(\.keystrokeOverlayShowMouseClicks, from: stored)
        case .keystrokeOverlayExcludedBundleIDs: adopt(\.keystrokeOverlayExcludedBundleIDs, from: stored)
        case .idleAppsEnabled: adopt(\.idleAppsEnabled, from: stored)
        case .idleAppsPaused: adopt(\.idleAppsPaused, from: stored)
        case .idleAppsRules: adopt(\.idleAppsRules, from: stored)
        case .idleAppsSkipAudioApps: adopt(\.idleAppsSkipAudioApps, from: stored)
        case .idleAppsSkipFullscreenApps: adopt(\.idleAppsSkipFullscreenApps, from: stored)
        case .idleAppsNotifyHUD: adopt(\.idleAppsNotifyHUD, from: stored)
        case .defaultAppsEnabled: adopt(\.defaultAppsEnabled, from: stored)
        case .keyboardCleanEnabled: adopt(\.keyboardCleanEnabled, from: stored)
        case .keyboardCleanAutoUnlockSeconds: adopt(\.keyboardCleanAutoUnlockSeconds, from: stored)
        case .keyboardCleanUnlockShortcut: adopt(\.keyboardCleanUnlockShortcut, from: stored)
        case .keyboardCleanLockPointerByDefault:
            adopt(\.keyboardCleanLockPointerByDefault, from: stored)
        case .keyboardCleanOverlayPlacement: adopt(\.keyboardCleanOverlayPlacement, from: stored)
        case .keyboardCleanPlaysSound: adopt(\.keyboardCleanPlaysSound, from: stored)
        case .keyboardCleanShowInMenuBar: adopt(\.keyboardCleanShowInMenuBar, from: stored)
        case .windowGesturesEnabled: adopt(\.windowGesturesEnabled, from: stored)
        case .windowGesturesTitlebarEnabled: adopt(\.windowGesturesTitlebarEnabled, from: stored)
        case .windowGesturesMenuBarEnabled: adopt(\.windowGesturesMenuBarEnabled, from: stored)
        case .windowGesturesDockEnabled: adopt(\.windowGesturesDockEnabled, from: stored)
        case .windowGesturesSuperchargeModifier:
            adopt(\.windowGesturesSuperchargeModifier, from: stored)
        case .windowGesturesDisplaySwipeModifier:
            adopt(\.windowGesturesDisplaySwipeModifier, from: stored)
        case .windowGesturesSensitivity: adopt(\.windowGesturesSensitivity, from: stored)
        case .windowGesturesDiagonalsEnabled: adopt(\.windowGesturesDiagonalsEnabled, from: stored)
        case .windowGesturesHapticsEnabled: adopt(\.windowGesturesHapticsEnabled, from: stored)
        case .windowGesturesPreviewEnabled: adopt(\.windowGesturesPreviewEnabled, from: stored)
        case .windowGesturesDragSnapEnabled: adopt(\.windowGesturesDragSnapEnabled, from: stored)
        case .windowGesturesMappings: adopt(\.windowGesturesMappings, from: stored)
        case .windowGesturesExcludedBundleIDs:
            adopt(\.windowGesturesExcludedBundleIDs, from: stored)
        case .scratchpadCalcEnabled: adopt(\.scratchpadCalcEnabled, from: stored)
        case .scratchpadCalcShowInMenuBar: adopt(\.scratchpadCalcShowInMenuBar, from: stored)
        case .scratchpadCalcFloatOnTop: adopt(\.scratchpadCalcFloatOnTop, from: stored)
        case .scratchpadCalcFontSize: adopt(\.scratchpadCalcFontSize, from: stored)
        case .scratchpadCalcDefaultCurrency: adopt(\.scratchpadCalcDefaultCurrency, from: stored)
        case .scratchpadCalcPrecision: adopt(\.scratchpadCalcPrecision, from: stored)
        case .scratchpadCalcGroupThousands: adopt(\.scratchpadCalcGroupThousands, from: stored)
        case .scratchpadCalcCSSBaseFontSize: adopt(\.scratchpadCalcCSSBaseFontSize, from: stored)
        case .scratchpadCalcScreenPPI: adopt(\.scratchpadCalcScreenPPI, from: stored)
        case .filePreviewEnabled: adopt(\.filePreviewEnabled, from: stored)
        case .filePreviewReplacesFileSearchQuickLook:
            adopt(\.filePreviewReplacesFileSearchQuickLook, from: stored)
        case .filePreviewReplacesShelfQuickLook:
            adopt(\.filePreviewReplacesShelfQuickLook, from: stored)
        case .filePreviewReplacesFinderSpace:
            adopt(\.filePreviewReplacesFinderSpace, from: stored)
        case .filePreviewCodeFontSize: adopt(\.filePreviewCodeFontSize, from: stored)
        case .filePreviewWordWrap: adopt(\.filePreviewWordWrap, from: stored)
        case .filePreviewShowInspector: adopt(\.filePreviewShowInspector, from: stored)
        case .filePreviewImageBackdrop: adopt(\.filePreviewImageBackdrop, from: stored)
        case .agentMCPEnabled: adopt(\.agentMCPEnabled, from: stored)
        case .agentMCPHTTPEnabled: adopt(\.agentMCPHTTPEnabled, from: stored)
        case .agentMCPHTTPPort: adopt(\.agentMCPHTTPPort, from: stored)
        case .onePasswordEnabled: adopt(\.onePasswordEnabled, from: stored)
        case .onePasswordDefaultAction: adopt(\.onePasswordDefaultAction, from: stored)
        case .onePasswordClipboardClearDelay: adopt(\.onePasswordClipboardClearDelay, from: stored)
        case .onePasswordCLIPath: adopt(\.onePasswordCLIPath, from: stored)
        case .autoOptimizeClipboardEnabled: adopt(\.autoOptimizeClipboardEnabled, from: stored)
        case .batteryChargeGuardTarget: adopt(\.batteryChargeGuardTarget, from: stored)
        case .selectionBarEnabled: adopt(\.selectionBarEnabled, from: stored)
        case .windowDimmerEnabled: adopt(\.windowDimmerEnabled, from: stored)
        case .windowDimmerOpacity: adopt(\.windowDimmerOpacity, from: stored)
        case .volumesAutoEjectOnSleep: adopt(\.volumesAutoEjectOnSleep, from: stored)
        case .weatherUnit: adopt(\.weatherUnit, from: stored)
        case .weatherLocationJSON: adopt(\.weatherLocationJSON, from: stored)
        // Read by the AI, Quick Actions and MCP stores, which reload themselves.
        case .aiInstalledProviders, .aiConnections, .aiDefaultModel, .aiWebSearch, .aiChoices,
            .aiExpandsReasoning, .aiUsageMenuBar, .aiUsageAlerts, .aiSystemPrompt,
            .aiSystemPromptEnabled, .aiRetention, .aiOpensTo, .aiNewChatAfter, .aiToolRounds,
            .aiShownModels, .aiDisabledRoutes, .aiInstalledOverrides,
            .mcpServers, .quickActionModel, .quickActionModelOverrides, .quickActionPreviews,
            .quickActionInstructions, .quickActionLanguage:
            break
        }
    }

    private func adopt<Value: Equatable>(
        _ property: ReferenceWritableKeyPath<AppSettings, Value>, from stored: AppSettings
    ) {
        let value = stored[keyPath: property]
        if self[keyPath: property] != value { self[keyPath: property] = value }
    }

    /// With no per-app list the bundle follows macOS's languages, so this runs before any lookup.
    static func pinLanguage() {
        UserDefaults.standard.set([storedLanguage.rawValue], forKey: Key.language.rawValue)
    }

    /// The app's own domain only: a plain read falls through to the global list.
    private static var storedLanguage: AppLanguage {
        AppLanguage(
            storedPreferences: Bundle.main.bundleIdentifier
                .flatMap(UserDefaults.standard.persistentDomain(forName:))?[Key.language.rawValue]
                as? [String], systemPreferences: SystemLanguages.preferred)
    }

    init() {
        // The only feature switch that defaults on, so absence has to outrank a stored `false`.
        clipboardEnabled =
            defaults.object(forKey: Key.clipboardEnabled.rawValue) == nil
            || defaults.bool(forKey: Key.clipboardEnabled.rawValue)
        // `integer(forKey:)` returns 0 when unset, which no case matches.
        clipboardTextSearchEnabled = defaults.bool(forKey: Key.clipboardTextSearchEnabled.rawValue)
        clipboardLinkPreviewsEnabled = defaults.bool(forKey: Key.clipboardLinkPreviewsEnabled.rawValue)
        clipboardRetention =
            ClipboardRetention(rawValue: defaults.integer(forKey: Key.clipboardRetention.rawValue))
            ?? .threeMonths
        // Password managers ship excluded, until the user first edits the list.
        clipboardDisabledApps =
            defaults.stringArray(forKey: Key.clipboardDisabledApps.rawValue)
            ?? ["com.apple.keychainaccess", "com.apple.Passwords"]
        clipboardDefaultAction =
            defaults.string(forKey: Key.clipboardDefaultAction.rawValue)
            .flatMap(ClipboardDefaultAction.init) ?? .paste
        launchAtLogin = LaunchAtLogin.isEnabled
        showInMenuBar =
            defaults.object(forKey: Key.showInMenuBar.rawValue) == nil
            || defaults.bool(forKey: Key.showInMenuBar.rawValue)
        showInDock = defaults.bool(forKey: Key.showInDock.rawValue)
        automaticallyCheckForUpdates =
            defaults.object(forKey: Key.automaticallyCheckForUpdates.rawValue) == nil
            || defaults.bool(forKey: Key.automaticallyCheckForUpdates.rawValue)
        hyperKey =
            defaults.string(forKey: Key.hyperKey.rawValue).flatMap(HyperKeyPhysicalKey.init)
            ?? .none
        // Defaults to true, so absence must be distinguished from a stored `false`.
        hyperKeyIncludesShift =
            defaults.object(forKey: Key.hyperKeyIncludesShift.rawValue) == nil
            || defaults.bool(forKey: Key.hyperKeyIncludesShift.rawValue)
        hyperKeyQuickPress =
            defaults.string(forKey: Key.hyperKeyQuickPress.rawValue)
            .flatMap(HyperKeyQuickPress.init)
            ?? .none
        hyperKeySecureInputCompatibility = defaults.bool(
            forKey: Key.hyperKeySecureInputCompatibility.rawValue)
        emojiSkinTone =
            defaults.string(forKey: Key.emojiSkinTone.rawValue).flatMap(EmojiSkinTone.init) ?? .none
        emojiGridColumns =
            EmojiGridColumns(rawValue: defaults.integer(forKey: Key.emojiGridColumns.rawValue))
            ?? .default
        popToRootTimeout =
            PopToRootTimeout(rawValue: defaults.integer(forKey: Key.popToRootTimeout.rawValue))
            ?? .immediately
        escapeKeyBehavior =
            defaults.string(forKey: Key.escapeKeyBehavior.rawValue).flatMap(EscapeKeyBehavior.init)
            ?? .navigateBackOrClose
        appearance =
            defaults.string(forKey: Key.appearance.rawValue).flatMap(AppAppearance.init) ?? .system
        language = Self.storedLanguage
        calcNumberStyle =
            defaults.string(forKey: Key.calcNumberStyle.rawValue).flatMap(CalcNumberStyle.init)
            ?? .system
        calcCopyFormat =
            defaults.string(forKey: Key.calcCopyFormat.rawValue).flatMap(CalcCopyFormat.init)
            ?? .formatted
        interfaceSize =
            defaults.string(forKey: Key.interfaceSize.rawValue).flatMap(InterfaceSize.init)
            ?? .standard
        compactMode =
            defaults.object(forKey: Key.compactMode.rawValue) == nil
            || defaults.bool(forKey: Key.compactMode.rawValue)
        compactBarCommands =
            defaults.stringArray(forKey: Key.compactBarCommands.rawValue)
            .flatMap(CommandID.compactBarCommands(from:)) ?? CommandID.defaultCompactBarCommands
        // Unset seeds the defaults; a stored empty array is a deliberately cleared list.
        searchScopes =
            defaults.stringArray(forKey: Key.searchScopes.rawValue) ?? SearchScopes.defaults
        launcherShowsSuggestions =
            defaults.object(forKey: Key.launcherShowsSuggestions.rawValue) == nil
            || defaults.bool(forKey: Key.launcherShowsSuggestions.rawValue)
        rootSearchSensitivity =
            defaults.string(forKey: Key.rootSearchSensitivity.rawValue)
            .flatMap(SearchSensitivity.init) ?? .default
        openOnCursorScreen =
            defaults.object(forKey: Key.openOnCursorScreen.rawValue) == nil
            || defaults.bool(forKey: Key.openOnCursorScreen.rawValue)
        autoSwitchInputSourceID = defaults.string(forKey: Key.autoSwitchInputSource.rawValue)
        paletteDraggable = defaults.bool(forKey: Key.paletteDraggable.rawValue)
        animationsEnabled =
            defaults.object(forKey: Key.animationsEnabled.rawValue) == nil
            || defaults.bool(forKey: Key.animationsEnabled.rawValue)
        iconStyle = defaults.string(forKey: Key.iconStyle.rawValue).flatMap(IconStyle.init) ?? .system
        palettePositions =
            defaults.dictionary(forKey: Key.palettePosition.rawValue)
            as? [String: [Double]] ?? [:]
        paletteExpandedCenterDisplays =
            Set(defaults.stringArray(forKey: Key.paletteExpandedCenterDisplays.rawValue) ?? [])
        fileSearchEnabled = defaults.bool(forKey: Key.fileSearchEnabled.rawValue)
        // Unset seeds home; a stored empty array is a cleared list that searches nothing.
        fileSearchScopes =
            defaults.stringArray(forKey: Key.fileSearchScopes.rawValue)
            ?? FileSearchScope.defaultScopes
        fileSearchIgnorePatterns =
            defaults.stringArray(forKey: Key.fileSearchIgnorePatterns.rawValue) ?? []
        fileSearchRemovedDefaultPatterns =
            defaults.stringArray(forKey: Key.fileSearchRemovedDefaultPatterns.rawValue) ?? []
        fileSearchShowInLauncher = defaults.bool(forKey: Key.fileSearchShowInLauncher.rawValue)
        fileSearchIncludesHiddenFiles = defaults.bool(
            forKey: Key.fileSearchIncludesHiddenFiles.rawValue)
        colorPickerEnabled = defaults.object(forKey: Key.colorPickerEnabled.rawValue) as? Bool ?? true
        colorPickerFormat = defaults.string(forKey: Key.colorPickerFormat.rawValue) ?? ColorPickerFormat.hex.rawValue
        notesEnabled = defaults.bool(forKey: Key.notesEnabled.rawValue)
        dictationEnabled = defaults.bool(forKey: Key.dictationEnabled.rawValue)
        dictationMode =
            defaults.string(forKey: Key.dictationMode.rawValue)
            .flatMap(DictationMode.init) ?? .toggle
        dictationModel =
            defaults.string(forKey: Key.dictationModel.rawValue)
            .flatMap(DictationModel.init) ?? .redux
        dictationMicrophone = defaults.string(forKey: Key.dictationMicrophone.rawValue)
        dictationDestination =
            defaults.string(forKey: Key.dictationDestination.rawValue)
            .flatMap(DictationDestination.init) ?? .paste
        dictationAdaptsCapitalization =
            defaults.object(forKey: Key.dictationAdaptsCapitalization.rawValue) == nil
            || defaults.bool(forKey: Key.dictationAdaptsCapitalization.rawValue)
        dictationLiveInsertion = defaults.bool(forKey: Key.dictationLiveInsertion.rawValue)
        dictationPlaysSounds =
            defaults.object(forKey: Key.dictationPlaysSounds.rawValue) == nil
            || defaults.bool(forKey: Key.dictationPlaysSounds.rawValue)
        dictationIdleRelease =
            defaults.object(forKey: Key.dictationIdleRelease.rawValue)
            .flatMap { $0 as? Int }
            .flatMap(DictationIdleRelease.init(rawValue:)) ?? .oneMinute
        dictationLanguage =
            defaults.string(forKey: Key.dictationLanguage.rawValue)
            .flatMap(DictationLanguage.init(rawValue:))?.rawValue
        notesRendersMarkdown =
            defaults.object(forKey: Key.notesRendersMarkdown.rawValue) == nil
            || defaults.bool(forKey: Key.notesRendersMarkdown.rawValue)
        notesShowsFormattingBar =
            defaults.object(forKey: Key.notesShowsFormattingBar.rawValue) == nil
            || defaults.bool(forKey: Key.notesShowsFormattingBar.rawValue)
        notesShowsInMenuBar = defaults.bool(forKey: Key.notesShowsInMenuBar.rawValue)
        notesFolder = defaults.string(forKey: Key.notesFolder.rawValue)
        aiEnabled = defaults.bool(forKey: Key.aiEnabled.rawValue)
        mcpEnabled = defaults.bool(forKey: Key.mcpEnabled.rawValue)
        customCommandsEnabled = defaults.bool(forKey: Key.customCommandsEnabled.rawValue)
        // These default on, so absence must be distinguished from a stored `false`.
        customCommandsShowInLauncher =
            defaults.object(forKey: Key.customCommandsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.customCommandsShowInLauncher.rawValue)
        snippetsEnabled = defaults.bool(forKey: Key.snippetsEnabled.rawValue)
        quickActionsEnabled = defaults.bool(forKey: Key.quickActionsEnabled.rawValue)
        snippetsShowInLauncher =
            defaults.object(forKey: Key.snippetsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.snippetsShowInLauncher.rawValue)
        snippetsFolder = defaults.string(forKey: Key.snippetsFolder.rawValue)
        snippetDefaultAction =
            defaults.string(forKey: Key.snippetDefaultAction.rawValue)
            .flatMap(SnippetDefaultAction.init) ?? .paste
        // Opt-in, unlike its siblings: until it is asked for, nothing about extensions is loaded.
        extensionsEnabled = defaults.bool(forKey: Key.extensionsEnabled.rawValue)
        extensionsShowInLauncher =
            defaults.object(forKey: Key.extensionsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.extensionsShowInLauncher.rawValue)
        extensionPackageManager =
            defaults.string(forKey: Key.extensionPackageManager.rawValue)
            .flatMap(ExtensionPackageManager.init(rawValue:)) ?? .automatic
        extensionCustomSearchPaths =
            defaults.stringArray(forKey: Key.extensionCustomSearchPaths.rawValue) ?? []
        // Opt-in, like extensions: until it is asked for, EventKit is never loaded.
        calendarEnabled = defaults.bool(forKey: Key.calendarEnabled.rawValue)
        calendarShowInLauncher =
            defaults.object(forKey: Key.calendarShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.calendarShowInLauncher.rawValue)
        calendarLauncherLimit =
            defaults.object(forKey: Key.calendarLauncherLimit.rawValue)
            .flatMap { $0 as? Int }
            .flatMap(CalendarLauncherLimit.init(rawValue:)) ?? .five
        // No case is zero, so an unset key falls through to the default.
        calendarSpan =
            MeetingSpan(rawValue: defaults.integer(forKey: Key.calendarSpan.rawValue))
            ?? .todayAndTomorrow
        joinWindowMinutes =
            JoinWindow(rawValue: defaults.integer(forKey: Key.joinWindowMinutes.rawValue)) ?? .five
        autoJoinMeetings = defaults.bool(forKey: Key.autoJoinMeetings.rawValue)
        autoJoinConfirms =
            defaults.object(forKey: Key.autoJoinConfirms.rawValue) == nil
            || defaults.bool(forKey: Key.autoJoinConfirms.rawValue)
        autoJoinNamedProvidersOnly = defaults.bool(forKey: Key.autoJoinNamedProvidersOnly.rawValue)
        cameraPreview = defaults.bool(forKey: Key.cameraPreview.rawValue)
        meetingBrowserBundleID = defaults.string(forKey: Key.meetingBrowser.rawValue)
        // Both default to their zero case, so an unset key needs no presence check.
        menuBarEvents =
            MenuBarEvents(rawValue: defaults.integer(forKey: Key.menuBarEvents.rawValue)) ?? .today
        calendarMenuBarDisplay =
            CalendarMenuBarDisplay(
                rawValue: defaults.integer(forKey: Key.calendarMenuBarDisplay.rawValue))
            ?? .disabled
        menuBarLinkedEventsOnly =
            defaults.object(forKey: Key.menuBarLinkedEventsOnly.rawValue) == nil
            || defaults.bool(forKey: Key.menuBarLinkedEventsOnly.rawValue)
        calendarMenuBarHidesWhenEmpty =
            defaults.bool(forKey: Key.calendarMenuBarHidesWhenEmpty.rawValue)
        hideCurrentEvent =
            defaults.object(forKey: Key.hideCurrentEvent.rawValue)
            .flatMap { $0 as? Int }
            .flatMap(HideCurrentEvent.init(rawValue:)) ?? .dontHide
        navigationEnabled = defaults.bool(forKey: Key.navigationEnabled.rawValue)
        menuSearchDisabledApps =
            defaults.stringArray(forKey: Key.menuSearchDisabledApps.rawValue) ?? []
        menuSearchShowsAppleMenu = defaults.bool(forKey: Key.menuSearchShowsAppleMenu.rawValue)
        windowSwitcherStyle =
            defaults.string(forKey: Key.windowSwitcherStyle.rawValue)
            .flatMap(WindowSwitcherStyle.init(rawValue:)) ?? .overlay
        windowManagementEnabled = defaults.bool(forKey: Key.windowManagementEnabled.rawValue)
        windowManagementShowInLauncher =
            defaults.object(forKey: Key.windowManagementShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.windowManagementShowInLauncher.rawValue)
        // Unset reads as 0, which is the intended default anyway — no gap.
        windowGap = defaults.integer(forKey: Key.windowGap.rawValue)
        windowCycle =
            defaults.string(forKey: Key.windowCycle.rawValue).flatMap(WindowCycle.init) ?? .off
        windowWrapsDisplays =
            defaults.object(forKey: Key.windowWrapsDisplays.rawValue) == nil
            || defaults.bool(forKey: Key.windowWrapsDisplays.rawValue)
        windowKeepsProportions =
            defaults.object(forKey: Key.windowKeepsProportions.rawValue) == nil
            || defaults.bool(forKey: Key.windowKeepsProportions.rawValue)
        windowLayoutsShowInLauncher =
            defaults.object(forKey: Key.windowLayoutsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.windowLayoutsShowInLauncher.rawValue)
        windowRoomsShowInLauncher =
            defaults.object(forKey: Key.windowRoomsShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.windowRoomsShowInLauncher.rawValue)
        quicklinksEnabled = defaults.bool(forKey: Key.quicklinksEnabled.rawValue)
        quicklinksShowInLauncher =
            defaults.object(forKey: Key.quicklinksShowInLauncher.rawValue) == nil
            || defaults.bool(forKey: Key.quicklinksShowInLauncher.rawValue)
        appleShortcutsEnabled = defaults.bool(forKey: Key.appleShortcutsEnabled.rawValue)
        quicklinkOpensNewWindow = defaults.bool(forKey: Key.quicklinkOpensNewWindow.rawValue)
        quicklinkPassesSelectedText = defaults.bool(
            forKey: Key.quicklinkPassesSelectedText.rawValue)
        quicklinkConfirmsBeforeDelete =
            defaults.object(forKey: Key.quicklinkConfirmsBeforeDelete.rawValue) == nil
            || defaults.bool(forKey: Key.quicklinkConfirmsBeforeDelete.rawValue)
        supportRemindersEnabled =
            defaults.object(forKey: Key.supportReminders.rawValue) == nil
            || defaults.bool(forKey: Key.supportReminders.rawValue)
        settingsFileEnabled = defaults.bool(forKey: Key.settingsFileEnabled.rawValue)
        iCloudSyncEnabled = defaults.bool(forKey: Key.iCloudSyncEnabled.rawValue)
        iCloudSyncDisabledCategories = Set(
            (defaults.stringArray(forKey: Key.iCloudSyncDisabledCategories.rawValue) ?? [])
                .compactMap(SyncCategory.init(rawValue:)))
        iCloudSyncOptedInCategories = Set(
            (defaults.stringArray(forKey: Key.iCloudSyncOptedInCategories.rawValue) ?? [])
                .compactMap(SyncCategory.init(rawValue:)))
        allowedDeepLinks = defaults.stringArray(forKey: Key.allowedDeepLinks.rawValue) ?? []
        browserEnabled = defaults.bool(forKey: Key.browserEnabled.rawValue)
        browserApps =
            defaults.stringArray(forKey: Key.browserApps.rawValue)
            ?? BrowserApp.allCases.map(\.rawValue)
        browserTabsShowInLauncher =
            defaults.object(forKey: Key.browserTabsShowInLauncher.rawValue) as? Bool ?? true
        screenCaptureEnabled = defaults.bool(forKey: Key.screenCaptureEnabled.rawValue)
        screenCaptureDetectsCodes =
            defaults.object(forKey: Key.screenCaptureDetectsCodes.rawValue) == nil
            || defaults.bool(forKey: Key.screenCaptureDetectsCodes.rawValue)
        screenCaptureSavesScreenshots = defaults.bool(
            forKey: Key.screenCaptureSavesScreenshots.rawValue)
        screenCaptureFolder = defaults.string(forKey: Key.screenCaptureFolder.rawValue)
        screenCaptureQuickAccess =
            defaults.object(forKey: Key.screenCaptureQuickAccess.rawValue) as? Bool ?? true
        screenCaptureQuickAccessCorner =
            defaults.string(forKey: Key.screenCaptureQuickAccessCorner.rawValue)
            .flatMap(ScreenCaptureQuickAccessCorner.init(rawValue:)) ?? .bottomLeft
        screenCaptureTimerDelay =
            (defaults.object(forKey: Key.screenCaptureTimerDelay.rawValue) as? Int)
            .flatMap(ScreenCaptureTimerDelay.init(rawValue:)) ?? .off
        screenCaptureFreezeScreen = defaults.bool(forKey: Key.screenCaptureFreezeScreen.rawValue)
        screenCaptureHideDesktopIcons = defaults.bool(forKey: Key.screenCaptureHideDesktopIcons.rawValue)
        screenCaptureRecordingFormat =
            defaults.string(forKey: Key.screenCaptureRecordingFormat.rawValue)
            .flatMap(ScreenCaptureRecordingFormat.init(rawValue:)) ?? .mp4
        screenCaptureRecordingAudio =
            defaults.object(forKey: Key.screenCaptureRecordingAudio.rawValue) as? Bool ?? true
        screenCaptureSavesRecordings =
            defaults.object(forKey: Key.screenCaptureSavesRecordings.rawValue) as? Bool ?? true
        screenCaptureMicrophone = ScreenCaptureMicrophone(
            rawValue: defaults.string(forKey: Key.screenCaptureMicrophone.rawValue) ?? "")
        screenCaptureRecordingCountdown =
            (defaults.object(forKey: Key.screenCaptureRecordingCountdown.rawValue) as? Int)
            .flatMap(ScreenCaptureTimerDelay.init(rawValue:)) ?? .three
        scriptCommandsEnabled = defaults.bool(forKey: Key.scriptCommandsEnabled.rawValue)
        scriptCommandDirectories =
            defaults.stringArray(forKey: Key.scriptCommandDirectories.rawValue) ?? []
        keepAwakeEnabled =
            defaults.object(forKey: Key.keepAwakeEnabled.rawValue) as? Bool ?? true
        keepAwakeMode =
            defaults.string(forKey: Key.keepAwakeMode.rawValue).flatMap(KeepAwakeMode.init(rawValue:))
            ?? .display
        if let rawVisibility = defaults.string(forKey: Key.keepAwakeMenuBarVisibility.rawValue),
            let visibility = KeepAwakeMenuBarVisibility(rawValue: rawVisibility)
        {
            keepAwakeMenuBarVisibility = visibility
        } else if let legacy = defaults.object(forKey: "keepAwakeShowsInMenuBar") as? Bool, !legacy
        {
            keepAwakeMenuBarVisibility = .never
        } else {
            keepAwakeMenuBarVisibility = .always
        }
        keepAwakeShowsCountdown =
            defaults.object(forKey: Key.keepAwakeShowsCountdown.rawValue) as? Bool ?? true
        keepAwakeClickAction =
            defaults.string(forKey: Key.keepAwakeClickAction.rawValue)
            .flatMap(KeepAwakeClickAction.init(rawValue:)) ?? .toggle
        let rawDefaultDuration = defaults.integer(forKey: Key.keepAwakeDefaultDuration.rawValue)
        keepAwakeDefaultDuration = rawDefaultDuration >= 60 ? rawDefaultDuration : 0
        if let savedPresets = defaults.array(forKey: Key.keepAwakePresets.rawValue) as? [Int] {
            keepAwakePresets = KeepAwakePresets.sanitized(savedPresets)
        } else {
            keepAwakePresets = KeepAwakePresets.defaults
        }
        keepAwakeStartAtLaunch = defaults.bool(forKey: Key.keepAwakeStartAtLaunch.rawValue)
        keepAwakeNudgeUserActivity = defaults.bool(forKey: Key.keepAwakeNudgeUserActivity.rawValue)
        keepAwakeEndingWarningMinutes = KeepAwakePresets.clampedWarningMinutes(
            defaults.integer(forKey: Key.keepAwakeEndingWarningMinutes.rawValue))
        keepAwakeEndOnLowBattery = defaults.bool(forKey: Key.keepAwakeEndOnLowBattery.rawValue)
        let savedBattery = defaults.object(forKey: Key.keepAwakeLowBatteryThreshold.rawValue) as? Int
        keepAwakeLowBatteryThreshold = KeepAwakePresets.clampedBatteryThreshold(savedBattery ?? 20)
        keepAwakeEndOnPowerDisconnect = defaults.bool(
            forKey: Key.keepAwakeEndOnPowerDisconnect.rawValue)
        keepAwakeClosedLidDefault = defaults.bool(forKey: Key.keepAwakeClosedLidDefault.rawValue)
        keepAwakeEndClosedLidOnLowBattery =
            defaults.object(forKey: Key.keepAwakeEndClosedLidOnLowBattery.rawValue) as? Bool ?? true
        let savedClosedLidBattery =
            defaults.object(forKey: Key.keepAwakeClosedLidBatteryThreshold.rawValue) as? Int
        keepAwakeClosedLidBatteryThreshold = KeepAwakePresets.clampedBatteryThreshold(
            savedClosedLidBattery ?? 25)
        if let triggerData = defaults.data(forKey: Key.keepAwakeTriggers.rawValue),
            let decoded = try? JSONDecoder().decode([KeepAwakeTrigger].self, from: triggerData)
        {
            keepAwakeTriggers = decoded
        } else {
            keepAwakeTriggers = []
        }
        timersPlaySound = defaults.object(forKey: Key.timersPlaySound.rawValue) as? Bool ?? true
        contactsEnabled = defaults.bool(forKey: Key.contactsEnabled.rawValue)
        contactsShowInLauncher =
            defaults.object(forKey: Key.contactsShowInLauncher.rawValue) as? Bool ?? true
        notchEnabled = defaults.bool(forKey: Key.notchEnabled.rawValue)
        notchScreenMode =
            defaults.string(forKey: Key.notchScreenMode.rawValue)
            .flatMap(NotchScreenMode.init(rawValue:)) ?? .builtIn
        notchNonNotchStyle =
            defaults.string(forKey: Key.notchNonNotchStyle.rawValue)
            .flatMap(NotchNonNotchStyle.init(rawValue:)) ?? .pill
        notchIslandMaterial =
            defaults.string(forKey: Key.notchIslandMaterial.rawValue)
            .flatMap(NotchIslandMaterial.init(rawValue:)) ?? .solid
        notchHomeLayout =
            defaults.string(forKey: Key.notchHomeLayout.rawValue)
            .flatMap(NotchHomeLayout.init(rawValue:)) ?? .summary
        notchShowsAgentFace = defaults.bool(forKey: Key.notchShowsAgentFace.rawValue)
        notchShowInFullScreen = defaults.bool(forKey: Key.notchShowInFullScreen.rawValue)
        notchOpenOnHover =
            defaults.object(forKey: Key.notchOpenOnHover.rawValue) as? Bool ?? true
        notchHoverDelay =
            defaults.string(forKey: Key.notchHoverDelay.rawValue)
            .flatMap(NotchHoverDelay.init(rawValue:)) ?? .short
        notchHapticsEnabled =
            defaults.object(forKey: Key.notchHapticsEnabled.rawValue) as? Bool ?? true
        notchShowsNowPlaying =
            defaults.object(forKey: Key.notchShowsNowPlaying.rawValue) as? Bool ?? true
        notchShowsTimers =
            defaults.object(forKey: Key.notchShowsTimers.rawValue) as? Bool ?? true
        notchShowsKeepAwake =
            defaults.object(forKey: Key.notchShowsKeepAwake.rawValue) as? Bool ?? true
        notchShowsCharging =
            defaults.object(forKey: Key.notchShowsCharging.rawValue) as? Bool ?? true
        notchShowsVolumeHUD =
            defaults.object(forKey: Key.notchShowsVolumeHUD.rawValue) as? Bool ?? true
        notchShowsBatteryHUD =
            defaults.object(forKey: Key.notchShowsBatteryHUD.rawValue) as? Bool ?? true
        notchShowsTimerFinishedHUD =
            defaults.object(forKey: Key.notchShowsTimerFinishedHUD.rawValue) as? Bool ?? true
        notchAIAgentsEnabled = defaults.bool(forKey: Key.notchAIAgentsEnabled.rawValue)
        notchVolumeMixerEnabled = defaults.bool(forKey: Key.notchVolumeMixerEnabled.rawValue)
        notchLyricsEnabled = defaults.bool(forKey: Key.notchLyricsEnabled.rawValue)
        notchShowsMicrophone = defaults.bool(forKey: Key.notchShowsMicrophone.rawValue)
        notchShowsDownloadsHUD = defaults.bool(forKey: Key.notchShowsDownloadsHUD.rawValue)
        notchShowsScreenshotsHUD = defaults.bool(forKey: Key.notchShowsScreenshotsHUD.rawValue)
        notchDisplayControlEnabled = defaults.bool(forKey: Key.notchDisplayControlEnabled.rawValue)
        menuBarEnabled = defaults.bool(forKey: Key.menuBarEnabled.rawValue)
        menuBarDisplayMode =
            defaults.string(forKey: Key.menuBarDisplayMode.rawValue)
            .flatMap(MenuBarDisplayMode.init(rawValue:)) ?? .inPlace
        menuBarAlwaysHiddenEnabled =
            defaults.object(forKey: Key.menuBarAlwaysHiddenEnabled.rawValue) as? Bool ?? false
        menuBarToggleIcon =
            defaults.string(forKey: Key.menuBarToggleIcon.rawValue)
            .flatMap(MenuBarToggleIcon.init(rawValue:)) ?? .chevron
        menuBarShowOnHover = defaults.bool(forKey: Key.menuBarShowOnHover.rawValue)
        menuBarShowOnClick =
            defaults.object(forKey: Key.menuBarShowOnClick.rawValue) as? Bool ?? true
        menuBarShowOnScroll = defaults.bool(forKey: Key.menuBarShowOnScroll.rawValue)
        menuBarAutoRehide =
            defaults.object(forKey: Key.menuBarAutoRehide.rawValue) as? Bool ?? true
        menuBarRehideDelay =
            MenuBarRehideDelay(rawValue: defaults.integer(forKey: Key.menuBarRehideDelay.rawValue))
            ?? .fiveSeconds
        shelfEnabled = defaults.bool(forKey: Key.shelfEnabled.rawValue)
        shelfShakeToSummon =
            defaults.object(forKey: Key.shelfShakeToSummon.rawValue) as? Bool ?? true
        shelfShakeSensitivity =
            defaults.string(forKey: Key.shelfShakeSensitivity.rawValue)
            .flatMap(ShelfShakeSensitivity.init(rawValue:)) ?? .medium
        shelfShakeModifier =
            defaults.string(forKey: Key.shelfShakeModifier.rawValue)
            .flatMap(ShelfShakeModifier.init(rawValue:)) ?? .none
        shelfShowsInMenuBar = defaults.bool(forKey: Key.shelfShowsInMenuBar.rawValue)
        shelfAutoCloseWhenEmpty =
            defaults.object(forKey: Key.shelfAutoCloseWhenEmpty.rawValue) as? Bool ?? true
        shelfDefaultLayout =
            defaults.string(forKey: Key.shelfDefaultLayout.rawValue)
            .flatMap(ShelfLayoutMode.init(rawValue:)) ?? .list
        shelfInstantActions = ShelfInstantActionID.decode(
            from: defaults.stringArray(forKey: Key.shelfInstantActions.rawValue)
        ).map(\.rawValue)
        shelfDefaultResizePreset =
            defaults.string(forKey: Key.shelfDefaultResizePreset.rawValue)
            .flatMap(ShelfImageResizePreset.init(rawValue:)) ?? .width1280
        folderRulesEnabled = defaults.bool(forKey: Key.folderRulesEnabled.rawValue)
        folderRulesPaused = defaults.bool(forKey: Key.folderRulesPaused.rawValue)
        mouseScrollEnabled = defaults.bool(forKey: Key.mouseScrollEnabled.rawValue)
        mouseScrollSmoothEnabled =
            defaults.object(forKey: Key.mouseScrollSmoothEnabled.rawValue) as? Bool ?? true
        mouseScrollReverseVertical =
            defaults.object(forKey: Key.mouseScrollReverseVertical.rawValue) as? Bool ?? true
        mouseScrollReverseHorizontal = defaults.bool(forKey: Key.mouseScrollReverseHorizontal.rawValue)
        mouseScrollPreset =
            defaults.string(forKey: Key.mouseScrollPreset.rawValue)
            .flatMap(MouseScrollPreset.init(rawValue:)) ?? .balanced
        let savedMouseScrollStep = defaults.object(forKey: Key.mouseScrollStepSize.rawValue) as? Int
        mouseScrollStepSize = MouseScrollBounds.clampedStepSize(
            savedMouseScrollStep ?? MouseScrollPreset.balanced.defaultStepSize)
        let savedMouseScrollDuration = defaults.object(forKey: Key.mouseScrollDurationMs.rawValue) as? Int
        mouseScrollDurationMs = MouseScrollBounds.clampedDurationMs(
            savedMouseScrollDuration ?? MouseScrollPreset.balanced.defaultDurationMs)
        let savedMouseScrollAccel =
            defaults.object(forKey: Key.mouseScrollAccelerationPercent.rawValue) as? Int
        mouseScrollAccelerationPercent = MouseScrollBounds.clampedAccelerationPercent(
            savedMouseScrollAccel ?? MouseScrollPreset.balanced.defaultAccelerationPercent)
        mouseScrollHorizontalModifier =
            defaults.string(forKey: Key.mouseScrollHorizontalModifier.rawValue)
            .flatMap(MouseScrollModifier.init(rawValue:)) ?? .shift
        mouseScrollBoostModifier =
            defaults.string(forKey: Key.mouseScrollBoostModifier.rawValue)
            .flatMap(MouseScrollModifier.init(rawValue:)) ?? .option
        let savedMouseScrollBoost =
            defaults.object(forKey: Key.mouseScrollBoostMultiplier.rawValue) as? Int
        mouseScrollBoostMultiplier = MouseScrollBounds.clampedBoostMultiplier(
            savedMouseScrollBoost ?? 3)
        mouseScrollBypassModifier =
            defaults.string(forKey: Key.mouseScrollBypassModifier.rawValue)
            .flatMap(MouseScrollModifier.init(rawValue:)) ?? .command
        mouseScrollSideButtons =
            defaults.string(forKey: Key.mouseScrollSideButtons.rawValue)
            .flatMap(MouseScrollSideButtonMode.init(rawValue:)) ?? .disabled
        mouseScrollMiddleClickAction =
            defaults.string(forKey: Key.mouseScrollMiddleClickAction.rawValue)
            .flatMap(MouseScrollMiddleClickAction.init(rawValue:)) ?? .native
        mouseScrollExceptionMode =
            defaults.string(forKey: Key.mouseScrollExceptionMode.rawValue)
            .flatMap(MouseScrollExceptionMode.init(rawValue:)) ?? .blocklist
        if let ruleData = defaults.data(forKey: Key.mouseScrollAppRules.rawValue),
            let decoded = try? JSONDecoder().decode([MouseScrollAppRule].self, from: ruleData)
        {
            mouseScrollAppRules = MouseScrollBounds.sanitizedRules(decoded)
        } else {
            mouseScrollAppRules = []
        }
        diskUsageEnabled = defaults.bool(forKey: Key.diskUsageEnabled.rawValue)
        diskUsageDefaultVisualization =
            defaults.string(forKey: Key.diskUsageDefaultVisualization.rawValue)
            .flatMap(DiskVisualizationMode.init(rawValue:)) ?? .sunburst
        diskUsageSizeMetric =
            defaults.string(forKey: Key.diskUsageSizeMetric.rawValue)
            .flatMap(DiskSizeMetric.init(rawValue:)) ?? .allocated
        diskUsageTreatPackagesAsFiles = defaults.bool(
            forKey: Key.diskUsageTreatPackagesAsFiles.rawValue)
        bluetoothEnabled = defaults.bool(forKey: Key.bluetoothEnabled.rawValue)
        bluetoothShowsMenuBarOverview =
            defaults.object(forKey: Key.bluetoothShowsMenuBarOverview.rawValue) as? Bool ?? true
        bluetoothOverviewStyle =
            defaults.string(forKey: Key.bluetoothOverviewStyle.rawValue)
            .flatMap(BluetoothOverviewStyle.init(rawValue:)) ?? .iconAndLowestBattery
        bluetoothPinnedDevices = defaults.string(forKey: Key.bluetoothPinnedDevices.rawValue) ?? "[]"
        bluetoothFavorite1Address =
            defaults.string(forKey: Key.bluetoothFavorite1Address.rawValue) ?? ""
        bluetoothFavorite2Address =
            defaults.string(forKey: Key.bluetoothFavorite2Address.rawValue) ?? ""
        bluetoothFavorite3Address =
            defaults.string(forKey: Key.bluetoothFavorite3Address.rawValue) ?? ""
        bluetoothConnectionHUDEnabled =
            defaults.object(forKey: Key.bluetoothConnectionHUDEnabled.rawValue) as? Bool ?? true
        bluetoothSoundMode =
            defaults.string(forKey: Key.bluetoothSoundMode.rawValue)
            .flatMap(BluetoothSoundMode.init(rawValue:)) ?? .subtle
        bluetoothLowBatteryAlertEnabled =
            defaults.object(forKey: Key.bluetoothLowBatteryAlertEnabled.rawValue) as? Bool ?? true
        let storedBluetoothThreshold =
            defaults.object(forKey: Key.bluetoothLowBatteryThreshold.rawValue) as? Int ?? 20
        bluetoothLowBatteryThreshold =
            BluetoothBatteryAlertPolicy.thresholdChoices.contains(storedBluetoothThreshold)
            ? storedBluetoothThreshold : 20
        systemStatsEnabled = defaults.bool(forKey: Key.systemStatsEnabled.rawValue)
        systemStatsMenuBarVisible =
            defaults.object(forKey: Key.systemStatsMenuBarVisible.rawValue) as? Bool ?? true
        systemStatsCombinedMenuBar = defaults.bool(forKey: Key.systemStatsCombinedMenuBar.rawValue)
        systemStatsUpdateInterval =
            SystemStatsUpdateInterval(
                rawValue: defaults.integer(forKey: Key.systemStatsUpdateInterval.rawValue))
            ?? .twoSeconds
        systemStatsDisplayStyle =
            defaults.string(forKey: Key.systemStatsDisplayStyle.rawValue)
            .flatMap(SystemStatsDisplayStyle.init(rawValue:)) ?? .combined
        systemStatsSensors =
            defaults.data(forKey: Key.systemStatsSensors.rawValue)
            .flatMap { try? JSONDecoder().decode([SystemStatsSensorConfig].self, from: $0) }
            .map(SystemStatsConfiguration.sanitize)
            ?? SystemStatsConfiguration.defaultSensors
        audioEnabled = defaults.bool(forKey: Key.audioEnabled.rawValue)
        audioMenuBarStyle =
            defaults.string(forKey: Key.audioMenuBarStyle.rawValue)
            .flatMap(AudioMenuBarStyle.init(rawValue:)) ?? .unified
        audioMicMuteMode =
            defaults.string(forKey: Key.audioMicMuteMode.rawValue)
            .flatMap(AudioMicMuteMode.init(rawValue:)) ?? .toggle
        audioPlayMuteSound =
            defaults.object(forKey: Key.audioPlayMuteSound.rawValue) as? Bool ?? true
        audioShowMicMutedBadge = defaults.bool(forKey: Key.audioShowMicMutedBadge.rawValue)
        audioMicBadgeCorner =
            defaults.string(forKey: Key.audioMicBadgeCorner.rawValue)
            .flatMap(AudioBadgeCorner.init(rawValue:)) ?? .topRight
        audioUnmuteMicOnQuit =
            defaults.object(forKey: Key.audioUnmuteMicOnQuit.rawValue) as? Bool ?? true
        audioPreventBluetoothMicHijack =
            defaults.object(forKey: Key.audioPreventBluetoothMicHijack.rawValue) as? Bool ?? true
        audioPinSystemAlertsToBuiltIn =
            defaults.bool(forKey: Key.audioPinSystemAlertsToBuiltIn.rawValue)
        audioPinnedSystemAlertUID = defaults.string(forKey: Key.audioPinnedSystemAlertUID.rawValue)
        audioAutoSwitchOutput = defaults.bool(forKey: Key.audioAutoSwitchOutput.rawValue)
        audioAutoSwitchInput = defaults.bool(forKey: Key.audioAutoSwitchInput.rawValue)
        audioOutputPriorityUIDs =
            defaults.stringArray(forKey: Key.audioOutputPriorityUIDs.rawValue) ?? []
        audioInputPriorityUIDs =
            defaults.stringArray(forKey: Key.audioInputPriorityUIDs.rawValue) ?? []
        audioFavoriteOutputUIDs =
            defaults.stringArray(forKey: Key.audioFavoriteOutputUIDs.rawValue) ?? []
        audioHiddenDeviceUIDs =
            defaults.stringArray(forKey: Key.audioHiddenDeviceUIDs.rawValue) ?? []
        keystrokeOverlayEnabled = defaults.bool(forKey: Key.keystrokeOverlayEnabled.rawValue)
        keystrokeOverlayShowMenuBarIcon =
            defaults.object(forKey: Key.keystrokeOverlayShowMenuBarIcon.rawValue) as? Bool ?? true
        keystrokeOverlayCaptureMode =
            defaults.string(forKey: Key.keystrokeOverlayCaptureMode.rawValue)
            .flatMap(KeystrokeCaptureMode.init(rawValue:)) ?? .shortcutsOnly
        keystrokeOverlayTheme =
            defaults.string(forKey: Key.keystrokeOverlayTheme.rawValue)
            .flatMap(KeystrokeOverlayTheme.init(rawValue:)) ?? .liquidGlass
        keystrokeOverlaySize =
            defaults.string(forKey: Key.keystrokeOverlaySize.rawValue)
            .flatMap(KeystrokeOverlaySize.init(rawValue:)) ?? .medium
        keystrokeOverlayOpacity = KeystrokeOverlayConfig.clampOpacity(
            defaults.object(forKey: Key.keystrokeOverlayOpacity.rawValue) as? Double ?? 0.94)
        keystrokeOverlayLingerDuration = KeystrokeOverlayConfig.clampLingerDuration(
            defaults.object(forKey: Key.keystrokeOverlayLingerDuration.rawValue) as? Double ?? 1.8)
        keystrokeOverlayMaxLines = KeystrokeOverlayConfig.clampMaxLines(
            defaults.object(forKey: Key.keystrokeOverlayMaxLines.rawValue) as? Int ?? 3)
        keystrokeOverlayAnchor =
            defaults.string(forKey: Key.keystrokeOverlayAnchor.rawValue)
            .flatMap(KeystrokeOverlayAnchor.init(rawValue:)) ?? .bottomLeft
        keystrokeOverlayDisplayTarget =
            defaults.string(forKey: Key.keystrokeOverlayDisplayTarget.rawValue)
            .flatMap(KeystrokeOverlayDisplayTarget.init(rawValue:)) ?? .active
        keystrokeOverlayCustomOrigin =
            defaults.data(forKey: Key.keystrokeOverlayCustomOrigin.rawValue)
            .flatMap { try? JSONDecoder().decode(KeystrokeCustomOrigin.self, from: $0) }?.clamped
        keystrokeOverlayShowMouseClicks =
            defaults.bool(forKey: Key.keystrokeOverlayShowMouseClicks.rawValue)
        keystrokeOverlayExcludedBundleIDs =
            defaults.stringArray(forKey: Key.keystrokeOverlayExcludedBundleIDs.rawValue)
            ?? KeystrokeExclusionPolicy.defaultExcludedBundleIDs
        idleAppsEnabled = defaults.bool(forKey: Key.idleAppsEnabled.rawValue)
        idleAppsPaused = defaults.bool(forKey: Key.idleAppsPaused.rawValue)
        if let ruleData = defaults.data(forKey: Key.idleAppsRules.rawValue),
            let decoded = try? JSONDecoder().decode([IdleAppRule].self, from: ruleData)
        {
            idleAppsRules = IdleAppsBounds.sanitizedRules(
                decoded, excludingBundleID: Bundle.main.bundleIdentifier)
        } else {
            idleAppsRules = []
        }
        idleAppsSkipAudioApps =
            defaults.object(forKey: Key.idleAppsSkipAudioApps.rawValue) as? Bool ?? true
        idleAppsSkipFullscreenApps =
            defaults.object(forKey: Key.idleAppsSkipFullscreenApps.rawValue) as? Bool ?? true
        idleAppsNotifyHUD =
            defaults.object(forKey: Key.idleAppsNotifyHUD.rawValue) as? Bool ?? true
        defaultAppsEnabled = defaults.bool(forKey: Key.defaultAppsEnabled.rawValue)
        keyboardCleanEnabled = defaults.bool(forKey: Key.keyboardCleanEnabled.rawValue)
        if let savedDuration = defaults.object(
            forKey: Key.keyboardCleanAutoUnlockSeconds.rawValue) as? Int
        {
            keyboardCleanAutoUnlockSeconds = KeyboardCleanSafetyPolicy.clampedConfiguredDuration(
                savedDuration)
        } else {
            keyboardCleanAutoUnlockSeconds = KeyboardCleanSafetyPolicy.defaultDurationSeconds
        }
        keyboardCleanUnlockShortcut =
            defaults.string(forKey: Key.keyboardCleanUnlockShortcut.rawValue)
            .flatMap(KeyboardCleanUnlockShortcut.init(rawValue:)) ?? .commandOptionControlEscape
        keyboardCleanLockPointerByDefault = defaults.bool(
            forKey: Key.keyboardCleanLockPointerByDefault.rawValue)
        keyboardCleanOverlayPlacement =
            defaults.string(forKey: Key.keyboardCleanOverlayPlacement.rawValue)
            .flatMap(KeyboardCleanOverlayPlacement.init(rawValue:)) ?? .primaryDisplay
        keyboardCleanPlaysSound =
            defaults.object(forKey: Key.keyboardCleanPlaysSound.rawValue) as? Bool ?? true
        keyboardCleanShowInMenuBar = defaults.bool(
            forKey: Key.keyboardCleanShowInMenuBar.rawValue)
        windowGesturesEnabled = defaults.bool(forKey: Key.windowGesturesEnabled.rawValue)
        windowGesturesTitlebarEnabled =
            defaults.object(forKey: Key.windowGesturesTitlebarEnabled.rawValue) as? Bool ?? true
        windowGesturesMenuBarEnabled =
            defaults.object(forKey: Key.windowGesturesMenuBarEnabled.rawValue) as? Bool ?? true
        windowGesturesDockEnabled =
            defaults.object(forKey: Key.windowGesturesDockEnabled.rawValue) as? Bool ?? true
        windowGesturesSuperchargeModifier =
            defaults.string(forKey: Key.windowGesturesSuperchargeModifier.rawValue)
            .flatMap(WindowGestureModifier.init(rawValue:)) ?? .option
        windowGesturesDisplaySwipeModifier =
            defaults.string(forKey: Key.windowGesturesDisplaySwipeModifier.rawValue)
            .flatMap(WindowGestureModifier.init(rawValue:)) ?? .command
        windowGesturesSensitivity =
            defaults.string(forKey: Key.windowGesturesSensitivity.rawValue)
            .flatMap(WindowGestureSensitivity.init(rawValue:)) ?? .normal
        windowGesturesDiagonalsEnabled =
            defaults.object(forKey: Key.windowGesturesDiagonalsEnabled.rawValue) as? Bool ?? true
        windowGesturesHapticsEnabled =
            defaults.object(forKey: Key.windowGesturesHapticsEnabled.rawValue) as? Bool ?? true
        windowGesturesPreviewEnabled =
            defaults.object(forKey: Key.windowGesturesPreviewEnabled.rawValue) as? Bool ?? true
        windowGesturesDragSnapEnabled = defaults.bool(
            forKey: Key.windowGesturesDragSnapEnabled.rawValue)
        if let mappingData = defaults.data(forKey: Key.windowGesturesMappings.rawValue),
            let decoded = try? JSONDecoder().decode(WindowGestureMappings.self, from: mappingData)
        {
            windowGesturesMappings = WindowGestureMappings(overrides: decoded.overrides)
        } else {
            windowGesturesMappings = .default
        }
        windowGesturesExcludedBundleIDs = WindowGestureExclusionPolicy.sanitizedBundleIDs(
            defaults.stringArray(forKey: Key.windowGesturesExcludedBundleIDs.rawValue) ?? [])
        scratchpadCalcEnabled = defaults.bool(forKey: Key.scratchpadCalcEnabled.rawValue)
        scratchpadCalcShowInMenuBar = defaults.bool(
            forKey: Key.scratchpadCalcShowInMenuBar.rawValue)
        scratchpadCalcFloatOnTop =
            defaults.object(forKey: Key.scratchpadCalcFloatOnTop.rawValue) as? Bool ?? true
        if let savedFont = defaults.object(forKey: Key.scratchpadCalcFontSize.rawValue) as? Double {
            scratchpadCalcFontSize = min(max(savedFont, 12), 24)
        } else {
            scratchpadCalcFontSize = 15
        }
        scratchpadCalcDefaultCurrency =
            defaults.string(forKey: Key.scratchpadCalcDefaultCurrency.rawValue) ?? "USD"
        if let savedPrecision = defaults.object(
            forKey: Key.scratchpadCalcPrecision.rawValue) as? Int
        {
            scratchpadCalcPrecision = min(max(savedPrecision, 0), 8)
        } else {
            scratchpadCalcPrecision = 4
        }
        scratchpadCalcGroupThousands =
            defaults.object(forKey: Key.scratchpadCalcGroupThousands.rawValue) as? Bool ?? true
        if let savedBase = defaults.object(
            forKey: Key.scratchpadCalcCSSBaseFontSize.rawValue) as? Double
        {
            scratchpadCalcCSSBaseFontSize = min(max(savedBase, 8), 32)
        } else {
            scratchpadCalcCSSBaseFontSize = 16
        }
        if let savedPPI = defaults.object(forKey: Key.scratchpadCalcScreenPPI.rawValue) as? Double {
            scratchpadCalcScreenPPI = min(max(savedPPI, 36), 600)
        } else {
            scratchpadCalcScreenPPI = 96
        }
        filePreviewEnabled = defaults.bool(forKey: Key.filePreviewEnabled.rawValue)
        filePreviewReplacesFileSearchQuickLook =
            defaults.object(forKey: Key.filePreviewReplacesFileSearchQuickLook.rawValue) as? Bool
            ?? true
        filePreviewReplacesShelfQuickLook =
            defaults.object(forKey: Key.filePreviewReplacesShelfQuickLook.rawValue) as? Bool
            ?? true
        filePreviewReplacesFinderSpace =
            defaults.bool(forKey: Key.filePreviewReplacesFinderSpace.rawValue)
        filePreviewCodeFontSize =
            defaults.string(forKey: Key.filePreviewCodeFontSize.rawValue)
            .flatMap(FilePreviewCodeFontSize.init(rawValue:)) ?? .standard
        filePreviewWordWrap =
            defaults.object(forKey: Key.filePreviewWordWrap.rawValue) as? Bool ?? true
        filePreviewShowInspector = defaults.bool(forKey: Key.filePreviewShowInspector.rawValue)
        filePreviewImageBackdrop =
            defaults.string(forKey: Key.filePreviewImageBackdrop.rawValue)
            .flatMap(FilePreviewBackdropStyle.init(rawValue:)) ?? .checkerboard
        agentMCPEnabled =
            defaults.object(forKey: Key.agentMCPEnabled.rawValue) as? Bool ?? true
        agentMCPHTTPEnabled = defaults.bool(forKey: Key.agentMCPHTTPEnabled.rawValue)
        let defaultMCPPort =
            (Bundle.main.bundleIdentifier?.hasSuffix(".dev") == true) ? 4964 : 4963
        if let savedPort = defaults.object(forKey: Key.agentMCPHTTPPort.rawValue) as? Int,
            (1024...65_535).contains(savedPort)
        {
            agentMCPHTTPPort = savedPort
        } else {
            agentMCPHTTPPort = defaultMCPPort
        }
        onePasswordEnabled = defaults.bool(forKey: Key.onePasswordEnabled.rawValue)
        onePasswordDefaultAction =
            defaults.string(forKey: Key.onePasswordDefaultAction.rawValue)
            .flatMap(OnePasswordDefaultAction.init(rawValue:)) ?? .copyPassword
        onePasswordClipboardClearDelay =
            defaults.string(forKey: Key.onePasswordClipboardClearDelay.rawValue)
            .flatMap(OnePasswordClipboardClearDelay.init(rawValue:)) ?? .seconds30
        onePasswordCLIPath = defaults.string(forKey: Key.onePasswordCLIPath.rawValue)
        autoOptimizeClipboardEnabled =
            defaults.bool(forKey: Key.autoOptimizeClipboardEnabled.rawValue)
        batteryChargeGuardTarget =
            BatteryChargeGuardTarget(
                rawValue: defaults.integer(forKey: Key.batteryChargeGuardTarget.rawValue)) ?? .off
        selectionBarEnabled = defaults.bool(forKey: Key.selectionBarEnabled.rawValue)
        windowDimmerEnabled = defaults.bool(forKey: Key.windowDimmerEnabled.rawValue)
        let savedDimmerOpacity = defaults.double(forKey: Key.windowDimmerOpacity.rawValue)
        windowDimmerOpacity =
            savedDimmerOpacity > 0
            ? WindowDimmerPolicy.clamp(savedDimmerOpacity) : WindowDimmerPolicy.defaultOpacity
        volumesAutoEjectOnSleep = defaults.bool(forKey: Key.volumesAutoEjectOnSleep.rawValue)
        weatherUnit =
            defaults.string(forKey: Key.weatherUnit.rawValue)
            .flatMap(WeatherUnit.init(rawValue:)) ?? .systemDefault()
        weatherLocationJSON = defaults.string(forKey: Key.weatherLocationJSON.rawValue)
    }
}
