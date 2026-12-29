import AppKit

/// Single owner of every long-lived manager. Wired up once from the app delegate.
@MainActor
@Observable
final class AppCore {
    static let shared = AppCore()

    let launcherRanking: LauncherRankingStore
    let appIndex: AppIndex
    let customCommands = CustomCommandStore()
    let quicklinks = QuicklinkStore()
    let windowLayouts = WindowLayoutStore()
    let customWindowSizes = CustomWindowSizeStore()
    let rooms = RoomStore()
    let roomMinimums = RoomMinimumSizeStore()
    let roomParking = RoomParkingLedger(
        fileURL: AppPaths.applicationSupport().appendingPathComponent("room-parking.json"))
    let roomSession = RoomSession()
    let clipboardStore = ClipboardStore(opensDatabase: ProcessRole.current == .main)
    let linkPreviews = LinkPreviewStore()
    @ObservationIgnored private var clipboardTextIndexer: ClipboardTextIndexer?
    let clipboardManager: ClipboardManager
    let snippetsStore: SnippetsStore
    let snippetListener = SnippetKeywordListener(
        syntheticEventTag: Paster.valcastEventTag)
    let textInjector: TextInjector
    let keystrokeTyper = KeystrokeTyper()
    let hotKeys = HotKeyManager()
    let dictationAudioDucker = DictationAudioDucker()
    @ObservationIgnored private(set) lazy var dictationModels =
        DictationModelStore(idleRelease: settings.dictationIdleRelease)
    @ObservationIgnored private(set) lazy var hyperKey = HyperKeyManager(
        settings: settings, hotKeys: hotKeys)
    let windowMover = WindowMover()
    let spaceSwitcher = SpaceSwitcher()
    let inputSourceSwitcher = InputSourceSwitcher()
    let settings: AppSettings
    /// Mirrors settings into settings.json; nil while the Backup pane's switch is off.
    @ObservationIgnored private var settingsFile: SettingsFileRepository?
    @ObservationIgnored private(set) lazy var settingsBindings = makeSettingsBindings()
    @ObservationIgnored private var appearanceObservation: NSKeyValueObservation?
    /// The last verdict `trackChatRoute` acted on; nil until it has read one.
    @ObservationIgnored private var chatsRunTheirOwnTools: Bool?
    @ObservationIgnored private let iconStyle = IconStyleMonitor()
    let favorites = FavoritesStore()
    let visibility = VisibilityStore()
    let aliases = AliasStore()
    let fallbacks = FallbackStore()
    let calcHistory = CalculatorHistoryStore()
    let currencyRates = CurrencyRateStore()
    let regionNumberFormat = RegionNumberFormatMonitor()
    let calendarStore = CalendarStore()
    let meetingClock = MeetingClock()
    let updateChecker = UpdateCheckStore()
    let supportReminders: SupportReminderStore
    let emojiIndex = EmojiIndex()
    let frequentEmoji = FrequentEmojiStore()
    let pinnedEmoji = PinnedEmojiStore()
    let emojiTones = EmojiToneStore()
    let runningApps = RunningAppsMonitor()
    let palette = PaletteState()
    let fileIndexer = FileIndexer()
    @ObservationIgnored private(set) lazy var fileSearch = FileSearchSession(
        index: fileIndexer.index,
        includesHiddenFiles: { UserDefaults.standard.bool(forKey: "fileSearchIncludesHiddenFiles") })
    let colorPickerStore = ColorPickerStore()
    let dictionary = DictionarySession()
    let menuSearch = MenuSearchSession()
    let windowSwitch = WindowSwitchSession()
    let browserSession = BrowserSession()
    let activationPolicy = ActivationPolicy()
    let uninstall = UninstallSession()
    let notesStore: NotesStore
    /// Lazy, so Settings' own process never builds the extension runtime.
    @ObservationIgnored private(set) lazy var extensions = ExtensionManager(clipboardStore: clipboardStore)
    let chatHistory: ChatHistoryStore
    let aiChats: AIChatSurfacesState
    let aiSettings = AISettingsStore(
        environmentStore: .keychain,
        isAppleIntelligenceAvailable: { AppleIntelligenceProvider.status().isAvailable })
    let mcpSettings = MCPSettingsStore()
    @ObservationIgnored private(set) lazy var mcpOAuth = MCPOAuthManager()
    @ObservationIgnored private(set) lazy var mcp = MCPServerManager(oauth: mcpOAuth)
    let quickActionSettings = QuickActionSettingsStore()
    let customQuickActions = CustomQuickActionStore()
    let chatPresets = ChatPresetStore()
    let chatGPTSubscription = ChatGPTSubscriptionManager()
    let installedAI = InstalledAIManager()
    let planUsage = PlanUsageMonitor()
    let folderRulesStore = FolderRulesStore()
    @ObservationIgnored private var appliedLaunchRevisions: [InstalledAIKind: Int] = [:]

    /// Settings' own process only: its line to the main app, which panes read and ask through.
    @ObservationIgnored private(set) var mainApp: MainAppLink?

    /// Set when a layout editor should open with Settings; the pane consumes it.
    var pendingWindowLayoutEdit: WindowLayoutEditRequest?
    var pendingExtensionStoreInstall: ExtensionDeepLink.StoreInstall?

    @ObservationIgnored private(set) lazy var snippetCoordinator = SnippetCoordinator(
        store: snippetsStore, listener: snippetListener, injector: textInjector,
        clipboardStore: clipboardStore, appIndex: appIndex, settings: settings,
        windowController: windowController, paletteCoordinator: paletteCoordinator,
        palette: palette,
        showMessage: { [unowned self] in self.showMessage($0, tone: $1) }, core: self)
    @ObservationIgnored private(set) lazy var dictationCoordinator = DictationCoordinator(
        settings: settings, hotKeys: hotKeys, models: dictationModels, injector: textInjector,
        audioDucker: dictationAudioDucker,
        confirmEnable: { [unowned self] in
            await self.confirm(
                title: String(localized: "Enable Dictation?"),
                message: String(
                    localized: """
                        Valcast needs microphone access for dictation and Accessibility to paste into \
                        other apps. Audio is processed on this Mac.
                        """),
                symbol: "waveform", confirmTitle: String(localized: "Continue"), tone: .neutral,
                confirmRole: .standard)
        },
        showMessage: { [unowned self] in self.showMessage($0, tone: $1) })
    @ObservationIgnored private(set) lazy var quicklinkCoordinator = QuicklinkCoordinator(
        store: quicklinks, settings: settings,
        appIndex: appIndex, injector: textInjector, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        windowController: windowController,
        paletteCoordinator: paletteCoordinator,
        clipboardHistory: { [unowned self] in self.snippetCoordinator.clipboardHistoryForExpansion() },
        core: self)

    @ObservationIgnored private(set) lazy var paletteCoordinator = PaletteCoordinator(
        palette: palette, settings: settings, appIndex: appIndex,
        fileSearch: fileSearch, menuSearch: menuSearch, windowSwitch: windowSwitch,
        windowController: windowController)
    /// Its own window and lifecycle: neither coordinator shows or closes the other's surface.
    @ObservationIgnored private(set) lazy var settingsCoordinator = SettingsCoordinator(core: self)
    @ObservationIgnored private(set) lazy var onboardingCoordinator = OnboardingCoordinator(
        core: self)
    @ObservationIgnored private(set) lazy var systemActionCoordinator = SystemActionCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var uninstallCoordinator = UninstallCoordinator(
        session: uninstall, palette: palette, paletteCoordinator: paletteCoordinator,
        appIndex: appIndex, runningApps: runningApps, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases, core: self)
    @ObservationIgnored private(set) lazy var extensionCoordinator = ExtensionCoordinator(
        extensions: extensions, palette: palette, paletteCoordinator: paletteCoordinator,
        settingsCoordinator: settingsCoordinator, settings: settings, core: self)
    @ObservationIgnored private(set) lazy var windowCommandCoordinator = WindowCommandCoordinator(
        settings: settings, paletteCoordinator: paletteCoordinator, windowMover: windowMover,
        spaceSwitcher: spaceSwitcher, customSizes: customWindowSizes)
    @ObservationIgnored private(set) lazy var customWindowSizeCoordinator =
        CustomWindowSizeCoordinator(
            store: customWindowSizes, settings: settings, appIndex: appIndex, hotKeys: hotKeys,
            favorites: favorites, visibility: visibility, ranking: launcherRanking,
            aliases: aliases, core: self)
    @ObservationIgnored private(set) lazy var windowShortcutPresetCoordinator =
        WindowShortcutPresetCoordinator(hotKeys: hotKeys, core: self)
    @ObservationIgnored private(set) lazy var windowLayoutCoordinator = WindowLayoutCoordinator(
        store: windowLayouts, settings: settings, appIndex: appIndex, hotKeys: hotKeys,
        favorites: favorites, visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var paletteOpenTimer = PaletteOpenTimer()
    @ObservationIgnored private(set) lazy var performanceCoordinator = PerformanceCoordinator(
        openTimer: paletteOpenTimer, core: self)
    @ObservationIgnored private(set) lazy var roomCoordinator = RoomCoordinator(
        store: rooms, minimums: roomMinimums, ledger: roomParking, session: roomSession,
        settings: settings, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases, palette: palette,
        paletteCoordinator: paletteCoordinator,
        hud: RoomHUDController(settings: settings, presenter: pillPresenter), core: self)
    @ObservationIgnored private(set) lazy var customCommandCoordinator = CustomCommandCoordinator(
        store: customCommands, settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        hotKeys: hotKeys, favorites: favorites, visibility: visibility,
        ranking: launcherRanking, aliases: aliases, activationPolicy: activationPolicy, core: self)
    @ObservationIgnored private(set) lazy var appleShortcutCoordinator = AppleShortcutCoordinator(
        settings: settings, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var scriptCommandCoordinator = ScriptCommandCoordinator(
        settings: settings, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        customCommandCoordinator: customCommandCoordinator, core: self)
    /// Window state, not preferences: they ride `UserDefaults` like the active note's filename.
    private nonisolated static let noteFormattingBarKey = "notesFormattingBarExpanded"
    private nonisolated static let noteWindowFitsKey = "notesWindowFitsNote"
    @ObservationIgnored private(set) lazy var notesCoordinator = NotesCoordinator(
        store: notesStore,
        settings: settings,
        appIndex: appIndex,
        core: self,
        isFormattingBarExpanded: UserDefaults.standard.bool(forKey: Self.noteFormattingBarKey),
        saveFormattingBarExpanded: {
            UserDefaults.standard.set($0, forKey: Self.noteFormattingBarKey)
        },
        fitsWindowToNote: UserDefaults.standard.object(forKey: Self.noteWindowFitsKey) as? Bool ?? true,
        saveFitsWindowToNote: { UserDefaults.standard.set($0, forKey: Self.noteWindowFitsKey) })

    @ObservationIgnored private(set) lazy var launcherCoordinator = LauncherCoordinator(
        ranking: launcherRanking, windowController: windowController,
        paletteCoordinator: paletteCoordinator,
        settingsCoordinator: settingsCoordinator,
        customCommandCoordinator: customCommandCoordinator,
        systemActionCoordinator: systemActionCoordinator,
        quicklinkCoordinator: quicklinkCoordinator,
        windowCommandCoordinator: windowCommandCoordinator,
        windowLayoutCoordinator: windowLayoutCoordinator,
        snippetCoordinator: snippetCoordinator, fileSearchCoordinator: fileSearchCoordinator,
        menuSearchCoordinator: menuSearchCoordinator,
        windowSwitchCoordinator: windowSwitchCoordinator,
        notesCoordinator: notesCoordinator, extensionCoordinator: extensionCoordinator,
        calendarCoordinator: calendarCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var fallbackCoordinator = FallbackCoordinator(
        store: fallbacks, quicklinks: quicklinks, settings: settings, visibility: visibility,
        core: self)
    @ObservationIgnored private(set) lazy var clipboardCoordinator = ClipboardCoordinator(
        clipboardStore: clipboardStore, clipboardManager: clipboardManager, settings: settings,
        appIndex: appIndex, palette: palette, windowController: windowController,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var emojiCoordinator = EmojiCoordinator(
        frequentEmoji: frequentEmoji, tones: emojiTones, settings: settings,
        windowController: windowController, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var calculatorCoordinator = CalculatorCoordinator(
        calcHistory: calcHistory, paletteCoordinator: paletteCoordinator,
        windowController: windowController, core: self)
    @ObservationIgnored private(set) lazy var calendarCoordinator = CalendarCoordinator(
        store: calendarStore, clock: meetingClock, appIndex: appIndex, settings: settings,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var fileSearchCoordinator = FileSearchCoordinator(
        settings: settings, appIndex: appIndex, session: fileSearch, indexer: fileIndexer,
        palette: palette, paletteCoordinator: paletteCoordinator,
        windowController: windowController, core: self)
    @ObservationIgnored private(set) lazy var colorPickerCoordinator = ColorPickerCoordinator(
        settings: settings, appIndex: appIndex, store: colorPickerStore,
        palette: palette, paletteCoordinator: paletteCoordinator,
        windowController: windowController, core: self)
    @ObservationIgnored private(set) lazy var screenCaptureCoordinator = ScreenCaptureCoordinator(
        settings: settings, appIndex: appIndex, paletteCoordinator: paletteCoordinator,
        hud: ScreenCaptureHUDController(settings: settings, presenter: pillPresenter), core: self)
    @ObservationIgnored private(set) lazy var menuSearchCoordinator = MenuSearchCoordinator(
        settings: settings, appIndex: appIndex, session: menuSearch, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var windowSwitchCoordinator = WindowSwitchCoordinator(
        settings: settings, appIndex: appIndex, session: windowSwitch, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var cameraCoordinator = CameraCoordinator(core: self)
    @ObservationIgnored private(set) lazy var browserCoordinator = BrowserCoordinator(
        settings: settings, appIndex: appIndex, session: browserSession, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var dictionaryCoordinator = DictionaryCoordinator(
        paletteCoordinator: paletteCoordinator)
    @ObservationIgnored private(set) lazy var updateCoordinator = UpdateCoordinator(
        store: updateChecker, core: self)
    @ObservationIgnored private(set) lazy var supportCoordinator = SupportCoordinator(
        store: supportReminders, core: self)
    @ObservationIgnored private(set) lazy var quickActionCoordinator = QuickActionCoordinator(
        settings: settings, store: quickActionSettings, customActions: customQuickActions,
        injector: textInjector, appIndex: appIndex, hotKeys: hotKeys, favorites: favorites,
        visibility: visibility, ranking: launcherRanking, aliases: aliases,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var cloudSyncCoordinator = CloudSyncCoordinator(core: self)
    @ObservationIgnored private(set) lazy var mcpCoordinator = MCPCoordinator(
        settings: settings, store: mcpSettings, manager: mcp, core: self)
    /// Its own window and lifecycle, like Settings; Quick AI is the palette's half of the feature.
    @ObservationIgnored private(set) lazy var aiChatCoordinator = AIChatCoordinator(
        chats: aiChats, settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var planUsageCoordinator = PlanUsageCoordinator(
        monitor: planUsage, settings: settings, aiSettings: aiSettings, installedAI: installedAI,
        subscription: chatGPTSubscription, core: self)
    @ObservationIgnored private(set) lazy var quickAICoordinator = QuickAICoordinator(
        chats: aiChats, settings: settings, palette: palette,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var deepLinkCoordinator = DeepLinkCoordinator(
        scheme: AppURLScheme.current, settings: settings, hotKeys: hotKeys,
        paletteCoordinator: paletteCoordinator, settingsCoordinator: settingsCoordinator,
        core: self)
    @ObservationIgnored private(set) lazy var keepAwakeCoordinator = KeepAwakeCoordinator(
        session: KeepAwakeSession(), settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var timerCoordinator = TimerCoordinator(
        store: TimerStore(fileURL: AppPaths.applicationSupport().appendingPathComponent("timers.json")),
        settings: settings, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var processesCoordinator = ProcessesCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var devCleanerCoordinator = DevCleanerCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var cheatSheetCoordinator = CheatSheetCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var batteryCoordinator = BatteryCoordinator(
        settings: settings, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var autoOptimizeCoordinator = AutoOptimizeCoordinator(
        settings: settings, clipboardManager: clipboardManager,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var selectionBarCoordinator = SelectionBarCoordinator(
        settings: settings, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var windowDimmerCoordinator = WindowDimmerCoordinator(
        settings: settings, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var volumesCoordinator = VolumesCoordinator(
        settings: settings, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var displaysCoordinator = DisplaysCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var translateCoordinator = TranslateCoordinator(
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var weatherCoordinator = WeatherCoordinator(
        settings: settings, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var contactsCoordinator = ContactsCoordinator(
        settings: settings, appIndex: appIndex, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var notchCoordinator = NotchCoordinator(
        settings: settings, appIndex: appIndex, core: self)
    @ObservationIgnored private(set) lazy var aiAgentsCoordinator = AIAgentsCoordinator(core: self)
    @ObservationIgnored private(set) lazy var menuBarCoordinator = MenuBarCoordinator(
        settings: settings, appIndex: appIndex, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var shelfCoordinator = ShelfCoordinator(
        store: ShelfStore(), settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var folderRulesCoordinator = FolderRulesCoordinator(
        store: folderRulesStore, settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var mouseScrollCoordinator = MouseScrollCoordinator(
        settings: settings, appIndex: appIndex, core: self)
    @ObservationIgnored private(set) lazy var diskUsageCoordinator = DiskUsageCoordinator(
        settings: settings, appIndex: appIndex, core: self)
    @ObservationIgnored private(set) lazy var bluetoothCoordinator = BluetoothCoordinator(
        settings: settings, appIndex: appIndex,
        paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var systemStatsCoordinator = SystemStatsCoordinator(
        settings: settings, appIndex: appIndex, core: self)
    @ObservationIgnored private(set) lazy var audioCoordinator = AudioCoordinator(
        settings: settings, appIndex: appIndex, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var keystrokeOverlayCoordinator = KeystrokeOverlayCoordinator(
        settings: settings, appIndex: appIndex, core: self)
    @ObservationIgnored private(set) lazy var idleAppsCoordinator = IdleAppsCoordinator(
        settings: settings, appIndex: appIndex, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var defaultAppsCoordinator = DefaultAppsCoordinator(
        settings: settings, appIndex: appIndex, paletteCoordinator: paletteCoordinator, core: self)
    @ObservationIgnored private(set) lazy var keyboardCleanCoordinator = KeyboardCleanCoordinator(
        settings: settings, appIndex: appIndex, core: self)
    @ObservationIgnored private(set) lazy var windowGesturesCoordinator = WindowGesturesCoordinator(
        settings: settings, appIndex: appIndex, windowMover: windowMover,
        spaceSwitcher: spaceSwitcher, core: self)
    @ObservationIgnored private(set) lazy var toolboxCoordinator = ToolboxCoordinator(core: self)
    @ObservationIgnored private(set) lazy var agentMCPCoordinator = AgentMCPCoordinator(core: self)
    @ObservationIgnored private(set) lazy var scratchpadCalcCoordinator = ScratchpadCalcCoordinator(
        settings: settings, appIndex: appIndex, currencyRates: currencyRates, core: self)
    @ObservationIgnored private(set) lazy var filePreviewCoordinator = FilePreviewCoordinator(
        settings: settings, appIndex: appIndex, core: self)
    @ObservationIgnored private(set) lazy var onePasswordCoordinator = OnePasswordCoordinator(
        settings: settings, appIndex: appIndex, paletteCoordinator: paletteCoordinator, core: self)

    @ObservationIgnored private lazy var windowController = PaletteWindowController(core: self)
    /// Every pill shares this panel, so a later one replaces the earlier rather than stacking.
    @ObservationIgnored private lazy var pillPresenter = HUDPresenter(
        anchor: .edgeInset(Theme.Size.hudEdgeOffset), dwell: Theme.Duration.messageHUD,
        screen: { [settings] in settings.openOnCursorScreen ? .underCursor : .primary })
    @ObservationIgnored private lazy var messageHUD = MessageHUDController(
        settings: settings, presenter: pillPresenter)
    private(set) var isShowingDialog = false
    /// A link that launched the app can arrive before `start` wires anything; it waits, then runs.
    @ObservationIgnored private var pendingURLs: [URL]? = []
    var isDimmingPaletteForDialog: Bool { isShowingDialog && windowController.isVisible }
    @ObservationIgnored private lazy var dialogs = DialogController(
        settings: settings,
        onPresentationChanged: { [weak self] isPresenting in
            guard let self else { return }
            isShowingDialog = isPresenting
        })
    private let healthTicker = HealthTicker()
    /// Resolved once by AppKit, so it is what this process shows until it relaunches.
    private let launchLocalization = Bundle.main.preferredLocalizations.first
    private var relaunchRequested = false

    private init() {
        let launcherRanking = LauncherRankingStore()
        let settings = AppSettings()
        let chatHistory = ChatHistoryStore(directory: AppPaths.applicationSupport())
        self.launcherRanking = launcherRanking
        self.settings = settings
        self.chatHistory = chatHistory
        supportReminders = SupportReminderStore(settings: settings)
        aiChats = AIChatSurfacesState(history: chatHistory)
        appIndex = AppIndex(ranking: launcherRanking, aliases: aliases)
        let clipboardManager = ClipboardManager(store: clipboardStore, settings: settings)
        self.clipboardManager = clipboardManager
        snippetsStore = SnippetsStore(repository: Self.snippetsRepository(for: settings))
        textInjector = TextInjector(
            clipboardManager: clipboardManager,
            settings: settings)
        let noteSelectionKey = "notesActiveFileName"
        notesStore = NotesStore(
            repository: Self.notesRepository(for: settings),
            loadSelection: {
                UserDefaults.standard.string(forKey: noteSelectionKey).map(NoteID.init(rawValue:))
            },
            saveSelection: { UserDefaults.standard.set($0?.rawValue, forKey: noteSelectionKey) })
    }

    @ObservationIgnored private lazy var servicesProvider = AppServicesProvider()

    func start(launchedByUser: Bool) {
        Signposts.interval("AppCore.start") {
            NSApp.setActivationPolicy(.accessory)
            NSApp.servicesProvider = servicesProvider
            NSUpdateDynamicServices()
            dictationAudioDucker.recover()
            load()
            loadHotKeys()
            pinnedEmoji.onPersistenceFailure = { [weak self] in
                self?.showMessage(String(localized: "Couldn't save Emoji & Symbols pins"), tone: .danger)
            }
            emojiTones.onPersistenceFailure = { [weak self] in
                self?.showMessage(String(localized: "Couldn't save the skin tone"), tone: .danger)
            }
            applyLinkPreviews()

            appIndex.batchUpdates {
                var hiddenAtLaunch: Set<CommandID> = []
                if settings.clipboardEnabled {
                    clipboardCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.clipboard.ownedCommands)
                    clipboardStore.close()
                }
                extensions.start(appIndex: appIndex, coordinator: extensionCoordinator)
                extensionCoordinator.applyEnabled()
                if settings.fileSearchEnabled {
                    fileSearchCoordinator.applyEnabled()
                    fileSearchCoordinator.applyPolicy()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.fileSearch.ownedCommands)
                }
                if settings.colorPickerEnabled {
                    colorPickerCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.colorPicker.ownedCommands)
                }
                if settings.screenCaptureEnabled {
                    screenCaptureCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.screenCapture.ownedCommands)
                }
                if settings.navigationEnabled {
                    windowSwitchCoordinator.applyEnabled()
                    menuSearchCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.navigation.ownedCommands)
                }
                if settings.browserEnabled {
                    browserCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.browser.ownedCommands)
                }
                if settings.notesEnabled {
                    notesCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.notes.ownedCommands)
                }
                if settings.aiEnabled {
                    aiChatCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.ai.ownedCommands)
                }
                if settings.aiEnabled, aiSettings.usageMenuBarEnabled {
                    planUsageCoordinator.applyEnabled()
                }
                if settings.aiEnabled, settings.mcpEnabled {
                    mcpCoordinator.applyEnabled()
                }
                customQuickActions.onChange = { [weak self] _ in
                    self?.quickActionCoordinator.applyCustomQuickActionsPresence()
                }
                quickActionCoordinator.applyEnabled()
                customCommands.onChange = { [weak self] _ in
                    self?.customCommandCoordinator.applyCustomCommandsPresence()
                }
                customCommandCoordinator.applyCustomCommandsPresence()
                applyWindowCommandsPresence()
                customWindowSizes.onChange = { [weak self] _ in
                    self?.customWindowSizeCoordinator.applyCustomWindowSizesPresence()
                }
                customWindowSizeCoordinator.applyCustomWindowSizesPresence()
                windowLayouts.onChange = { [weak self] _ in
                    self?.windowLayoutCoordinator.applyWindowLayoutsPresence()
                }
                windowLayoutCoordinator.applyWindowLayoutsPresence()
                rooms.onChange = { [weak self] _ in self?.roomCoordinator.applyRoomsPresence() }
                roomCoordinator.applyRoomsPresence()
                // A crash can leave windows parked off-screen; they come home before anything else.
                roomCoordinator.recoverParkedWindows()
                quicklinks.onChange = { [weak self] _ in
                    self?.quicklinkCoordinator.applyQuicklinksPresence()
                }
                quicklinkCoordinator.applyQuicklinksPresence()
                if settings.appleShortcutsEnabled { appleShortcutCoordinator.applyPresence() }
                if settings.scriptCommandsEnabled {
                    scriptCommandCoordinator.applyPresence()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.scriptCommands.ownedCommands)
                }
                paletteCoordinator.onLauncherShown = { [weak self] in
                    guard let self else { return }
                    if settings.appleShortcutsEnabled { appleShortcutCoordinator.refresh() }
                    if settings.scriptCommandsEnabled { scriptCommandCoordinator.launcherShown() }
                    if settings.contactsEnabled { contactsCoordinator.launcherShown() }
                    if settings.browserEnabled { browserCoordinator.launcherShown() }
                }
                paletteCoordinator.onScreenOpening = { [weak self] mode in
                    switch mode {
                    case .emoji:
                        self?.emojiIndex.loadIfNeeded(languages: SystemLanguages.preferred)
                    case .menuSearch: self?.menuSearchCoordinator.load()
                    case .switchWindows: self?.windowSwitchCoordinator.load()
                    case .rooms, .roomWindows: self?.roomCoordinator.load()
                    case .browserTabs, .browserBookmarks, .browserHistory:
                        self?.browserCoordinator.load(mode)
                    case .menuBarItems:
                        self?.menuBarCoordinator.loadSearchItems()
                    default: break
                    }
                }
                updateCoordinator.applyEnabled()
                if settings.calendarEnabled {
                    calendarCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.calendar.ownedCommands)
                }
                let timersURL = AppPaths.applicationSupport().appendingPathComponent("timers.json")
                if FileManager.default.fileExists(atPath: timersURL.path) {
                    timerCoordinator.store.load()
                }
                if settings.contactsEnabled {
                    contactsCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.contacts.ownedCommands)
                }
                if settings.notchEnabled {
                    notchCoordinator.applyEnabled()
                    if settings.notchAIAgentsEnabled { aiAgentsCoordinator.applyEnabled() }
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.notch.ownedCommands)
                }
                if settings.menuBarEnabled {
                    menuBarCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.menuBar.ownedCommands)
                }
                if settings.keepAwakeEnabled
                    || UserDefaults.standard.bool(forKey: "keepAwake.closedLidOwned")
                {
                    keepAwakeCoordinator.start()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.keepAwake.ownedCommands)
                }
                if settings.shelfEnabled {
                    shelfCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.shelf.ownedCommands)
                }
                if settings.folderRulesEnabled {
                    folderRulesCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.folderRules.ownedCommands)
                }
                if settings.mouseScrollEnabled {
                    mouseScrollCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.mouseScroll.ownedCommands)
                }
                if settings.diskUsageEnabled {
                    diskUsageCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.diskUsage.ownedCommands)
                }
                if settings.bluetoothEnabled {
                    bluetoothCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.bluetooth.ownedCommands)
                }
                if settings.systemStatsEnabled {
                    systemStatsCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.systemStats.ownedCommands)
                }
                if settings.audioEnabled {
                    audioCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.audio.ownedCommands)
                }
                if settings.keystrokeOverlayEnabled {
                    keystrokeOverlayCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.keystrokeOverlay.ownedCommands)
                }
                if settings.idleAppsEnabled {
                    idleAppsCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.idleApps.ownedCommands)
                }
                if settings.defaultAppsEnabled {
                    defaultAppsCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.defaultApps.ownedCommands)
                }
                if settings.keyboardCleanEnabled {
                    keyboardCleanCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.keyboardClean.ownedCommands)
                }
                if settings.windowGesturesEnabled {
                    windowGesturesCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.windowGestures.ownedCommands)
                }
                notchCoordinator.onSafeZonesChanged = { [weak self] rects in
                    self?.windowGesturesCoordinator.updateExcludedRects(rects)
                }
                if settings.notchEnabled {
                    windowGesturesCoordinator.updateExcludedRects(notchCoordinator.safeZoneRectsAX)
                }
                if settings.scratchpadCalcEnabled {
                    scratchpadCalcCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.scratchpadCalc.ownedCommands)
                }
                if settings.filePreviewEnabled {
                    filePreviewCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.filePreview.ownedCommands)
                }
                if settings.onePasswordEnabled {
                    onePasswordCoordinator.applyEnabled()
                } else {
                    hiddenAtLaunch.formUnion(SettingsTab.onePassword.ownedCommands)
                }
                if ToolboxCoordinator.hasPersistedPresentationMode {
                    toolboxCoordinator.start()
                }
                if !hiddenAtLaunch.isEmpty {
                    appIndex.setCommandsVisible(hiddenAtLaunch, false)
                }
            }
            currencyRates.start()
            batteryCoordinator.start()
            autoOptimizeCoordinator.start()
            selectionBarCoordinator.start()
            windowDimmerCoordinator.start()
            volumesCoordinator.start()
            updateChecker.onUpdateAvailable = { [weak self] in self?.updateCoordinator.offer($0) }
            updateCoordinator.applyAutomaticChecking()

            hyperKey.healthTicker = healthTicker
            hotKeys.modifierTapMonitor.healthTicker = healthTicker
            snippetListener.healthTicker = healthTicker

            hotKeys.onTogglePalette = { [weak self] in self?.paletteCoordinator.togglePalette() }
            hotKeys.onDictationPressed = { [weak self] in self?.dictationCoordinator.pressed() }
            hotKeys.onDictationReleased = { [weak self] in self?.dictationCoordinator.released() }
            hotKeys.onDictationCancelled = { [weak self] in self?.dictationCoordinator.cancel() }
            hotKeys.onRunCommand = { [weak self] id in self?.launcherCoordinator.runCommand(id) }
            hotKeys.onRunCommandReleased = { [weak self] id in
                if id == .toggleAudioMicMute {
                    self?.audioCoordinator.handleMicHotKeyReleased()
                }
            }
            hotKeys.onRunCustomCommand = { [weak self] id in
                self?.customCommandCoordinator.runCustomCommand(id: id)
            }
            hotKeys.onRunScriptCommand = { [weak self] entryID in
                self?.scriptCommandCoordinator.run(entryID: entryID)
            }
            hotKeys.onRunSystemAction = { [weak self] id in
                self?.systemActionCoordinator.runSystemAction(id: id)
            }
            hotKeys.onRunWindowCommand = { [weak self] id in
                self?.windowCommandCoordinator.runWindowCommand(id: id)
            }
            hotKeys.onRunWindowLayout = { [weak self] id in
                self?.windowLayoutCoordinator.runWindowLayout(id: id)
            }
            hotKeys.onEnterRoom = { [weak self] id in self?.roomCoordinator.enterRoom(id: id) }
            hotKeys.onRunCustomWindowSize = { [weak self] id in
                self?.windowCommandCoordinator.runCustomWindowSize(id: id)
            }
            hotKeys.onOpenQuicklink = { [weak self] id in
                self?.quicklinkCoordinator.openQuicklinkFromHotKey(id: id)
            }
            hotKeys.onRunQuickAction = { [weak self] id in
                self?.quickActionCoordinator.run(id: id)
            }
            hotKeys.onRunAppleShortcut = { [weak self] id in
                self?.appleShortcutCoordinator.run(id: id)
            }
            hotKeys.onExpandSnippet = { [weak self] id in
                self?.snippetCoordinator.expandSnippetFromHotKey(id: id)
            }
            hotKeys.onRunExtensionCommand = { [weak self] entryID in
                self?.extensionCoordinator.runExtensionCommand(entryID: entryID)
            }
            extensions.onDidUninstall = { [weak self] entryIDs in
                self?.extensionCoordinator.removeExtensionReferences(entryIDs: entryIDs)
            }
            appIndex.onScan = { [weak self] in
                guard let self else { return }
                hotKeys.removeAppBindings(where: appIndex.isUninstalled)
                // After the first scan, so the file's apps and panes have entries to match.
                if settings.settingsFileEnabled, settingsFile == nil {
                    startSettingsFile(importing: true)
                } else {
                    let issues = settingsBindings.launcher.applyInstalled()
                    if settingsFile != nil { reportSettingsFileIssues(issues) }
                }
                cloudSyncCoordinator.appIndexDidScan()
            }
            hotKeys.allowsAction = { [weak self] in self?.allowsHotKeyAction($0) ?? false }
            SystemActionRunner.onAsyncFailure = { [weak self] id, failure in
                self?.systemActionCoordinator.presentSystemActionFailure(id: id, failure: failure)
            }
            hotKeys.activate()
            trackHotKeyAllowance()
            // After `hotKeys.start`: Secure Input equivalents are built from the loaded bindings.
            hyperKey.onProblem = { [weak self] in self?.showMessage($0, tone: .danger) }
            hyperKey.start()

            snippetsStore.onSnapshot = { [weak self] snapshot in
                guard let self else { return }
                self.snippetCoordinator.applySnippetsLauncherPresence()
                self.snippetListener.update(snapshot.records)
                self.hotKeys.removeSnippetBindings(keeping: snapshot.fileIDs)
            }
            // Off out of the box, so an unused feature costs no load, watcher or tap.
            if settings.snippetsEnabled { snippetCoordinator.startSnippetKeywordListener() }
            // Unconditional: a disabled feature has to take its command rows down with it.
            snippetCoordinator.applySnippetsLauncherPresence()

            observeFeatureSwitches()
            agentMCPCoordinator.applySettings()

            if !OnboardingState.hasOnboarded {
                onboardingCoordinator.showOnboarding()
            } else if launchedByUser {
                paletteCoordinator.showPalette(mode: .launcher)
            }
            reportInstall(updateChecker.takeInstallReport())
            updateChecker.noteLaunch()
        }
        openPendingURLs()
    }

    /// Settings' own process: the main app's state, loaded and kept in step, no engine started.
    func startSettings() {
        guard let link = ProcessLink<SettingsWire.ToMainApp, SettingsWire.ToSettings>.standardIO()
        else { return terminate() }
        load()
        chatPresets.load()
        if settings.calendarEnabled { calendarStore.start() }
        track({ _ = $0.snippetsEnabled }, reproject: { $0.applySnippetsStoreEnabled() })
        track({ _ = $0.showInDock }, reproject: { $0.applyDockIconPolicy() })
        let mainApp = MainAppLink(link: link, mirror: makeSharedStateMirror, core: self)
        self.mainApp = mainApp
        hotKeys.onBindingEdit = { [weak mainApp] action, binding in
            mainApp?.send(.setShortcut(action, binding))
        }
        hotKeys.reloadBindings()
        mainApp.start()
    }

    /// Stops only what Settings' process started for its panes; the main app's engines are its own.
    func prepareSettingsForTermination() {
        snippetsStore.stop()
        chatGPTSubscription.stop()
        installedAI.stop()
    }

    /// Both roles: preferences applied and stores loaded; nothing here registers, taps or polls.
    private func load() {
        // Shorten AppKit's ~2–3s tooltip delay; registration domain, so a user default wins.
        UserDefaults.standard.register(defaults: ["NSInitialToolTipDelay": 250])
        applyAppearance()
        applyMotion()
        applyIconStyle()
        applyDockIconPolicy()
        observeEffectiveAppearance()
        appIndex.start(settings: settings)
        Task { await appIndex.refresh() }
        installedAI.launchSettings = { [aiSettings] in aiSettings.launch(for: $0) }
        chatGPTSubscription.launchSettings = { [aiSettings] in aiSettings.launch(for: .codex) }
        // Before `hotKeys.load` even when off: the prune reads both. docs/features/quicklinks.md
        customQuickActions.load()
        quicklinks.load()
        folderRulesStore.loadRules()
        hotKeys.displayName = { [weak self] action in self?.hotKeyDisplayName(for: action) }
        hotKeys.dictationEnabled = settings.dictationEnabled
        hotKeys.dictationHoldToTalk = settings.dictationMode == .pushToTalk
        KeyShortcut.displayedHyperChord = { [settings] in
            guard settings.hyperKey != .none else { return nil }
            return KeyShortcut.hyperChord(includesShift: settings.hyperKeyIncludesShift)
        }
        if settings.snippetsEnabled { Task { await snippetsStore.start() } }
        observeSharedSettings()
    }

    private func loadHotKeys() {
        hotKeys.load(
            customCommandIDs: Set(customCommands.commands.map(\.id)),
            quicklinkIDs: Set(quicklinks.quicklinks.map(\.id)),
            windowLayoutIDs: Set(windowLayouts.layouts.map(\.id)),
            windowRoomIDs: Set(rooms.rooms.map(\.id)),
            customWindowSizeIDs: Set(customWindowSizes.sizes.map(\.id)),
            quickActionIDs: Set(customQuickActions.actions.map(\.id)))
    }

    private func reportInstall(_ report: UpdateCheckStore.InstallReport?) {
        switch report {
        case .installed(let version):
            showMessage(String(localized: "Updated to Valcast \(version.description)"))
        case .notInstalled(let version):
            showMessage(
                String(
                    localized: """
                        \(Bundle.main.appDisplayName) \(version.description) could not be installed. \
                        Check for updates to try again.
                        """),
                tone: .danger)
        case nil:
            break
        }
    }

    private func openPendingURLs() {
        let waiting = pendingURLs ?? []
        pendingURLs = nil
        waiting.forEach(handleOpenURL)
    }

    func handleReopen() {
        if settingsCoordinator.focusExisting() { return }
        if aiChatCoordinator.focusExisting() { return }
        if onboardingCoordinator.focusExisting() { return }
        if supportCoordinator.focusExisting() { return }
        if customCommandCoordinator.focusOutputWindow() { return }
        paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: true)
    }

    func handleOpenURL(_ url: URL) {
        if pendingURLs != nil {
            pendingURLs?.append(url)
            return
        }
        if deepLinkCoordinator.handles(url) {
            deepLinkCoordinator.open(url)
            return
        }
        guard ExtensionDeepLink.claims(url) else { return }
        guard let route = ExtensionDeepLink.route(url: url) else {
            paletteCoordinator.showPalette(mode: .launcher, restoreAnyMode: true)
            return
        }
        switch route {
        case .command(let link):
            extensionCoordinator.runDeepLink(link)
        case .storeInstall(let install):
            extensionCoordinator.showStoreInstall(install)
        }
    }

    func allowsHotKeyAction(_ action: HotKeyAction) -> Bool {
        guard visibility.allowsHotKey(action) else { return false }
        // A disabled feature drops its commands from the launcher; their shortcuts go too.
        switch action {
        case .dictation: return settings.dictationEnabled
        case .command(let id): return appIndex.isCommandEnabled(id)
        case .windowCommand, .customWindowSize, .windowLayout, .windowRoom:
            return settings.windowManagementEnabled
        case .customCommand(let id):
            return settings.customCommandsEnabled && customCommands.command(id: id)?.isEnabled == true
        // Snippets load after `start()`; observing `snippets` re-registers them once they arrive.
        case .snippet(let id):
            return settings.snippetsEnabled && snippetsStore.record(id: id)?.snippet.isEnabled == true
        case .quickAction: return settings.quickActionsEnabled
        case .quicklink(let id):
            return settings.quicklinksEnabled && quicklinks.quicklink(id: id)?.isEnabled == true
        case .appleShortcut: return settings.appleShortcutsEnabled
        case .extensionCommand: return settings.extensionsEnabled
        case .scriptCommand: return settings.scriptCommandsEnabled
        case .togglePalette, .app, .settingsPane, .systemAction: return true
        }
    }

    /// The store-backed half of the conflict message; `HotKeyManager` names the catalogs itself.
    private func hotKeyDisplayName(for action: HotKeyAction) -> String? {
        switch action {
        case .app(let bundleID):
            return appIndex.apps.first { $0.kind == .application && $0.bundleID == bundleID }?.name
        case .settingsPane(let bundleID):
            return appIndex.apps.first { $0.kind == .systemSettings && $0.bundleID == bundleID }?
                .name
        case .customCommand(let id):
            return customCommands.command(id: id)?.name
        case .quicklink(let id):
            return quicklinks.quicklink(id: id)?.name
        case .quickAction(let id):
            return customQuickActions.action(id: id)?.name
        case .windowLayout(let id):
            return windowLayouts.layout(id: id)?.name
        case .windowRoom(let id):
            return rooms.room(id: id)?.name
        case .customWindowSize(let id):
            return customWindowSizes.size(id: id)?.name
        case .appleShortcut(let id):
            return appleShortcutCoordinator.name(of: id)
        case .snippet(let id):
            return snippetsStore.record(id: id)?.snippet.name
        case .extensionCommand(let entryID):
            return appIndex.apps.first { $0.kind == .extensionCommand && $0.id == entryID }?.name
        case .scriptCommand(let entryID):
            return scriptCommandCoordinator.script(entryID: entryID)?.title
        case .togglePalette, .dictation, .command, .systemAction, .windowCommand:
            return nil
        }
    }

    func flushNotesForTermination() async {
        await notesCoordinator.prepareForTermination()
    }

    func flushLauncherRankingForTermination() async {
        await launcherRanking.flush()
    }

    func stopDictationForTermination() async {
        if settings.dictationEnabled { dictationCoordinator.prepareForTermination() }
        dictationAudioDucker.restoreImmediately()
        await dictationAudioDucker.waitForTransition()
        await dictationModels.stop()
    }

    func stopKeepAwakeForTermination() async {
        guard ProcessRole.current == .main else { return }
        await keepAwakeCoordinator.stopForTermination(isRelaunch: relaunchRequested)
    }

    func stopToolboxForTermination() async {
        guard ProcessRole.current == .main, ToolboxCoordinator.hasPersistedPresentationMode else {
            return
        }
        await toolboxCoordinator.stopForTermination(isRelaunch: relaunchRequested)
    }

    /// Only the main app fetches; turning either switch off also empties the cache on disk.
    func applyLinkPreviews() {
        linkPreviews.setEnabled(
            ProcessRole.current == .main && settings.clipboardEnabled
                && settings.clipboardLinkPreviewsEnabled)
    }

    /// Idempotent: both switches are tracked, and either one flipping re-runs the whole decision.
    func applyClipboardTextSearch() {
        guard settings.clipboardEnabled, settings.clipboardTextSearchEnabled else {
            clipboardStore.onItemsChanged = nil
            clipboardStore.onSearchResultsChanged = nil
            clipboardStore.setTextSearchEnabled(false)
            clipboardTextIndexer?.stop()
            return
        }
        guard clipboardStore.setTextSearchEnabled(true) else {
            showMessage(
                String(localized: "Couldn't enable text recognition for clipboard history."),
                tone: .danger)
            return
        }
        clipboardStore.setTextSearchActive(palette.isVisible)
        // Kept across a disable: the indexer reschedules itself once a cancelled run winds down.
        let indexer =
            clipboardTextIndexer
            ?? ClipboardTextIndexer(
                store: clipboardStore,
                canRun: { [weak self] in
                    ClipboardTextIndexer.isSystemIdle
                        || (self?.palette.isVisible == true && self?.palette.mode == .clipboard)
                })
        clipboardTextIndexer = indexer
        clipboardStore.onItemsChanged = { [weak indexer] in indexer?.schedule() }
        clipboardStore.onSearchResultsChanged = { [weak self] query, previous, current in
            self?.clipboardCoordinator.followSearchResults(query: query, previous: previous, current: current)
        }
        indexer.start()
    }

    func relaunch() {
        guard !relaunchRequested else { return }
        relaunchRequested = true
        terminate()
    }

    /// AppKit's termination loop must start outside a Swift task or dispatch callback.
    func terminate() {
        RunLoop.main.perform(inModes: [.common]) {
            MainActor.assumeIsolated { NSApp.terminate(nil) }
        }
    }

    func prepareForTermination() {
        if settings.dictationEnabled { dictationCoordinator.prepareForTermination() }
        settingsFile?.flush()
        cloudSyncCoordinator.flush()
        extensions.flush()
        clipboardTextIndexer?.stop()
        // Caps Lock first: its remap is the one teardown that outlives the process.
        hyperKey.prepareForTermination()
        windowLayoutCoordinator.prepareForTermination()
        roomCoordinator.prepareForTermination()
        if ProcessRole.current == .main {
            agentMCPCoordinator.prepareForTermination()
            if settings.keepAwakeEnabled
                || UserDefaults.standard.bool(forKey: "keepAwake.closedLidOwned")
            {
                keepAwakeCoordinator.prepareForTermination()
            }
            timerCoordinator.prepareForTermination()
            if settings.notchEnabled { notchCoordinator.prepareForTermination() }
            aiAgentsCoordinator.prepareForTermination()
            if settings.menuBarEnabled { menuBarCoordinator.prepareForTermination() }
            if settings.folderRulesEnabled { folderRulesCoordinator.prepareForTermination() }
            if settings.mouseScrollEnabled { mouseScrollCoordinator.prepareForTermination() }
            if settings.diskUsageEnabled { diskUsageCoordinator.prepareForTermination() }
            if settings.bluetoothEnabled { bluetoothCoordinator.prepareForTermination() }
            if settings.systemStatsEnabled { systemStatsCoordinator.prepareForTermination() }
            if settings.audioEnabled {
                audioCoordinator.prepareForTermination(isRelaunch: relaunchRequested)
            }
            if settings.keystrokeOverlayEnabled {
                keystrokeOverlayCoordinator.prepareForTermination(isRelaunch: relaunchRequested)
            }
            if settings.idleAppsEnabled { idleAppsCoordinator.prepareForTermination() }
            if settings.defaultAppsEnabled { defaultAppsCoordinator.prepareForTermination() }
            if settings.keyboardCleanEnabled { keyboardCleanCoordinator.prepareForTermination() }
            if settings.windowGesturesEnabled { windowGesturesCoordinator.prepareForTermination() }
            if settings.scratchpadCalcEnabled { scratchpadCalcCoordinator.prepareForTermination() }
            toolboxCoordinator.prepareForTermination()
            if settings.filePreviewEnabled { filePreviewCoordinator.prepareForTermination() }
        }
        inputSourceSwitcher.endSession()
        textInjector.prepareForTermination()
        keystrokeTyper.cancel()
        snippetListener.stop()
        snippetsStore.stop()
        aiChats.reset()
        chatGPTSubscription.stop()
        mcpOAuth.stop()
        mcp.stop()
        installedAI.stop()
        updateCoordinator.installStagedUpdate()
        if relaunchRequested { RelaunchRunner.relaunchAfterExit(Bundle.main.bundleURL) }
    }

    /// Only the tool whose own path or variables changed is checked again; the rest keep running.
    private func applyInstalledLaunches() {
        let revisions = aiSettings.launchRevisions
        let enabled =
            settings.aiEnabled || settings.quickActionsEnabled
            ? aiSettings.enabledInstalledProviders : []
        for kind in InstalledAIKind.allCases where appliedLaunchRevisions[kind] != revisions[kind] {
            guard enabled.contains(kind) else { continue }
            if kind == .codex {
                chatGPTSubscription.stop()
                chatGPTSubscription.refresh()
            } else {
                installedAI.refresh(kind: kind)
            }
        }
        appliedLaunchRevisions = revisions
    }

    @discardableResult
    func applyInstalledAILifecycle() -> Task<Void, Never> {
        let enabledKinds =
            settings.aiEnabled || settings.quickActionsEnabled
            ? aiSettings.enabledInstalledProviders : []
        var tasks: [Task<Void, Never>] = []
        if enabledKinds.contains(.codex) {
            tasks.append(
                chatGPTSubscription.phase == .idle
                    ? chatGPTSubscription.refresh()
                    : chatGPTSubscription.currentRefreshTask())
        } else {
            chatGPTSubscription.stop()
        }
        tasks.append(installedAI.ensure(enabledKinds: enabledKinds))
        return Task { for task in tasks { await task.value } }
    }

    /// Permissive guardrails: the text transformed is the reader's own, which `.default` refuses.
    func quickActionProvider(for action: QuickAction) throws -> any AIProvider {
        quickActionSettings.repairModel(
            against: aiSettings.connections, fallback: aiSettings.defaultModel)
        guard let selection = quickActionSettings.model(for: action) ?? aiSettings.defaultModel
        else {
            throw AIProviderError.unavailable(
                String(localized: "Choose a model in Settings \u{2192} Quick Actions."))
        }
        return try AIProviderFactory.make(
            selection: selection, settings: aiSettings, subscription: chatGPTSubscription,
            installedAI: installedAI,
            guardrails: .permissiveContentTransformations)
    }

    // MARK: - Feature switches

    /// Both roles: what a shown surface or a recorder's conflict check reads.
    private func observeSharedSettings() {
        track({ _ = $0.appearance }, reproject: { $0.applyAppearance() })
        track({ _ = $0.animationsEnabled }, reproject: { $0.applyMotion() })
        track({ _ = $0.iconStyle }, reproject: { $0.applyIconStyle() })
        track(
            {
                _ = $0.dictationEnabled
                _ = $0.dictationMode
            },
            reproject: {
                $0.hotKeys.dictationHoldToTalk = $0.settings.dictationMode == .pushToTalk
                $0.hotKeys.dictationEnabled = $0.settings.dictationEnabled
            })
        track({ _ = $0.snippetsFolder }, reproject: { $0.applySnippetsFolder() })
    }

    private func observeFeatureSwitches() {
        track(
            { _ = $0.automaticallyCheckForUpdates },
            reproject: { $0.updateCoordinator.applyAutomaticChecking() })
        track({ _ = $0.iCloudSyncEnabled }, reproject: { $0.cloudSyncCoordinator.applyEnabled() })
        track(
            {
                _ = $0.agentMCPEnabled
                _ = $0.agentMCPHTTPEnabled
                _ = $0.agentMCPHTTPPort
            },
            reproject: { $0.agentMCPCoordinator.applySettings() })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowManagementShowInLauncher
            },
            reproject: {
                $0.applyWindowCommandsPresence()
                $0.customWindowSizeCoordinator.applyCustomWindowSizesPresence()
            })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowLayoutsShowInLauncher
            }, reproject: { $0.windowLayoutCoordinator.applyWindowLayoutsPresence() })
        track(
            {
                _ = $0.windowManagementEnabled
                _ = $0.windowRoomsShowInLauncher
            }, reproject: { $0.roomCoordinator.applyEnabled() })
        track(
            {
                _ = $0.customCommandsEnabled
                _ = $0.customCommandsShowInLauncher
            }, reproject: { $0.customCommandCoordinator.applyCustomCommandsPresence() })
        track(
            {
                _ = $0.quicklinksEnabled
                _ = $0.quicklinksShowInLauncher
            }, reproject: { $0.quicklinkCoordinator.applyQuicklinksPresence() })
        track(
            { _ = $0.appleShortcutsEnabled },
            reproject: { $0.appleShortcutCoordinator.applyPresence() })
        track(
            {
                _ = $0.scriptCommandsEnabled
                _ = $0.scriptCommandDirectories
            }, reproject: { $0.scriptCommandCoordinator.applyPresence() })
        track(
            { _ = $0.clipboardEnabled }, reproject: { $0.clipboardCoordinator.applyEnabled() })
        track(
            { _ = $0.clipboardTextSearchEnabled }, reproject: { $0.applyClipboardTextSearch() })
        track(
            {
                _ = $0.clipboardEnabled
                _ = $0.clipboardLinkPreviewsEnabled
            }, reproject: { $0.applyLinkPreviews() })
        track(
            { _ = $0.fileSearchEnabled },
            reproject: {
                $0.fileSearchCoordinator.applyEnabled()
                if $0.settings.fileSearchEnabled { $0.fileSearchCoordinator.applyPolicy() }
            })
        track({ _ = $0.colorPickerEnabled }, reproject: { $0.colorPickerCoordinator.applyEnabled() })
        track({ _ = $0.browserEnabled }, reproject: { $0.browserCoordinator.applyEnabled() })
        track(
            { _ = $0.browserTabsShowInLauncher },
            reproject: { $0.browserCoordinator.applyLauncherTabs() })
        track(
            palette,
            {
                _ = $0.isVisible
                _ = $0.mode
                _ = $0.query
            }, reproject: { $0.browserCoordinator.paletteChanged() })
        track(
            {
                _ = $0.screenCaptureEnabled
                _ = $0.aiEnabled
            }, reproject: { $0.screenCaptureCoordinator.applyEnabled() })
        track(
            { _ = $0.fileSearchShowInLauncher },
            reproject: { $0.fileSearchCoordinator.applyLauncherFiles() })
        // Two features, one switch: each coordinator gates only its own command and mode.
        track(
            { _ = $0.navigationEnabled },
            reproject: {
                $0.windowSwitchCoordinator.applyEnabled()
                $0.menuSearchCoordinator.applyEnabled()
            })
        track({ _ = $0.notesEnabled }, reproject: { $0.notesCoordinator.applyEnabled() })
        track(
            { _ = $0.notesShowsInMenuBar }, reproject: { $0.notesCoordinator.applyMenuBarItem() })
        track({ _ = $0.aiEnabled }, reproject: { $0.aiChatCoordinator.applyEnabled() })
        track({ _ = $0.aiEnabled }, reproject: { $0.planUsageCoordinator.applyEnabled() })
        track(
            aiSettings, { _ = $0.usageMenuBarEnabled },
            reproject: { $0.planUsageCoordinator.applyEnabled() })
        track(
            { _ = $0.dictationIdleRelease },
            reproject: {
                $0.dictationModels.setIdleRelease($0.settings.dictationIdleRelease)
            })
        track(
            {
                _ = $0.aiEnabled
                _ = $0.mcpEnabled
            }, reproject: { $0.mcpCoordinator.applyEnabled() })
        track(
            { _ = $0.quickActionsEnabled },
            reproject: { $0.quickActionCoordinator.applyEnabled() })
        track({ _ = $0.showInDock }, reproject: { $0.applyDockIconPolicy() })
        track({ _ = $0.calendarEnabled }, reproject: { $0.calendarCoordinator.applyEnabled() })
        track({ _ = $0.contactsEnabled }, reproject: { $0.contactsCoordinator.applyEnabled() })
        track({ _ = $0.notchEnabled }, reproject: { $0.notchCoordinator.applyEnabled() })
        track(
            {
                _ = $0.notchEnabled
                _ = $0.notchAIAgentsEnabled
            }, reproject: { $0.aiAgentsCoordinator.applyEnabled() })
        track(
            {
                _ = $0.notchScreenMode
                _ = $0.notchNonNotchStyle
                _ = $0.notchIslandMaterial
                _ = $0.notchHomeLayout
                _ = $0.notchShowsAgentFace
                _ = $0.notchShowInFullScreen
                _ = $0.notchOpenOnHover
                _ = $0.notchHoverDelay
                _ = $0.notchHapticsEnabled
                _ = $0.notchShowsNowPlaying
                _ = $0.notchShowsTimers
                _ = $0.notchShowsKeepAwake
                _ = $0.notchShowsCharging
                _ = $0.notchShowsVolumeHUD
                _ = $0.notchShowsBatteryHUD
                _ = $0.notchShowsTimerFinishedHUD
                _ = $0.notchAIAgentsEnabled
                _ = $0.notchVolumeMixerEnabled
                _ = $0.notchLyricsEnabled
                _ = $0.notchShowsMicrophone
                _ = $0.notchShowsDownloadsHUD
                _ = $0.notchShowsScreenshotsHUD
                _ = $0.notchDisplayControlEnabled
            }, reproject: { $0.notchCoordinator.applySettings() })
        track({ _ = $0.menuBarEnabled }, reproject: { $0.menuBarCoordinator.applyEnabled() })
        track(
            {
                _ = $0.menuBarDisplayMode
                _ = $0.menuBarAlwaysHiddenEnabled
                _ = $0.menuBarToggleIcon
                _ = $0.menuBarShowOnHover
                _ = $0.menuBarShowOnClick
                _ = $0.menuBarShowOnScroll
                _ = $0.menuBarAutoRehide
                _ = $0.menuBarRehideDelay
            }, reproject: { $0.menuBarCoordinator.applySettings() })
        track(
            palette,
            {
                _ = $0.isVisible
                _ = $0.mode
            },
            reproject: {
                guard $0.settings.menuBarEnabled else { return }
                if !$0.palette.isVisible || $0.palette.mode != .menuBarItems {
                    $0.menuBarCoordinator.clearSearchItems()
                }
            })
        track({ _ = $0.keepAwakeEnabled }, reproject: { $0.keepAwakeCoordinator.applyEnabled() })
        track({ _ = $0.shelfEnabled }, reproject: { $0.shelfCoordinator.applyEnabled() })
        track({ _ = $0.shelfShowsInMenuBar }, reproject: { $0.shelfCoordinator.applyMenuBarItem() })
        track(
            {
                _ = $0.shelfShakeToSummon
                _ = $0.shelfShakeSensitivity
                _ = $0.shelfShakeModifier
            }, reproject: { $0.shelfCoordinator.applyShakeMonitor() })
        track(
            {
                _ = $0.folderRulesEnabled
                _ = $0.folderRulesPaused
            }, reproject: { $0.folderRulesCoordinator.applyEnabled() })
        track({ _ = $0.mouseScrollEnabled }, reproject: { $0.mouseScrollCoordinator.applyEnabled() })
        track(
            {
                _ = $0.mouseScrollSmoothEnabled
                _ = $0.mouseScrollReverseVertical
                _ = $0.mouseScrollReverseHorizontal
                _ = $0.mouseScrollPreset
                _ = $0.mouseScrollStepSize
                _ = $0.mouseScrollDurationMs
                _ = $0.mouseScrollAccelerationPercent
                _ = $0.mouseScrollHorizontalModifier
                _ = $0.mouseScrollBoostModifier
                _ = $0.mouseScrollBoostMultiplier
                _ = $0.mouseScrollBypassModifier
                _ = $0.mouseScrollSideButtons
                _ = $0.mouseScrollMiddleClickAction
                _ = $0.mouseScrollExceptionMode
                _ = $0.mouseScrollAppRules
            }, reproject: { $0.mouseScrollCoordinator.applyConfiguration() })
        track({ _ = $0.diskUsageEnabled }, reproject: { $0.diskUsageCoordinator.applyEnabled() })
        track({ _ = $0.bluetoothEnabled }, reproject: { $0.bluetoothCoordinator.applyEnabled() })
        track(
            {
                _ = $0.bluetoothShowsMenuBarOverview
                _ = $0.bluetoothOverviewStyle
                _ = $0.bluetoothPinnedDevices
                _ = $0.bluetoothLowBatteryAlertEnabled
                _ = $0.bluetoothLowBatteryThreshold
            }, reproject: { $0.bluetoothCoordinator.reconcileMenuBar() })
        track({ _ = $0.systemStatsEnabled }, reproject: { $0.systemStatsCoordinator.applyEnabled() })
        track(
            {
                _ = $0.systemStatsMenuBarVisible
                _ = $0.systemStatsCombinedMenuBar
                _ = $0.systemStatsUpdateInterval
                _ = $0.systemStatsDisplayStyle
                _ = $0.systemStatsSensors
            }, reproject: { $0.systemStatsCoordinator.applyConfiguration() })
        track({ _ = $0.audioEnabled }, reproject: { $0.audioCoordinator.applyEnabled() })
        track({ _ = $0.idleAppsEnabled }, reproject: { $0.idleAppsCoordinator.applyEnabled() })
        track(
            {
                _ = $0.idleAppsPaused
                _ = $0.idleAppsRules
                _ = $0.idleAppsSkipAudioApps
                _ = $0.idleAppsSkipFullscreenApps
                _ = $0.idleAppsNotifyHUD
            }, reproject: { $0.idleAppsCoordinator.applyConfiguration() })
        track({ _ = $0.defaultAppsEnabled }, reproject: { $0.defaultAppsCoordinator.applyEnabled() })
        track(
            {
                _ = $0.audioMenuBarStyle
                _ = $0.audioShowMicMutedBadge
                _ = $0.audioMicBadgeCorner
                _ = $0.interfaceSize
            }, reproject: { if $0.settings.audioEnabled { $0.audioCoordinator.applySettings() } })
        track(
            { _ = $0.keystrokeOverlayEnabled },
            reproject: { $0.keystrokeOverlayCoordinator.applyEnabled() })
        track(
            {
                _ = $0.keystrokeOverlayShowMenuBarIcon
                _ = $0.keystrokeOverlayCaptureMode
                _ = $0.keystrokeOverlayTheme
                _ = $0.keystrokeOverlaySize
                _ = $0.keystrokeOverlayOpacity
                _ = $0.keystrokeOverlayLingerDuration
                _ = $0.keystrokeOverlayMaxLines
                _ = $0.keystrokeOverlayAnchor
                _ = $0.keystrokeOverlayDisplayTarget
                _ = $0.keystrokeOverlayCustomOrigin
                _ = $0.keystrokeOverlayShowMouseClicks
                _ = $0.keystrokeOverlayExcludedBundleIDs
            }, reproject: { $0.keystrokeOverlayCoordinator.applyConfiguration() })
        track(
            { _ = $0.keyboardCleanEnabled },
            reproject: { $0.keyboardCleanCoordinator.applyEnabled() })
        track(
            { _ = $0.keyboardCleanShowInMenuBar },
            reproject: { $0.keyboardCleanCoordinator.applyMenuBarItem() })
        track(
            { _ = $0.windowGesturesEnabled },
            reproject: { $0.windowGesturesCoordinator.applyEnabled() })
        track(
            {
                _ = $0.windowGesturesTitlebarEnabled
                _ = $0.windowGesturesMenuBarEnabled
                _ = $0.windowGesturesDockEnabled
                _ = $0.windowGesturesSuperchargeModifier
                _ = $0.windowGesturesDisplaySwipeModifier
                _ = $0.windowGesturesSensitivity
                _ = $0.windowGesturesDiagonalsEnabled
                _ = $0.windowGesturesHapticsEnabled
                _ = $0.windowGesturesPreviewEnabled
                _ = $0.windowGesturesDragSnapEnabled
                _ = $0.windowGesturesMappings
                _ = $0.windowGesturesExcludedBundleIDs
            }, reproject: { $0.windowGesturesCoordinator.applyConfiguration() })
        track(
            { _ = $0.scratchpadCalcEnabled },
            reproject: { $0.scratchpadCalcCoordinator.applyEnabled() })
        track(
            { _ = $0.scratchpadCalcShowInMenuBar },
            reproject: { $0.scratchpadCalcCoordinator.applyMenuBarItem() })
        track(
            {
                _ = $0.scratchpadCalcFloatOnTop
                _ = $0.scratchpadCalcFontSize
                _ = $0.scratchpadCalcDefaultCurrency
                _ = $0.scratchpadCalcPrecision
                _ = $0.scratchpadCalcGroupThousands
                _ = $0.scratchpadCalcCSSBaseFontSize
                _ = $0.scratchpadCalcScreenPPI
            }, reproject: { $0.scratchpadCalcCoordinator.applySettings() })
        track(
            { [currencyRates] _ in _ = currencyRates.rates },
            reproject: {
                if $0.settings.scratchpadCalcEnabled { $0.scratchpadCalcCoordinator.applySettings() }
            })
        track(
            { _ = $0.filePreviewEnabled },
            reproject: { $0.filePreviewCoordinator.applyEnabled() })
        track(
            { _ = $0.filePreviewReplacesFinderSpace },
            reproject: { $0.filePreviewCoordinator.applyFinderSpace() })
        track(
            { _ = $0.onePasswordEnabled },
            reproject: { $0.onePasswordCoordinator.applyEnabled() })
        track({ _ = $0.keepAwakeMode }, reproject: { $0.keepAwakeCoordinator.applyMode() })
        track(
            {
                _ = $0.keepAwakeMenuBarVisibility
                _ = $0.keepAwakeShowsCountdown
                _ = $0.keepAwakeClickAction
            }, reproject: { $0.keepAwakeCoordinator.applyMenuBarItem() })
        track(
            {
                _ = $0.keepAwakeNudgeUserActivity
                _ = $0.keepAwakeEndingWarningMinutes
                _ = $0.keepAwakeEndOnLowBattery
                _ = $0.keepAwakeLowBatteryThreshold
                _ = $0.keepAwakeEndOnPowerDisconnect
                _ = $0.keepAwakeEndClosedLidOnLowBattery
                _ = $0.keepAwakeClosedLidBatteryThreshold
            }, reproject: { $0.keepAwakeCoordinator.applySessionOptions() })
        track({ _ = $0.keepAwakeTriggers }, reproject: { $0.keepAwakeCoordinator.applyTriggers() })
        track(
            {
                _ = $0.calendarShowInLauncher
                _ = $0.calendarLauncherLimit
            }, reproject: { $0.calendarCoordinator.publishEntries() })
        track(
            { _ = $0.calendarSpan },
            reproject: { $0.calendarCoordinator.applySpan() })
        track(
            {
                _ = $0.autoJoinMeetings
                _ = $0.menuBarEvents
                _ = $0.calendarMenuBarDisplay
                _ = $0.menuBarLinkedEventsOnly
                _ = $0.hideCurrentEvent
            }, reproject: { $0.calendarCoordinator.applyClock() })
        track(
            {
                _ = $0.fileSearchScopes
                _ = $0.fileSearchIncludesHiddenFiles
                _ = $0.fileSearchIgnorePatterns
                _ = $0.fileSearchRemovedDefaultPatterns
            }, reproject: { $0.fileSearchCoordinator.applyPolicy() })
        track({ _ = $0.snippetsEnabled }, reproject: { $0.snippetCoordinator.applySnippetsEnabled() })
        // Not a feature switch, but the same re-projection: a combo has the chord's ⇧ bit baked in.
        track({ _ = $0.hyperKeyIncludesShift }, reproject: { $0.applyHyperChord() })
        track(
            { _ = $0.snippetsShowInLauncher },
            reproject: { $0.snippetCoordinator.applySnippetsLauncherPresence() })
        track({ _ = $0.language }, reproject: { $0.offerLanguageRelaunch() })
        track({ _ = $0.interfaceSize }, reproject: { $0.windowController.applyInterfaceSize() })
        // Settings panes did these on change; settings.json can change them with no pane open.
        track(
            { _ = $0.clipboardRetention },
            reproject: { $0.clipboardCoordinator.applyRetention($0.settings.clipboardRetention) })
        track(aiSettings, { _ = $0.retention }, reproject: { $0.aiChatCoordinator.applyRetention() })
        track(aiSettings, { _ = $0.launchRevisions }, reproject: { $0.applyInstalledLaunches() })
        // Settings' process flips these, so the tools they start must follow here, not in a pane.
        track(
            {
                _ = $0.aiEnabled
                _ = $0.quickActionsEnabled
            }, reproject: { _ = $0.applyInstalledAILifecycle() })
        track(
            aiSettings, { _ = $0.enabledInstalledProviders },
            reproject: { _ = $0.applyInstalledAILifecycle() })
        track({ _ = $0.extensionsEnabled }, reproject: { $0.extensionCoordinator.applyEnabled() })
        track(
            { _ = $0.extensionsShowInLauncher },
            reproject: { $0.extensionCoordinator.applyExtensionsLauncherPresence() })
        track({ _ = $0.notesFolder }, reproject: { $0.applyNotesFolder() })
        trackChatRoute()
    }

    /// `.system` resolves to `nil`, so AppKit follows macOS with nothing polling.
    private func applyAppearance() {
        NSApp.appearance = settings.appearance.nsAppearance
    }

    /// A built panel keeps the behaviour it was made with, so the live ones are re-pointed.
    private func applyMotion() {
        Motion.isEnabled = settings.animationsEnabled
        for case let panel as any AnimatedPanel in NSApp.windows {
            panel.followMotion()
        }
    }

    private func applyIconStyle() {
        IconCache.style.tilesFollowSystem = settings.iconStyle == .system
    }

    private func applyDockIconPolicy() {
        switch ProcessRole.current {
        case .main:
            activationPolicy.allowsDockIcon = settings.showInDock
        case .settings:
            let policy: NSApplication.ActivationPolicy = settings.showInDock ? .regular : .accessory
            if NSApp.activationPolicy() != policy {
                NSApp.setActivationPolicy(policy)
                _ = settingsCoordinator.focusExisting()
            }
        case .mcp, .ctl, .agentHook:
            break
        }
    }

    private var isLanguagePending: Bool { settings.language.rawValue != launchLocalization }

    private func offerLanguageRelaunch() {
        guard isLanguagePending else { return }
        Task {
            guard
                await confirm(
                    title: String(localized: "Relaunch Valcast?"),
                    message: String(localized: "The new language applies after Valcast relaunches."),
                    symbol: "globe", confirmTitle: String(localized: "Relaunch"), tone: .neutral,
                    confirmRole: .standard, dismissTitle: String(localized: "Later")),
                isLanguagePending
            else { return }
            relaunch()
        }
    }

    /// IconCache is told here, not from `applyAppearance()`, which never fires under `.system`.
    private func observeEffectiveAppearance() {
        // Synchronous on main, so no row can cache a tile under the outgoing appearance's key.
        let options: NSKeyValueObservingOptions = [.initial]
        appearanceObservation = NSApp.observe(\.effectiveAppearance, options: options) { [weak self] app, _ in
            MainActor.assumeIsolated {
                IconCache.setDarkSurface(app.effectiveAppearance.isDark)
                self?.scriptCommandCoordinator.appearanceChanged()
            }
        }
    }

    private func track(
        _ reads: @escaping @Sendable @MainActor (AppSettings) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        track(settings, reads, reproject: reproject)
    }

    /// Fires synchronously on main before the write lands, so the task re-arms and re-reads.
    private func track<Store: AnyObject & Sendable>(
        _ store: Store,
        _ reads: @escaping @Sendable @MainActor (Store) -> Void,
        reproject: @escaping @Sendable @MainActor (AppCore) -> Void
    ) {
        withObservationTracking {
            reads(store)
        } onChange: { [weak self] in
            Task { @MainActor in
                guard let self else { return }
                self.track(store, reads, reproject: reproject)
                reproject(self)
            }
        }
    }

    /// Re-arms on whatever `allowsHotKeyAction` read: feature switches, visibility, dictation.
    private func trackHotKeyAllowance() {
        withObservationTracking {
            hotKeys.applyAllowance()
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackHotKeyAllowance() }
        }
    }

    /// A chat route that runs its own MCP client decides which servers Valcast runs itself.
    private func trackChatRoute() {
        let runsOwnTools = withObservationTracking {
            aiChatCoordinator.everyChatRunsItsOwnTools
        } onChange: { [weak self] in
            Task { @MainActor in self?.trackChatRoute() }
        }
        // Re-read on every streaming flush, so only a changed verdict reaches the servers.
        defer { chatsRunTheirOwnTools = runsOwnTools }
        guard let previous = chatsRunTheirOwnTools, previous != runsOwnTools else { return }
        mcpCoordinator.applyEnabled()
    }

    /// Without a Hyper key the chord means nothing, so a literal ⌃⌥⌘ combo is left as recorded.
    private func applyHyperChord() {
        guard settings.hyperKey != .none else { return }
        hotKeys.retargetHyperBindings(includesShift: settings.hyperKeyIncludesShift)
    }

    /// Settings lists snippets but never expands them, so it runs the store without the listener.
    private func applySnippetsStoreEnabled() {
        if settings.snippetsEnabled {
            Task { await snippetsStore.start() }
        } else {
            snippetsStore.stop()
        }
    }

    private func applySnippetsFolder() {
        let repository = Self.snippetsRepository(for: settings)
        Task { await snippetsStore.relocate(to: repository) }
    }

    private func applyNotesFolder() {
        let repository = Self.notesRepository(for: settings)
        Task { await notesStore.relocate(to: repository) }
    }

    private static func snippetsRepository(for settings: AppSettings) -> SnippetRepository {
        SnippetRepository(
            snippetsDirectory: AppPaths.contentFolder(settings.snippetsFolder, named: "Snippets"))
    }

    private static func notesRepository(for settings: AppSettings) -> NotesRepository {
        NotesRepository(notesDirectory: AppPaths.contentFolder(settings.notesFolder, named: "Notes"))
    }

    private func applyWindowCommandsPresence() {
        let visible = settings.windowManagementEnabled && settings.windowManagementShowInLauncher
        appIndex.setWindowCommandsVisible(visible)
    }

    // MARK: - Settings file

    /// Mirrors settings into settings.json from now on; `importing` applies the file's own first.
    func startSettingsFile(importing: Bool) {
        guard settingsFile == nil else { return }
        let file = SettingsFileRepository(
            fileURL: AppPaths.settingsFile(), bindings: settingsBindings.bindings,
            commit: settingsBindings.commit)
        file.onIssues = { [weak self] issues in self?.reportSettingsFileIssues(issues) }
        settingsFile = file
        settings.settingsFileEnabled = true
        file.start(importing: importing)
    }

    /// Stops the mirror; the file stays on disk as last written.
    func stopSettingsFile() {
        settingsFile?.flush()
        settingsFile = nil
        settings.settingsFileEnabled = false
    }

    private func makeSettingsBindings() -> SettingsBindingSet {
        let shortcuts = HotKeySettingsFile(hotKeys: hotKeys)
        let launcher = LauncherSettingsFile(
            appIndex: appIndex, aliases: aliases, visibility: visibility, shortcuts: shortcuts)
        let bindings = SettingsFileSchema.bindings(
            settings: settings, ai: aiSettings, quickActions: quickActionSettings,
            shortcuts: shortcuts, launcher: launcher,
            windowManagement: WindowManagementSettingsFile(
                sizes: customWindowSizes, layouts: windowLayouts, rooms: rooms, aliases: aliases,
                shortcuts: shortcuts))
        return SettingsBindingSet(bindings: bindings, commit: shortcuts.commit, launcher: launcher)
    }

    private func reportSettingsFileIssues(_ issues: [SettingsFileIssue]) {
        guard let summary = SettingsFileIssue.summary(issues) else { return }
        showMessage(summary, tone: .danger)
    }

    // MARK: - Interruption

    var currentActivity: UpdateActivity {
        UpdateActivity(
            isExpandingSnippet: textInjector.isDelivering,
            isRunningExtension: extensions.running != nil,
            isUninstalling: uninstall.isTrashing,
            isRecordingHotKey: hotKeys.recordingAction != nil,
            isShowingDialog: isShowingDialog,
            isPaletteVisible: paletteCoordinator.isVisible)
    }

    var canInterruptUser: Bool { UpdateReadiness.evaluate(currentActivity) == nil }

    // MARK: - Dialogs, routed here so `dialogs` stays the single owner

    func showNotice(title: String, message: String, symbol: String, tone: DialogTone) async {
        await dialogs.notice(title: title, message: message, symbol: symbol, tone: tone)
    }

    /// `tone` styles the glyph, `confirmRole` the button; separate on purpose.
    func confirm(
        title: String, message: String?, symbol: String?, confirmTitle: String,
        tone: DialogTone = .danger, confirmRole: DialogAction.Role = .destructive,
        dismissTitle: String = String(localized: "Cancel")
    ) async -> Bool {
        await dialogs.confirm(
            title: title, message: message, symbol: symbol, tone: tone, confirmTitle: confirmTitle,
            confirmRole: confirmRole, dismissTitle: dismissTitle)
    }

    /// A question with more than two answers; the returned index is into `options`.
    func choose(
        title: String, message: String?, symbol: String?, options: [DialogAction],
        defaultIndex: Int, tone: DialogTone = .neutral
    ) async -> Int {
        await dialogs.choose(
            title: title, message: message, symbol: symbol, tone: tone, options: options,
            defaultIndex: defaultIndex)
    }

    /// A failure with one usable second option; `true` when the user takes it.
    func reportFailure(
        title: String, message: String, symbol: String, recovery: String?
    ) async
        -> Bool
    {
        await dialogs.reportFailure(
            title: title, message: message, symbol: symbol, recovery: recovery)
    }

    /// The transient success/info pill, so `messageHUD` stays single-owned alongside `dialogs`.
    func showMessage(_ message: String, tone: DialogTone = .success) {
        messageHUD.show(message: message, tone: tone)
    }

    func showMessage(
        _ message: String, tone: DialogTone = .success, actionTitle: String,
        onAction: @escaping () -> Void
    ) {
        messageHUD.showActionable(
            message: message, tone: tone, actionTitle: actionTitle, onAction: onAction)
    }

    /// The same pill with a spinner, for work the reader started and cannot otherwise see running.
    func showProgress(_ message: String, onCancel: (() -> Void)? = nil) {
        messageHUD.showProgress(message: message, onCancel: onCancel)
    }

    func hideProgress() {
        messageHUD.dismiss()
    }

    func pickVolume(current: Float32) async -> Float32? {
        await dialogs.pickVolume(current: current)
    }

    func fillSnippetArguments(
        snippetName: String, arguments: [SnippetTemplateEngine.MissingArgument]
    ) async -> [String: String]? {
        await dialogs.fillSnippetArguments(snippetName: snippetName, arguments: arguments)
    }

    func editClipboardText(_ text: String) async -> String? {
        await dialogs.editClipboardText(text)
    }
}
