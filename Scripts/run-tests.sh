#!/bin/bash
# The test suite: each harness compiles the shipped sources it guards. See docs/testing.md.

set -uo pipefail

# Absolute: the workers re-enter this script after the cd, where a relative $0 would not resolve.
SELF="$(cd "$(dirname "$0")" && pwd)/$(basename "$0")"
cd "$(dirname "$0")/.." || exit 1

BIN="${TMPDIR:-/tmp}/valcast-harness"
mkdir -p "$BIN"

# `--exec` is the worker half: xargs re-enters here once per queued harness.
if [ "${1:-}" = "--exec" ]; then
    shift
    name=$1 opt=$2
    shift 2
    : > "$BIN/$name.running"
    trap 'rm -f "$BIN/$name.running" "$BIN/$name.time"' EXIT
    fail() {
        printf '\033[31mFAIL\033[0m  %-25s %s\n' "$name" "$1"
        : > "$BIN/$name.failed"
        exit 0
    }
    TIMEFORMAT=%1R
    if ! compiled=$( { time swiftc -swift-version 6 "$opt" "$@" "Tests/$name.swift" -o "$BIN/$name" > "$BIN/$name.log" 2>&1; } 2>&1 ); then
        fail "did not compile"
    fi
    { time "$BIN/$name" > "$BIN/$name.log" 2>&1; } 2> "$BIN/$name.time" &
    pid=$!
    # macOS ships no `timeout`, so the worker polls; a wedged harness must fail, not stall.
    ticks=0
    while kill -0 "$pid" 2>/dev/null; do
        if [ "$ticks" -ge $((VALCAST_TEST_TIMEOUT * 5)) ]; then
            { pkill -KILL -P "$pid"; kill -KILL "$pid"; wait "$pid"; } 2>/dev/null
            printf '\n[run-tests] killed after %ss without finishing\n' "$VALCAST_TEST_TIMEOUT" >> "$BIN/$name.log"
            fail "timed out after ${VALCAST_TEST_TIMEOUT}s"
        fi
        ticks=$((ticks + 1))
        sleep 0.2
    done
    wait "$pid"
    status=$?
    took=$(< "$BIN/$name.time")
    if [ "$status" -gt 128 ]; then fail "crashed (signal $((status - 128))) after ${took}s"; fi
    if [ "$status" -ne 0 ]; then fail "assertion failed after ${took}s"; fi
    printf '\033[32mok\033[0m    %-25s %5ss  \033[2m(compile %ss)\033[0m\n' "$name" "$took" "$compiled"
    exit 0
fi

failed=()
ran=0
only="${1:-}"

# `--index` feeds harness compile commands to .compile, as xcodebuild never compiles Tests/.
emit_db=0
DB="${TMPDIR:-/tmp}/valcast-compile-db.json"
if [ "$only" = "--index" ]; then
    emit_db=1
    only=""
    printf '[' > "$DB"
fi

QUEUE="$BIN/queue"
# `--index` queues nothing, so it must never reset the state of a suite already running.
if [ "$emit_db" -eq 0 ]; then
    # Queue, logs and verdicts are shared by path, so a second suite in this $TMPDIR waits its turn.
    if [ -z "${VALCAST_SUITE_LOCKED:-}" ]; then
        export VALCAST_SUITE_LOCKED=1
        lockf -k -t 0 "$BIN/suite.lock" true 2>/dev/null || echo "Waiting for the suite already running…" >&2
        exec lockf -k "$BIN/suite.lock" "$SELF" "$@"
    fi
    : > "$QUEUE"
    rm -f "$BIN"/*.failed "$BIN"/*.running
fi

# `slow` dispatches in the first wave; `index` only claims editor flags for a hand-run harness.
run() {
    local opt=-Onone pri=1 index_only=0
    while :; do
        case "$1" in
            slow)  pri=0; shift;;
            -O)    opt=-O; shift;;
            index) index_only=1; shift;;
            *)     break;;
        esac
    done
    local name=$1
    shift
    if [ -n "$only" ] && [ "$name" != "$only" ]; then return 0; fi
    if [ "$index_only" -eq 1 ] && [ "$emit_db" -eq 0 ]; then return 0; fi
    ran=$((ran + 1))

    # Absolute paths: sourcekit-lsp ignores `directory` for relative arguments and indexes nothing.
    if [ "$emit_db" -eq 1 ]; then
        local sources=()
        for source in "$@" "Tests/$name.swift"; do sources+=("$PWD/$source"); done
        [ "$ran" -gt 1 ] && printf ',' >> "$DB"
        printf '{"directory":"%s","command":"swiftc -swift-version 6 -sdk %s' \
            "$PWD" "$(xcrun --show-sdk-path --sdk macosx)" >> "$DB"
        printf ' %s' "${sources[@]}" >> "$DB"
        # Only `Tests/` files: `.compile` is last-wins, so a shipped source keeps the app's command.
        local claimed=""
        for source in "${sources[@]}"; do
            case "$source" in *"/Tests/"*) claimed="$claimed${claimed:+,}\"$source\"";; esac
        done
        printf '","files":[%s]}' "$claimed" >> "$DB"
        return 0
    fi

    # xargs splits the queue on whitespace, so no harness source path may contain a space.
    printf '%s %s %s %s\n' "$pri" "$name" "$opt" "$*" >> "$QUEUE"
}

L=Valcast/Features/Launcher/Model
# What a sync source needs from iCloud Sync, for harnesses compiling a whole Service folder.
SYNC="Valcast/Features/CloudSync/Model/*.swift Valcast/Features/CloudSync/Service/SyncSource.swift Valcast/Features/CloudSync/Service/RecordSyncSource.swift Valcast/Features/Settings/Model/SettingsFileKey.swift Valcast/DesignSystem/IconTint.swift"
run slow -O FuzzTests      $L/SearchRelevance.swift $L/ScriptRomanization.swift \
                           $L/LauncherMatch.swift $L/EntryNaming.swift $L/LauncherOrder.swift \
                           $L/LauncherRankingStore.swift $L/LauncherSuggestions.swift
run index -O LauncherSearchPerformanceTests \
                           $L/SearchRelevance.swift $L/ScriptRomanization.swift \
                           $L/LauncherMatch.swift $L/EntryNaming.swift $L/LauncherOrder.swift \
                           $L/LauncherRankingStore.swift
FS=Valcast/Features/FileSearch
FILE_INDEX="$FS/Service/FileIndex.swift $FS/Service/FileIndexSnapshot.swift $FS/Service/FileIndexCrawler.swift"
run FileSearchTests        $FS/Model/*.swift
run FileIndexTests         $FS/Model/*.swift $FILE_INDEX
run FileSearchSessionTests $FS/Model/*.swift $FS/Service/FileSearchSession.swift \
                           $FS/Service/SpotlightFileSearch.swift $FILE_INDEX
run MenuSearchTests        $L/SearchRelevance.swift \
                           Valcast/Features/MenuSearch/Model/*.swift \
                           Valcast/Features/MenuSearch/Service/*.swift
run WindowSwitchTests      $L/SearchRelevance.swift \
                           Valcast/Features/WindowSwitcher/Model/*.swift
run BrowserTests           $L/SearchRelevance.swift Valcast/Features/Browser/Model/*.swift
run index FileSearchPerformanceTests $FS/Model/*.swift $FILE_INDEX
run RankingTests           $L/SearchRelevance.swift $L/ScriptRomanization.swift \
                           $L/LauncherMatch.swift $L/LauncherRankingStore.swift
run ScopesTests            $L/SearchScopes.swift
run AppNameTests           Valcast/Platform/AppDisplayName.swift \
                           Valcast/Platform/BundleLocalization.swift \
                           $L/SearchRelevance.swift
run FavoritesTests         $L/FavoriteSlots.swift
run LatencySamplesTests    Valcast/Features/Performance/Model/LatencySamples.swift
run AppInstallationTests   $L/SearchRelevance.swift $L/ScriptRomanization.swift \
                           $L/LauncherMatch.swift $L/EntryNaming.swift $L/LauncherOrder.swift \
                           $L/LauncherRankingStore.swift $L/LauncherSuggestions.swift $L/SearchScopes.swift \
                           Valcast/Features/Launcher/Service/AppIndex.swift \
                           Valcast/Features/Launcher/Service/AppLauncher.swift \
                           Valcast/Features/Launcher/Service/RunningAppsMonitor.swift \
                           Valcast/Features/Launcher/Service/FavoritesStore.swift \
                           $FS/Model/FileSearchResult.swift \
                           Valcast/Features/Launcher/Service/AliasStore.swift \
                           Valcast/Features/Launcher/Service/VisibilityStore.swift \
                           Valcast/Features/Launcher/Service/BundleNameCache.swift \
                           Valcast/Platform/AppDisplayName.swift Valcast/Platform/BundleLocalization.swift \
                           Valcast/Platform/SystemLanguages.swift \
                           Valcast/Platform/Images/FileIconStamp.swift Valcast/Platform/Memo.swift \
                           Valcast/Platform/Signposts.swift Valcast/Platform/NotificationToken.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/DesignSystem/IconTint.swift
run LauncherFileTests      $L/LauncherFileFormat.swift \
                           Valcast/Features/Settings/Model/SettingsFileJSON.swift
run LauncherSettingsFileTests \
                           $L/LauncherFileFormat.swift $L/CommandID.swift $L/CommandCatalog.swift \
                           Valcast/Features/Launcher/Service/LauncherSettingsFile.swift \
                           Valcast/Features/Launcher/Service/AliasStore.swift \
                           Valcast/Features/Launcher/Service/VisibilityStore.swift \
                           Valcast/Features/Settings/SettingsTab.swift \
                           Valcast/Features/Settings/Model/*.swift \
                           Valcast/Features/HotKeys/Service/HotKeySettingsFile.swift \
                           Valcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Valcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Valcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Valcast/Features/HotKeys/Model/HotKeySpelling.swift \
                           Valcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Valcast/Features/HotKeys/Model/ModifierKey.swift \
                           Valcast/Features/HotKeys/Model/HyperKey.swift \
                           Valcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Valcast/Platform/ASCIIKeyboardLayout.swift \
                           Valcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/SystemActions/Model/SystemAction.swift \
                           Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/Snippets/Model/Snippet.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/DesignSystem/IconTint.swift
run AppleShortcutTests     Valcast/Features/AppleShortcuts/Model/*.swift
run CalcTests              Valcast/Features/Calculator/Model/*.swift
run index CalcPerformanceTests Valcast/Features/Calculator/Model/*.swift
run CalendarTests          Valcast/Features/Calendar/Model/*.swift \
                           Valcast/Features/Calendar/UI/EventEditorSession.swift
run ClipboardTests         Valcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorFormat.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift
run LinkPreviewTests       Valcast/Features/Clipboard/Model/LinkMetadata.swift
run ClipboardSyncTests     Valcast/Features/Clipboard/Service/ClipboardSyncSource.swift \
                           Valcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorFormat.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift $SYNC
run ClipboardCoordinatorTests Valcast/Features/Clipboard/UI/ClipboardCoordinator.swift \
                           Valcast/Features/Clipboard/UI/PasteDeckSession.swift \
                           Valcast/Features/Clipboard/Model/*.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Palette/PaletteState.swift Valcast/Palette/PaletteMode.swift \
                           Valcast/Palette/HoverArming.swift \
                           Valcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Valcast/Features/Emoji/Model/EmojiToneMemory.swift \
                           Valcast/Features/FileSearch/Model/FileSearchFilter.swift \
                           Valcast/Features/FileSearch/Model/FileSearchResult.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift
run ClipboardThumbnailTests Valcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorFormat.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Valcast/Platform/ProcessExit.swift \
                           Valcast/Platform/Images/ImageThumbnail.swift \
                           Valcast/Platform/Images/ThumbnailCache.swift
# `Q` is the URL detector a drag payload builds its link with, rather than a second one.
Q=Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift
run ClipboardSearchTests   Valcast/Features/Clipboard/Model/*.swift Valcast/Platform/Images/ImageDerivative.swift $Q
run PasteSequenceTests     Valcast/Features/Clipboard/Model/*.swift Valcast/Platform/Images/ImageDerivative.swift $Q
run PasteDeckTests         Valcast/Features/Clipboard/Model/*.swift Valcast/Platform/Images/ImageDerivative.swift $Q
run ClipboardTextTests     Valcast/Features/Clipboard/Model/*.swift Valcast/Platform/Images/ImageDerivative.swift $Q \
                           Valcast/Features/Clipboard/Service/ClipboardTextExtractor.swift \
                           Valcast/Features/Clipboard/Service/ClipboardImageHighlighter.swift \
                           Valcast/Features/Clipboard/Service/ClipboardTextIndexer.swift \
                           Valcast/Features/Clipboard/Service/ClipboardTextWorker.swift \
                           Valcast/Platform/ProcessExit.swift
run PasteboardTests        Valcast/Platform/PasteboardFiles.swift \
                           Valcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorFormat.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Valcast/Features/Clipboard/Service/ClipboardManager.swift \
                           Valcast/Features/Clipboard/Service/Paster.swift
run index ClipboardFilePerformanceTests \
                           Valcast/Platform/PasteboardFiles.swift \
                           Valcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorFormat.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Valcast/Features/Clipboard/Service/ClipboardManager.swift
run index ClipboardThumbnailPerformanceTests \
                           Valcast/Platform/ProcessExit.swift \
                           Valcast/Platform/Images/ImageThumbnail.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Platform/Images/ThumbnailCache.swift
run EmojiTests             Valcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Valcast/Features/Emoji/Model/EmojiGridGeometry.swift \
                           Valcast/Features/Emoji/Model/EmojiToneMemory.swift \
                           Valcast/Features/Emoji/Model/EmojiData.generated.swift
run EmojiSearchTests       Valcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Valcast/Features/Emoji/Model/EmojiData.generated.swift \
                           Valcast/Features/Emoji/Service/EmojiIndex.swift \
                           Valcast/Features/Emoji/Service/FrequentEmojiStore.swift \
                           Valcast/Features/Emoji/Service/PinnedEmojiStore.swift \
                           Valcast/Features/Launcher/Model/SearchRelevance.swift \
                           Valcast/Platform/AppPaths.swift Valcast/Platform/Memo.swift
run index EmojiSearchPerformanceTests \
                           Valcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Valcast/Features/Emoji/Model/EmojiData.generated.swift \
                           Valcast/Features/Emoji/Service/EmojiIndex.swift \
                           Valcast/Features/Emoji/Service/FrequentEmojiStore.swift \
                           Valcast/Features/Launcher/Model/SearchRelevance.swift \
                           Valcast/Platform/AppPaths.swift Valcast/Platform/Memo.swift
run PaletteSelectionTests  Valcast/Features/PaletteRowIndex.swift \
                           Valcast/Features/Emoji/Model/EmojiGridGeometry.swift
run AppearanceTests        Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/Features/Settings/AppAppearance.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/IconTint.swift
run LanguageTests          Valcast/Features/Settings/AppLanguage.swift
run LocalizedResourceTests Valcast/Platform/LocalizedResource.swift
run RelaunchTests          Valcast/App/AppDelegate.swift Valcast/Platform/RelaunchRunner.swift
run InterfaceSizeTests     Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/Features/Settings/InterfaceSize.swift \
                           Valcast/Features/Extensions/Model/ExtensionFormMetrics.swift \
                           Valcast/DesignSystem/IconTint.swift
run PalettePlacementTests  Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/Features/Settings/InterfaceSize.swift \
                           Valcast/Palette/PalettePlacement.swift \
                           Valcast/DesignSystem/IconTint.swift
run PaletteMenuClickTests  Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/Platform/WindowLevel.swift \
                           Valcast/Platform/NotificationToken.swift \
                           Valcast/DesignSystem/Interaction/KeyboardFocus.swift \
                           Valcast/DesignSystem/Interaction/Motion.swift \
                           Valcast/DesignSystem/Interaction/AnimatedPanel.swift \
                           Valcast/Palette/PalettePanel.swift \
                           Valcast/DesignSystem/IconTint.swift
run FormInputTests         Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/DesignSystem/FormTextInput.swift \
                           Valcast/DesignSystem/FormTextArea.swift \
                           Valcast/DesignSystem/IconTint.swift
run ScrollRevealTests      Valcast/DesignSystem/Scrolling/SelectionReveal.swift
run RedactionTests         Valcast/DesignSystem/RedactedPlaceholder.swift
run KeyboardFocusTests     Valcast/DesignSystem/Interaction/KeyboardFocus.swift
run CommandEscapeTapTests  Valcast/Palette/CommandEscapeTap.swift
run PaletteEscapeTests     Valcast/Palette/PaletteMode.swift \
                           Valcast/Palette/PaletteEscapeAction.swift \
                           Valcast/Palette/CommandEscapeTap.swift \
                           Valcast/Features/Settings/EscapeKeyBehavior.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift
run PaletteToggleTests     Valcast/Palette/PaletteToggleAction.swift
run PaletteNavigationTests Valcast/Palette/PaletteState.swift \
                           Valcast/Palette/PaletteMode.swift \
                           Valcast/Palette/HoverArming.swift \
                           Valcast/Features/Emoji/Model/EmojiCatalog.swift \
                           Valcast/Features/Emoji/Model/EmojiToneMemory.swift \
                           Valcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Valcast/Features/FileSearch/Model/FileSearchFilter.swift \
                           Valcast/Features/FileSearch/Model/FileSearchResult.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorFormat.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift
run PaletteFilterTests     Valcast/Palette/PaletteMode.swift \
                           Valcast/Palette/PaletteFilterAction.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift
run ActionMenuSearchTests  Valcast/Palette/ActionMenuSearchQuery.swift \
                            Valcast/Features/Launcher/Model/SearchRelevance.swift
run PaletteShortcutTests   Valcast/Palette/PaletteShortcut.swift
run ASCIILayoutTests       Valcast/Platform/ASCIIKeyboardLayout.swift
run PaletteTabTests        Valcast/Palette/PaletteMode.swift \
                           Valcast/Palette/PaletteTabAction.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift
run CompactBarTests        Valcast/Features/Launcher/Model/CompactBarSelection.swift \
                           Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/Settings/Model/*.swift \
                           Valcast/Features/Launcher/Model/CommandID.swift \
                           Valcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Valcast/Features/QuickActions/Model/QuickAction.swift \
                           Valcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Valcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/SystemActions/Model/SystemAction.swift \
                           Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/Snippets/Model/Snippet.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/DesignSystem/IconTint.swift
run FallbackTests          Valcast/Features/Launcher/Model/Fallback.swift \
                           Valcast/Features/Launcher/Model/CommandID.swift \
                           Valcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Valcast/Features/QuickActions/Model/QuickAction.swift \
                           Valcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Valcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/SystemActions/Model/SystemAction.swift \
                           Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/Snippets/Model/Snippet.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/DesignSystem/IconTint.swift
run DictionaryTests        Valcast/Features/Dictionary/Model/DictionaryEntry.swift \
                           Valcast/Features/Dictionary/Model/DictionaryMarkup.swift
run DictationTests         Valcast/Features/Dictation/Model/DictationModel.swift Valcast/Features/Dictation/Model/DictationIdleRelease.swift Valcast/Features/Dictation/Model/DictationLanguage.swift Valcast/Features/Dictation/Model/DictationTextFormatter.swift
run DictationCueTests      Valcast/Features/Dictation/Service/DictationCueRunner.swift
run DictationFieldTests    Valcast/Features/Dictation/Model/DictationModel.swift \
                           Valcast/Features/Dictation/Model/DictationAudioChunks.swift \
                           Valcast/Features/Dictation/Model/DictationMode.swift \
                           Valcast/Features/Dictation/Model/DictationDestination.swift \
                           Valcast/Features/Dictation/Model/DictationTextFormatter.swift \
                           Valcast/Features/Dictation/Service/DictationCoordinator.swift \
                           Valcast/Features/Dictation/Service/DictationInsertionContext.swift \
                           Valcast/Features/AI/UI/ChatComposerTextView.swift \
                           Valcast/Features/TextInjection/Model/*.swift Valcast/Features/TextInjection/Service/*.swift \
                           Valcast/Features/Snippets/Model/*.swift \
                           Valcast/Platform/AccessibilityText.swift \
                           Valcast/Platform/PasteboardFiles.swift \
                           Valcast/Platform/Appearance.swift Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/IconTint.swift
run DictationVolumeTests   Valcast/Features/Dictation/Model/DictationVolumeSnapshot.swift \
                           Valcast/Features/Dictation/Service/DictationAudioDucker.swift \
                           Valcast/Platform/AppPaths.swift
run index -O DictationPerformanceTests Valcast/Platform/ProcessExit.swift \
                           Valcast/Features/Dictation/Model/DictationModel.swift \
                           Valcast/Features/Dictation/Service/DictationWire.swift \
                           Valcast/Platform/PipeFraming.swift
run DictationInferenceTests Valcast/Features/Dictation/Model/DictationAudioChunks.swift \
    Valcast/Features/Dictation/Service/DictationSpectrum.swift \
    Valcast/Features/Dictation/Helper/DictationTensor.swift Valcast/Features/Dictation/Helper/DictationTokenizer.swift \
    Valcast/Features/Dictation/Helper/DictationMel.swift
run PipeFramingTests      Valcast/Platform/PipeFraming.swift Valcast/Platform/ProcessLink.swift \
                           Valcast/Platform/ProcessExit.swift Valcast/App/ProcessRole.swift \
                           Valcast/App/ProcessLink+Role.swift Valcast/Platform/LaunchedExecutable.swift
run SharedStateMirrorTests Valcast/App/SharedStateMirror.swift Valcast/App/ProcessRole.swift \
                           Valcast/Platform/NotificationToken.swift
run DictationWorkerTests   Valcast/Features/Dictation/Model/DictationModel.swift \
                           Valcast/Features/Dictation/Model/DictationIdleRelease.swift \
                           Valcast/Features/Dictation/Service/DictationWire.swift \
                           Valcast/Platform/PipeFraming.swift \
                           Valcast/Features/Dictation/Service/DictationWorker.swift \
                           Valcast/Features/Dictation/Service/DictationModelStore.swift \
                           Valcast/Features/Dictation/Service/DictationModelDownloader.swift \
                           Valcast/Platform/ProcessExit.swift Valcast/Platform/AppPaths.swift
run HotKeyTests            Valcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Valcast/Features/HotKeys/Model/ModifierKey.swift \
                           Valcast/Features/HotKeys/Model/ModifierKeyDetector.swift \
                           Valcast/Features/HotKeys/Model/DoubleTapDetector.swift \
                           Valcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Valcast/Features/HotKeys/Model/HotKeySpelling.swift \
                           Valcast/Features/HotKeys/Model/HyperKey.swift \
                           Valcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Valcast/Platform/ASCIIKeyboardLayout.swift \
                           Valcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Valcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Valcast/Features/QuickActions/Model/QuickAction.swift \
                           Valcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Valcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Valcast/Features/Launcher/Model/CommandID.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/SystemActions/Model/SystemAction.swift \
                           Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/Snippets/Model/Snippet.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/DesignSystem/IconTint.swift
run CalloutTests           Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/Features/HotKeys/UI/CalloutPlacement.swift \
                           Valcast/DesignSystem/IconTint.swift
run IconCacheTests         Valcast/Platform/Appearance.swift \
                           Valcast/Platform/Images/IconCache.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/IconTint.swift
run EntryIconTests         Valcast/Platform/Appearance.swift \
                           Valcast/Platform/Images/IconCache.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/Platform/Images/FileIconStamp.swift \
                           Valcast/DesignSystem/IconTint.swift
run ExtensionIconTests     Valcast/Platform/Appearance.swift \
                           Valcast/Platform/AppDisplayName.swift \
                           Valcast/Platform/Images/IconCache.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/Platform/Compression/Zlib.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/Features/Extensions/Model/ExtensionBootConfig.swift \
                           Valcast/Features/Extensions/Model/ExtensionLaunchType.swift \
                           Valcast/Features/Extensions/Model/ExtensionManifest.swift \
                           Valcast/Features/Extensions/Model/ExtensionRefreshPolicy.swift \
                           Valcast/Features/Extensions/Model/ExtensionRefreshState.swift \
                           Valcast/Features/Extensions/Model/RenderNode.swift \
                           Valcast/Features/Extensions/Service/ExtensionCatalog.swift \
                           Valcast/Features/Extensions/Service/ExtensionFetcher.swift \
                           Valcast/Platform/ProcessExit.swift \
                           Valcast/Features/Extensions/Service/ExtensionNodeShims.swift \
                           Valcast/Features/Extensions/Service/ExtensionRuntime.swift \
                           Valcast/Features/Extensions/Service/ExtensionIconCache.swift \
                           Valcast/Features/Extensions/UI/ExtensionAnimatedImage.swift \
                           Valcast/Features/Extensions/UI/ExtensionImage.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Valcast/DesignSystem/IconTint.swift
run SystemActionTests      Valcast/Features/SystemActions/Model/SystemAction.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/DesignSystem/IconTint.swift
run MicrophoneMuteTests    Valcast/Features/SystemActions/Service/SystemActionFailure.swift \
                           Valcast/Features/SystemActions/Service/SystemActionRunner+Microphone.swift
run VolumeTests            Valcast/Features/SystemActions/Model/VolumeLevel.swift
run ScreenCaptureTests     Valcast/Features/ScreenCapture/Model/ScreenCaptureGeometry.swift \
                           Valcast/Features/ScreenCapture/Model/ScreenCaptureReading.swift \
                           Valcast/Features/ScreenCapture/Model/ScreenCaptureFileName.swift \
                           Valcast/Features/ScreenCapture/Model/ScreenCaptureQuickAccessLayout.swift \
                           Valcast/Features/ScreenCapture/Model/ScreenCaptureLoupe.swift \
                           Valcast/Features/ScreenCapture/Model/AnnotateDocument.swift \
                           Valcast/Features/ScreenCapture/Model/ScreenCaptureStitcher.swift \
                           Valcast/Features/ScreenCapture/Model/ScreenCaptureRecordingConfig.swift \
                           Valcast/Features/ScreenCapture/Model/ScreenCaptureAllInOne.swift
run WindowCommandTests     Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Valcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Valcast/Features/WindowManagement/Model/WindowActionMemory.swift \
                           Valcast/Platform/LocalizedResource.swift
run WindowPresetTests      Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/WindowShortcutPreset.swift \
                           Valcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Valcast/Features/HotKeys/Model/ModifierKey.swift \
                           Valcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Valcast/Features/HotKeys/Model/HyperKey.swift \
                           Valcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Valcast/Platform/ASCIIKeyboardLayout.swift \
                           Valcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Valcast/Platform/LocalizedResource.swift
run SpaceGestureTests      Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/SpaceGesture.swift \
                           Valcast/Platform/LocalizedResource.swift
run WindowLayoutTests      Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Valcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutPlan.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutStore.swift \
                           Valcast/Features/WindowManagement/Model/CustomWindowSize.swift \
                           Valcast/Features/WindowManagement/Model/CustomWindowSizeStore.swift \
                           Valcast/Platform/LocalizedResource.swift
run DeepLinkTests          Valcast/Features/DeepLinks/Model/DeepLink.swift \
                           Valcast/Features/DeepLinks/Model/DeepLinkInput.swift \
                           Valcast/Features/DeepLinks/Model/DeepLinkConsentPolicy.swift \
                           Valcast/Features/DeepLinks/Model/DeepLinkSource.swift \
                           Valcast/Features/DeepLinks/Model/CustomWindowSize+DeepLink.swift \
                           Valcast/Features/Settings/SettingsTab.swift \
                           Valcast/Features/Launcher/Model/CommandID.swift \
                           Valcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Valcast/Features/HotKeys/Model/HotKeyAction+EntryID.swift \
                           Valcast/Features/QuickActions/Model/QuickAction.swift \
                           Valcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Valcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/SystemActions/Model/SystemAction.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift \
                           Valcast/Features/ScriptCommands/Model/ScriptCommand.swift \
                           Valcast/Features/AppleShortcuts/Model/AppleShortcut.swift \
                           Valcast/Features/Snippets/Model/Snippet.swift \
                           Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Valcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Valcast/Features/WindowManagement/Model/RoomLayoutKind.swift \
                           Valcast/Features/WindowManagement/Model/RoomLayoutEngine.swift \
                           Valcast/Features/WindowManagement/Model/RoomGrid.swift \
                           Valcast/Features/WindowManagement/Model/RoomWindow.swift \
                           Valcast/Features/WindowManagement/Model/Room.swift \
                           Valcast/Features/WindowManagement/Model/CustomWindowSize.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/DesignSystem/IconTint.swift
run WindowRoomTests        Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Valcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutPlan.swift \
                           Valcast/Features/WindowManagement/Model/RoomLayoutKind.swift \
                           Valcast/Features/WindowManagement/Model/RoomLayoutEngine.swift \
                           Valcast/Features/WindowManagement/Model/RoomGrid.swift \
                           Valcast/Features/WindowManagement/Model/RoomWindow.swift \
                           Valcast/Features/WindowManagement/Model/Room.swift \
                           Valcast/Features/WindowManagement/Model/RoomWindowMatcher.swift \
                           Valcast/Features/WindowManagement/Model/RoomParking.swift \
                           Valcast/Features/WindowManagement/Model/RoomPlan.swift \
                           Valcast/Features/WindowManagement/Model/RoomArrangement.swift \
                           Valcast/Features/WindowManagement/Model/RoomStore.swift \
                           Valcast/Features/WindowManagement/Model/RoomMinimumSizeStore.swift \
                           Valcast/Features/WindowManagement/Model/RoomParkingLedger.swift \
                           Valcast/Platform/LocalizedResource.swift
run WindowFileTests        Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Valcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Valcast/Features/WindowManagement/Model/CustomWindowSize.swift \
                           Valcast/Features/WindowManagement/Model/Room.swift \
                           Valcast/Features/WindowManagement/Model/RoomWindow.swift \
                           Valcast/Features/WindowManagement/Model/RoomLayoutKind.swift \
                           Valcast/Features/WindowManagement/Model/RoomGrid.swift \
                           Valcast/Features/WindowManagement/Model/RoomLayoutEngine.swift \
                           Valcast/Features/WindowManagement/Model/WindowManagementFileFormat.swift \
                           Valcast/Features/Settings/Model/SettingsFileJSON.swift \
                           Valcast/Features/Settings/Model/SettingsFileIdentity.swift \
                           Valcast/Platform/LocalizedResource.swift
run CustomCommandTests     Valcast/Platform/PseudoTerminal.swift \
                           Valcast/Platform/ProcessExit.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift \
                           Valcast/Features/CustomCommands/Model/RaycastScriptImport.swift \
                           Valcast/Features/ScriptCommands/Model/*.swift \
                           Valcast/Features/CustomCommands/UI/CustomCommandEditorSession.swift \
                           Valcast/Features/CustomCommands/Service/ShellCommandRunner.swift
run CustomCommandListTests Valcast/Features/CustomCommands/Model/CustomCommand.swift \
                             Valcast/Features/CustomCommands/UI/CustomCommandListScreen.swift
run ScriptCommandTests     Valcast/Features/ScriptCommands/Model/*.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift
run UninstallCoordinatorTests Valcast/Features/Uninstall/Model/*.swift \
                           Valcast/Features/Uninstall/UI/UninstallCoordinator.swift
run UninstallTests         Valcast/Features/Uninstall/Model/UninstallTarget.swift \
                           Valcast/Features/Uninstall/Model/UninstallSearchRoot.swift \
                           Valcast/Features/Uninstall/Model/UninstallRules.swift \
                           Valcast/Features/Uninstall/Model/UninstallProtection.swift \
                           Valcast/Features/Uninstall/Model/UninstallPlan.swift
run AlfredImportTests      Valcast/Features/Backup/Model/AlfredImport.swift \
                           Valcast/Features/Snippets/Model/Snippet.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/Quicklinks/Model/RaycastQuicklinkImport.swift
run QuicklinkTests         Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkStore.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkArchive.swift \
                           Valcast/Features/Quicklinks/Model/RaycastQuicklinkImport.swift \
                           Valcast/Features/Quicklinks/UI/QuicklinkEditorSession.swift
run QuicklinkCoordinatorTests Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkStore.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkArchive.swift \
                           Valcast/Features/Quicklinks/UI/QuicklinkCoordinator.swift \
                           Valcast/Features/Quicklinks/UI/QuicklinkEditorSession.swift \
                           Valcast/Features/Quicklinks/UI/QuicklinkArgumentsAccessory.swift \
                           Valcast/Features/Snippets/Model/Snippet.swift \
                           Valcast/Features/Snippets/Model/SnippetTemplateEngine.swift \
                           Valcast/DesignSystem/IconTint.swift
run slow SnippetsTests     Valcast/Platform/NotificationToken.swift \
                           Valcast/Platform/HealthTicker.swift \
                           Valcast/Platform/AccessibilityText.swift \
                           Valcast/Features/Snippets/Model/*.swift \
                           Valcast/Features/Snippets/Service/*.swift $SYNC \
                           Valcast/Features/Snippets/UI/SnippetEditorSession.swift \
                           Valcast/Features/Snippets/UI/SnippetArgumentsState.swift \
                           Valcast/Features/TextInjection/Model/*.swift Valcast/Features/TextInjection/Service/*.swift
run NotesTests             Valcast/Platform/Signposts.swift \
                           $L/SearchRelevance.swift \
                           Valcast/Features/Notes/Model/*.swift \
                           Valcast/Features/Notes/Service/*.swift $SYNC
run NotesEditorTests       Valcast/Platform/Signposts.swift \
                           Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/Platform/NotificationToken.swift \
                           Valcast/Features/TextInjection/Service/InjectableTextView.swift \
                           Valcast/Features/Notes/Model/NoteDocument.swift \
                           Valcast/Features/Notes/Model/NoteTitle.swift \
                           Valcast/Features/Notes/Model/NoteMarkdown.swift \
                           Valcast/Features/Notes/Model/NoteMarkdownParser.swift \
                           Valcast/Features/Notes/Model/NoteInlineScanner.swift \
                           Valcast/Features/Notes/Model/NoteEditPlan.swift \
                           Valcast/Features/Notes/Model/NoteEditAction.swift \
                           Valcast/Features/Notes/Model/NoteFormatting.swift \
                           Valcast/Features/Notes/Model/NoteMarkdownEditing.swift \
                           Valcast/Features/Notes/Model/NoteRevealPolicy.swift \
                           Valcast/Features/Notes/UI/NoteMarkdownTypography.swift \
                           Valcast/Features/Notes/UI/NoteBlockDecoration.swift \
                           Valcast/Features/Notes/UI/NoteMarkdownStyler.swift \
                           Valcast/Features/Notes/UI/NoteMarkdownRenderer.swift \
                           Valcast/Features/Notes/UI/NoteCheckboxGeometry.swift \
                           Valcast/Features/Notes/UI/NoteBlockLayoutFragment.swift \
                           Valcast/Features/Notes/UI/NoteLayoutFragmentProvider.swift \
                           Valcast/Features/Notes/UI/NoteTextViewEditing.swift \
                           Valcast/Features/Notes/UI/NoteTextView.swift \
                           Valcast/Features/Notes/UI/NoteEditorView.swift \
                           Valcast/DesignSystem/IconTint.swift
run -O index NotesEditorPerformanceTests \
                           Valcast/Platform/Signposts.swift \
                           Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/Platform/NotificationToken.swift \
                           Valcast/Features/TextInjection/Service/InjectableTextView.swift \
                           Valcast/Features/Notes/Model/NoteDocument.swift \
                           Valcast/Features/Notes/Model/NoteTitle.swift \
                           Valcast/Features/Notes/Model/NoteMarkdown.swift \
                           Valcast/Features/Notes/Model/NoteMarkdownParser.swift \
                           Valcast/Features/Notes/Model/NoteInlineScanner.swift \
                           Valcast/Features/Notes/Model/NoteEditPlan.swift \
                           Valcast/Features/Notes/Model/NoteEditAction.swift \
                           Valcast/Features/Notes/Model/NoteFormatting.swift \
                           Valcast/Features/Notes/Model/NoteMarkdownEditing.swift \
                           Valcast/Features/Notes/Model/NoteRevealPolicy.swift \
                           Valcast/Features/Notes/UI/NoteMarkdownTypography.swift \
                           Valcast/Features/Notes/UI/NoteBlockDecoration.swift \
                           Valcast/Features/Notes/UI/NoteMarkdownStyler.swift \
                           Valcast/Features/Notes/UI/NoteMarkdownRenderer.swift \
                           Valcast/Features/Notes/UI/NoteCheckboxGeometry.swift \
                           Valcast/Features/Notes/UI/NoteBlockLayoutFragment.swift \
                           Valcast/Features/Notes/UI/NoteLayoutFragmentProvider.swift \
                           Valcast/Features/Notes/UI/NoteTextViewEditing.swift \
                           Valcast/Features/Notes/UI/NoteTextView.swift \
                           Valcast/Features/Notes/UI/NoteEditorView.swift \
                           Valcast/DesignSystem/IconTint.swift
run slow -O RaycastTests   Valcast/Features/Backup/Model/RaycastImportError.swift \
                           Valcast/Features/Backup/Service/RaycastDecoder.swift \
                           Valcast/Features/Backup/Service/Scrypt.swift \
                           Valcast/Platform/Compression/Zlib.swift \
                           Valcast/Features/Clipboard/Model/RaycastClipboardImport.swift \
                           Valcast/Features/Clipboard/Model/ClipboardStore.swift \
                           Valcast/Platform/Images/ImageDerivative.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFilter.swift \
                           Valcast/Features/Clipboard/Model/ClipboardFileKind.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorFormat.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift
run CloudSyncTests         Valcast/Features/CloudSync/Model/*.swift \
                           Valcast/Features/Settings/Model/SettingsFileKey.swift \
                           Valcast/DesignSystem/IconTint.swift
run SettingsBackupTests    Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/Backup/Model/SettingsBackupCoverage.swift
run HyperKeyEngineTests    Valcast/Features/HotKeys/Model/HyperKeyEngine.swift \
                           Valcast/Features/HotKeys/Model/PhysicalHyperKeyPress.swift \
                           Valcast/Features/HotKeys/Model/HyperKey.swift \
                           Valcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Valcast/Features/HotKeys/Model/ModifierKey.swift \
                           Valcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Valcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Valcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Valcast/Platform/ASCIIKeyboardLayout.swift
run HyperKeyTests          Valcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Valcast/Features/HotKeys/Model/HyperKeyConflictPolicy.swift \
                           Valcast/Features/HotKeys/Service/KeyboardRemapper.swift \
                           Valcast/Features/HotKeys/Service/RemapInstanceLock.swift \
                           Tests/HyperKeyFixtures.swift
run HotKeyDispatchTests    Valcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Valcast/Features/HotKeys/Model/ModifierKey.swift \
                           Valcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Valcast/Features/HotKeys/Model/HyperKey.swift \
                           Valcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Valcast/Features/HotKeys/Model/HotKeyAction.swift \
                           Valcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Valcast/Features/HotKeys/Service/HotKeyManager.swift \
                           Valcast/Platform/ASCIIKeyboardLayout.swift \
                           Tests/HotKeyDispatchFixtures.swift
run SettingsFileTests      Valcast/Features/Settings/Model/*.swift \
                           Valcast/Features/Settings/Service/SettingsFileMonitor.swift \
                           Valcast/Features/Settings/Service/SettingsFileRepository.swift \
                           Valcast/Platform/AppPaths.swift
run BackupArchiveTests     Valcast/Platform/AppPaths.swift \
                           Valcast/Features/Backup/Model/BackupArchive.swift \
                           Valcast/Features/Backup/Model/BackupBundle.swift \
                           Valcast/Features/Backup/Model/BackupCategory.swift \
                           Valcast/DesignSystem/IconTint.swift \
                           Valcast/Features/Backup/Model/BackupClipboardItem.swift \
                           Valcast/Features/Backup/Model/BackupManifest.swift \
                           Valcast/Features/Backup/Service/BackupStaging.swift \
                           Valcast/Features/Backup/Model/SettingsBackup.swift \
                           Valcast/Features/CustomCommands/Model/CustomCommand.swift \
                           Valcast/Features/Quicklinks/Model/Quicklink.swift \
                           Valcast/Features/Quicklinks/Model/QuicklinkDestination.swift \
                           Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Valcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutAnchor.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutDisplay.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayout.swift \
                           Valcast/Features/WindowManagement/Model/WindowLayoutGeometry.swift \
                           Valcast/Features/WindowManagement/Model/RoomLayoutKind.swift \
                           Valcast/Features/WindowManagement/Model/RoomLayoutEngine.swift \
                           Valcast/Features/WindowManagement/Model/RoomGrid.swift \
                           Valcast/Features/WindowManagement/Model/RoomWindow.swift \
                           Valcast/Features/WindowManagement/Model/Room.swift \
                           Valcast/Features/WindowManagement/Model/CustomWindowSize.swift \
                           Valcast/Features/HotKeys/Model/HotKeyBinding.swift \
                           Valcast/Features/HotKeys/Model/ModifierKey.swift \
                           Valcast/Features/HotKeys/Model/HyperKey.swift \
                           Valcast/Features/HotKeys/Model/HIDKeyMapping.swift \
                           Valcast/Features/HotKeys/Model/DoubleTapModifier.swift \
                           Valcast/Features/HotKeys/Service/KeyShortcut.swift \
                           Valcast/Platform/ASCIIKeyboardLayout.swift \
                           Valcast/Platform/LocalizedResource.swift
E=Valcast/Features/Extensions
run SymbolsTests           $E/Service/SymbolCatalog.swift
run ExtensionCleanupTests  $E/Service/ExtensionCleanup.swift \
                           $E/Service/ExtensionCatalog.swift \
                           Valcast/Platform/AppDisplayName.swift \
                           $E/Model/ExtensionManifest.swift \
                           $E/Model/ExtensionLaunchType.swift \
                           $E/Model/ExtensionRefreshPolicy.swift \
                           $E/Model/ExtensionRefreshState.swift
run ExtensionRefreshTests  $E/Model/ExtensionManifest.swift \
                           Valcast/Platform/AppDisplayName.swift \
                           $E/Model/ExtensionLaunchType.swift \
                           $E/Model/ExtensionRefreshPolicy.swift \
                           $E/Model/ExtensionRefreshState.swift
run ExtensionMetadataTests $E/Model/ExtensionCommandMetadata.swift \
                           $E/Model/ExtensionMenuBarSnapshot.swift \
                           $E/Service/ExtensionCommandMetadataStore.swift
run ExtensionVersionTests  $E/Model/ExtensionListing.swift \
                           $E/Service/ExtensionVersionStore.swift
run ExtensionStoreTests    $E/Model/ExtensionGitHubSource.swift \
                           $E/Model/ExtensionListing.swift \
                           $E/Model/ExtensionPackageManager.swift \
                           $E/Model/ExtensionStoreResponse.swift
run ExtensionFormTests     $E/Model/ExtensionFormMetrics.swift \
                           $E/Model/ExtensionFormField.swift \
                           $E/UI/ExtensionFormKey.swift \
                           $E/Model/ExtensionDateExpression.swift \
                           $E/UI/ExtensionListKey.swift \
                           Tests/ExtensionListKeyTests.swift
run ExtensionImageSizeTests $E/Model/ExtensionImageSize.swift
run ExtensionSignInTests   $E/Service/ExtensionSignInSession.swift
run ExtensionAccessoryTests $E/Model/RenderNode.swift \
                           $E/Model/ExtensionPickerItem.swift \
                           $E/Model/ExtensionSearchAccessory.swift \
                           $E/Service/ExtensionStorage.swift
run slow ExtensionTests    -parse-as-library \
                           Tests/ExtensionTests+MenuBar.swift \
                           Tests/ExtensionFetchTests.swift \
                           $E/Model/ExtensionLaunchError.swift \
                           $E/Model/ExtensionMenuBarSnapshot.swift \
                           $E/Service/ExtensionStorage.swift \
                           $E/Service/ExtensionMenuBarManager.swift \
                           $E/Model/ExtensionCommandMetadata.swift \
                           $E/Service/ExtensionCommandMetadataStore.swift \
                           $E/UI/ExtensionMenuBarController.swift \
                           $E/UI/ExtensionMenuBarImage.swift \
                           Valcast/Platform/Appearance.swift \
                           Valcast/Platform/AppDisplayName.swift \
                           Valcast/Platform/Images/IconCache.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           $E/Model/ExtensionBootConfig.swift \
                           $E/Model/ExtensionDeepLink.swift \
                           $E/Model/ExtensionLaunchType.swift \
                           $E/Model/ExtensionFormField.swift \
                           $E/Model/ExtensionGridLayout.swift \
                           $E/Model/ExtensionSearchState.swift \
                           $E/Model/ExtensionManifest.swift \
                           $E/Model/ExtensionRefreshPolicy.swift \
                           $E/Model/ExtensionRefreshState.swift \
                           $E/Model/RenderNode.swift \
                           $E/Model/ExtensionPickerItem.swift \
                           $E/Model/ExtensionSearchAccessory.swift \
                           $E/Service/ExtensionCatalog.swift \
                           $E/Service/ExtensionFetcher.swift \
                           Valcast/Platform/ProcessExit.swift \
                           $E/Service/ExtensionIconCache.swift \
                           $E/Service/ExtensionNodeShims.swift \
                           $E/Service/ExtensionRuntime.swift \
                           $E/Service/ExtensionNameResolver.swift \
                           $E/Service/ExtensionWebSocketBridge.swift \
                           $E/UI/ExtensionAnimatedImage.swift \
                           $E/UI/ExtensionImage.swift \
                           $E/UI/ExtensionScreen.swift \
                           $L/SearchRelevance.swift \
                           Valcast/Platform/Compression/Zlib.swift \
                           Valcast/Features/Clipboard/Model/ColorValue.swift \
                           Valcast/Features/Clipboard/Model/ColorSpaces.swift \
                           Valcast/DesignSystem/IconTint.swift
run SettingsHistoryTests   Valcast/Features/Settings/SettingsTab.swift \
                           Valcast/Features/Settings/SettingsHistory.swift \
                           Valcast/Features/Settings/SettingsAnchor.swift \
                           Valcast/Features/Settings/SettingsNavigationState.swift \
                           Valcast/Features/Settings/SettingsSearchCatalog.swift \
                           $L/SearchRelevance.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/DesignSystem/IconTint.swift
run UpdatesTests           Valcast/Features/Updates/Model/*.swift \
                           Valcast/Features/Updates/Service/BundleSignature.swift \
                           Valcast/Features/Updates/Service/UpdateSignature.swift
run UpdateCheckTests       Valcast/Features/Updates/Model/*.swift \
                           Valcast/Features/Updates/Service/UpdateCheckStore.swift \
                           Valcast/Platform/AppPaths.swift
run SupportTests           Valcast/Features/Support/Model/*.swift
run AIProviderTests        Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/AI/Model/*.swift \
                           Valcast/Features/AI/Settings/AISettingsStore.swift \
                           Valcast/Features/AI/Service/CodexAppServerClient.swift \
                           Valcast/Features/AI/Service/InstalledAIProbe.swift \
                           Valcast/Platform/ExecutableLocator.swift Valcast/Platform/ProcessExit.swift
run PlanUsageTests         Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/AI/Model/*.swift \
                           Valcast/Features/AI/Service/PlanUsageMonitor.swift \
                           Valcast/Platform/NotificationToken.swift
run OpenCodeMCPTests       Valcast/Features/AI/Model/*.swift \
                           Valcast/Platform/ExecutableLocator.swift Valcast/Platform/ProcessExit.swift \
                           Valcast/Features/AI/Service/AIProvider.swift \
                           Valcast/Features/AI/Service/AIToolLoopProvider.swift \
                           Valcast/Features/AI/Service/InstalledCLIProvider.swift \
                           Valcast/Features/AI/Service/OpenCodeMCPBridge.swift
run AIChatTests            Valcast/Features/AI/Model/AIRequest.swift \
                           Valcast/Features/AI/Model/AIConnection.swift \
                           Valcast/Features/AI/Model/AIConversationOpenPolicy.swift \
                           Valcast/Features/AI/Model/AppleIntelligence.swift \
                           Valcast/Features/AI/Model/AIAttachmentPolicy.swift \
                           Valcast/Features/AI/Model/AIRetention.swift \
                           Valcast/Features/AI/Model/AITool.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/AI/Model/ChatMessage.swift \
                           Valcast/Features/AI/Model/ChatSession.swift \
                           Valcast/Features/AI/Model/ChatPreset.swift \
                           Valcast/Features/AI/Model/ChatChoices.swift \
                           Valcast/Features/AI/Model/ChatReferences.swift \
                           Valcast/Features/AI/Model/ChatTitle.swift \
                           Valcast/Features/AI/Model/ChatFind.swift \
                           Valcast/Features/AI/Model/ChatCitations.swift \
                           Valcast/Features/AI/Model/ChatToolScope.swift \
                           Valcast/Features/AI/Model/MarkdownBlock.swift \
                           Valcast/Features/AI/Model/MarkdownMath.swift \
                           Valcast/Features/AI/Model/MathFormula.swift \
                           Valcast/Features/AI/Model/MathNode.swift \
                           Valcast/Features/AI/Model/MathSymbolCatalog.swift \
                           Valcast/Features/AI/Service/AIProvider.swift \
                           Valcast/Features/AI/Service/ChatHistoryStore.swift \
                           Valcast/Features/AI/Model/ChatSyncPayload.swift \
                           Valcast/Features/AI/Service/AIToolLoopProvider.swift \
                           Valcast/Features/AI/UI/AIChatState.swift \
                           Valcast/Features/AI/UI/AIChatSurfacesState.swift \
                           Valcast/Features/AI/UI/ChatFindState.swift
run AIResponsesTests       Valcast/Features/AI/Model/AIConnection.swift \
                           Valcast/Features/AI/Model/AppleIntelligence.swift \
                           Valcast/Features/AI/Model/AIModelDiscovery.swift \
                           Valcast/Features/AI/Model/AIRequest.swift \
                           Valcast/Features/AI/Model/AIRequestBody.swift \
                           Valcast/Features/AI/Model/AIStreamDecoder.swift \
                           Valcast/Features/AI/Model/AIResponsesDecoder.swift \
                           Valcast/Features/AI/Model/ChatReferences.swift \
                           Valcast/Features/AI/Model/AIThinkTagDecoder.swift \
                           Valcast/Features/AI/Model/AIProviderFailure.swift \
                           Valcast/Features/AI/Model/AITool.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/AI/Service/AIProvider.swift \
                           Valcast/Features/AI/Service/AIToolLoopProvider.swift
run ChatMarkdownTests      Valcast/Platform/Appearance.swift \
                           Valcast/DesignSystem/Theme.swift \
                           Valcast/Platform/Images/SystemIconTheme.swift \
                           Valcast/DesignSystem/InterfaceMetrics.swift \
                           Valcast/Features/Settings/InterfaceSize.swift \
                           Valcast/Features/AI/Model/AIRequest.swift \
                           Valcast/Features/AI/Model/AITool.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/AI/Model/ChatMessage.swift \
                           Valcast/Features/AI/Model/ChatChoices.swift \
                           Valcast/Features/AI/Model/ChatReferences.swift \
                           Valcast/Features/AI/Model/ChatCitations.swift \
                           Valcast/Features/AI/Model/ChatFind.swift \
                           Valcast/Features/AI/Model/MarkdownBlock.swift \
                           Valcast/Features/AI/Model/MarkdownMath.swift \
                           Valcast/Features/AI/Model/MathFormula.swift \
                           Valcast/Features/AI/Model/MathNode.swift \
                           Valcast/Features/AI/Model/MathSymbolCatalog.swift \
                           Valcast/Features/AI/Model/SyntaxGrammar.swift \
                           Valcast/Features/AI/Model/SyntaxHighlighter.swift \
                           Valcast/Features/AI/Model/SyntaxStructuredLexers.swift \
                           Valcast/Features/AI/UI/ChatTextHighlight.swift \
                           Valcast/Features/AI/UI/ChatMarkdownRenderer.swift \
                           Valcast/Features/AI/UI/MathAttachmentCell.swift \
                           Valcast/Features/AI/UI/MathBox.swift \
                           Valcast/Features/AI/UI/MathFont.swift \
                           Valcast/Features/AI/UI/MathLayoutEngine.swift \
                           Valcast/DesignSystem/IconTint.swift
run SyntaxHighlightTests   Valcast/Features/AI/Model/SyntaxGrammar.swift \
                           Valcast/Features/AI/Model/SyntaxHighlighter.swift \
                           Valcast/Features/AI/Model/SyntaxStructuredLexers.swift
run MCPTests               Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/AI/Model/AIConnection.swift \
                           Valcast/Features/AI/Model/AppleIntelligence.swift \
                           Valcast/Features/AI/Model/AITool.swift \
                           Valcast/Features/AI/Model/AIToolServer.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/MCP/Model/*.swift \
                           Valcast/Features/MCP/Settings/MCPSettingsStore.swift
run AgentMCPTests          Valcast/App/ProcessRole.swift \
                           Valcast/Platform/AppPaths.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/Settings/Model/SettingsFileJSON.swift \
                           Valcast/Features/AgentMCP/Model/*.swift \
                           Valcast/Features/AgentMCP/Service/AgentMCPSocketServer.swift
run AgentCTLTests          Valcast/App/ProcessRole.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/Settings/Model/SettingsFileJSON.swift \
                           Valcast/Features/AgentMCP/Model/*.swift
run AIAgentsTests          Valcast/App/ProcessRole.swift \
                           Valcast/Platform/AppPaths.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/Settings/Model/SettingsFileJSON.swift \
                           Valcast/Features/AgentMCP/Model/*.swift \
                           Valcast/Features/AgentMCP/Service/AgentMCPSocketServer.swift \
                           Valcast/Features/AgentMCP/Service/AgentMCPBridge.swift \
                           Valcast/Features/AIAgents/Model/*.swift
run -O TextDiffTests       Valcast/Features/QuickActions/Model/TextDiffEngine.swift
run index TextDiffPerformanceTests Valcast/Features/QuickActions/Model/TextDiffEngine.swift
run QuickActionTests       Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/AI/Model/AIConnection.swift \
                           Valcast/Features/AI/Model/AppleIntelligence.swift \
                           Valcast/Features/AI/Model/ChatGPTSubscription.swift \
                           Valcast/Features/AI/Model/InstalledAI.swift \
                           Valcast/Features/QuickActions/Model/BuiltInQuickAction.swift \
                           Valcast/Features/QuickActions/Model/CustomQuickAction.swift \
                           Valcast/Features/QuickActions/Model/CustomQuickActionStore.swift \
                           Valcast/Features/QuickActions/Model/QuickAction.swift \
                           Valcast/Features/QuickActions/Model/QuickActionFailure.swift \
                           Valcast/Features/QuickActions/Model/QuickActionPrompt.swift \
                           Valcast/Features/QuickActions/Model/QuickActionSettings.swift \
                           Valcast/Features/QuickActions/Settings/QuickActionSettingsStore.swift \
                           Valcast/Features/Snippets/Model/Snippet.swift \
                           Valcast/Features/Snippets/Model/SnippetTemplateEngine.swift \
                           Valcast/Platform/LocalizedResource.swift
run AppleIntelligenceTests Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/AI/Model/*.swift \
                           Valcast/Features/AI/Service/AIProvider.swift \
                           Valcast/Features/AI/Service/AppleIntelligenceProvider.swift
run MCPOAuthTests          Valcast/Platform/ExecutableLocator.swift \
                           Valcast/Platform/ProcessExit.swift \
                           Valcast/Platform/KeychainSecretStore.swift \
                           Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/AI/Model/AIConnection.swift \
                           Valcast/Features/AI/Model/AppleIntelligence.swift \
                           Valcast/Features/AI/Model/AITool.swift \
                           Valcast/Features/AI/Model/AIToolServer.swift \
                           Valcast/Features/AI/Model/AIStreamDecoder.swift \
                           Valcast/Features/AI/Model/AIResponsesDecoder.swift \
                           Valcast/Features/AI/Model/ChatReferences.swift \
                           Valcast/Features/AI/Model/AIProviderFailure.swift \
                           Valcast/Features/AI/Model/AIThinkTagDecoder.swift \
                           Valcast/Features/AI/Model/AIRequest.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/MCP/Model/*.swift \
                           Valcast/Features/MCP/Service/*.swift $SYNC
run slow MCPStdioTests     Valcast/Platform/ExecutableLocator.swift \
                           Valcast/Platform/ProcessExit.swift \
                           Valcast/Platform/KeychainSecretStore.swift \
                           Valcast/Features/Settings/AppSettingsKey.swift \
                           Valcast/Features/AI/Model/AIConnection.swift \
                           Valcast/Features/AI/Model/AppleIntelligence.swift \
                           Valcast/Features/AI/Model/AITool.swift \
                           Valcast/Features/AI/Model/AIToolServer.swift \
                           Valcast/Features/AI/Model/AIStreamDecoder.swift \
                           Valcast/Features/AI/Model/AIResponsesDecoder.swift \
                           Valcast/Features/AI/Model/ChatReferences.swift \
                           Valcast/Features/AI/Model/AIProviderFailure.swift \
                           Valcast/Features/AI/Model/AIThinkTagDecoder.swift \
                           Valcast/Features/AI/Model/AIRequest.swift \
                           Valcast/Features/AI/Model/JSONValue.swift \
                           Valcast/Features/MCP/Model/*.swift \
                           Valcast/Features/MCP/Service/*.swift $SYNC
run TimerTests             Valcast/Features/Timers/Model/*.swift \
                           Valcast/Features/KeepAwake/Model/*.swift
run KeepAwakeTests         Valcast/Features/KeepAwake/Model/*.swift \
                           Valcast/Features/Timers/Model/TimerRequest.swift
run ProcessTests           Valcast/Features/Processes/Model/*.swift
run TranslateTests         Valcast/Features/Translate/Model/*.swift
run WeatherTests           Valcast/Features/Weather/Model/*.swift
run PowerUtilitiesTests    Valcast/Features/Processes/Model/*.swift \
                           Valcast/Features/DevCleaner/Model/*.swift \
                           Valcast/Features/MenuSearch/Model/MenuTreeNode.swift \
                           Valcast/Features/MenuSearch/Model/MenuSearchShortcut.swift \
                           Valcast/Features/CheatSheet/Model/*.swift \
                           Valcast/Features/SystemStats/Model/SystemStatsBatteryMath.swift \
                           Valcast/Features/Battery/Model/*.swift \
                           Valcast/Features/AutoOptimize/Model/*.swift \
                           Valcast/Features/SelectionBar/Model/*.swift \
                           Valcast/Features/WindowDimmer/Model/*.swift \
                           Valcast/Features/Volumes/Model/*.swift \
                           Valcast/Features/Displays/Model/*.swift
run ContactsTests          Valcast/Features/Contacts/Model/*.swift
run NotchTests             Valcast/Features/Notch/Model/*.swift
run NotchMediaTests        Valcast/Features/Notch/Model/*.swift
run NotchSystemTests       Valcast/Features/Notch/Model/*.swift
run MenuBarTests           $L/SearchRelevance.swift \
                           Valcast/Features/MenuBar/Model/*.swift
run ShelfTests             Valcast/Features/Shelf/Model/*.swift
run FolderRulesTests       Valcast/Features/FolderRules/Model/*.swift
run MouseScrollTests       Valcast/Features/MouseScroll/Model/*.swift
run DiskUsageTests         Valcast/Features/DiskUsage/Model/*.swift Valcast/Features/DiskUsage/Service/DiskBulkScanner.swift
run BluetoothTests         $L/SearchRelevance.swift Valcast/Features/Bluetooth/Model/*.swift
run SystemStatsTests       Valcast/Features/SystemStats/Model/*.swift
run AudioTests             $L/SearchRelevance.swift \
                           Valcast/Features/Audio/Model/*.swift
run KeystrokeOverlayTests  Valcast/Features/KeystrokeOverlay/Model/*.swift
run IdleAppsTests          Valcast/Features/IdleApps/Model/*.swift
run DefaultAppsTests       Valcast/Features/DefaultApps/Model/*.swift
run KeyboardCleanTests     Valcast/Features/KeyboardClean/Model/*.swift
run WindowGesturesTests    Valcast/Features/WindowManagement/Model/WindowCommand.swift \
                           Valcast/Features/WindowManagement/Model/WindowCycle.swift \
                           Valcast/Features/WindowManagement/Model/WindowPlacementEngine.swift \
                           Valcast/Platform/LocalizedResource.swift \
                           Valcast/Features/WindowGestures/Model/*.swift
run ScratchpadCalcTests    Valcast/Features/ScratchpadCalc/Model/*.swift
run FilePreviewTests       Valcast/Features/Preview/Model/*.swift
run ToolboxTests           Valcast/Features/Toolbox/Model/*.swift
run OnePasswordTests       Valcast/Features/OnePassword/Model/*.swift

if [ "$emit_db" -eq 1 ]; then
    printf ']\n' >> "$DB"
    [ -f .compile ] || echo '[]' > .compile
    node -e '
const fs = require("node:fs");
const [comp, db] = process.argv.slice(1);
const existing = JSON.parse(fs.readFileSync(comp, "utf8"));
const harnesses = JSON.parse(fs.readFileSync(db, "utf8"));
const kept = existing.filter((e) => !(e.files || []).some((f) => f.includes("/Tests/")));
fs.writeFileSync(comp, JSON.stringify([...kept, ...harnesses], null, 1));
console.log(harnesses.length + " harness entries indexed into .compile");
' .compile "$DB"
    exit 0
fi

if [ "$ran" -eq 0 ]; then
    echo "No harness named '$only'." >&2
    exit 2
fi

# `sort -s` is stable, so the slow harnesses lead and everything else keeps its declaration order.
JOBS="${VALCAST_TEST_JOBS:-4}"
export VALCAST_TEST_TIMEOUT="${VALCAST_TEST_TIMEOUT:-300}"
started=$SECONDS

# Numbers each result, and names what is still running whenever the output goes quiet.
report() {
    local finished=0 line asked running file
    while :; do
        asked=$SECONDS
        if IFS= read -r -t 15 line; then
            case "$line" in
                "dispatch "*)
                    [ "$finished" -eq "$ran" ] || return 1
                    return "${line#dispatch }";;
            esac
            finished=$((finished + 1))
            printf '[%*d/%d] %s\n' "${#ran}" "$finished" "$ran" "$line"
            continue
        fi
        # Bash 3.2 returns the same status for a timeout and EOF; only EOF comes back at once.
        if [ $((SECONDS - asked)) -lt 10 ]; then return 1; fi
        running=""
        for file in "$BIN"/*.running; do
            [ -e "$file" ] && running="$running $(basename "$file" .running)"
        done
        printf '        \033[2mstill running after %ds:%s\033[0m\n' $((SECONDS - started)) "$running"
    done
}

dispatch() {
    [ -s "$1" ] || return 0
    sort -s -k1,1n "$1" | cut -d' ' -f2- | xargs -P "$2" -L1 "$SELF" --exec
}

# Without this the suite reports "all passed" whenever dispatch itself dies and no harness ran.
if ! {
    dispatch "$QUEUE" "$JOBS"
    echo "dispatch $?"
} | report; then
    echo "harness dispatch failed; no result below can be trusted" >&2
    exit 1
fi
elapsed=$((SECONDS - started))

# A compiler diagnostic is far longer than PIPE_BUF, so the workers log it and it is replayed here.
while read -r _ name _; do
    if [ -f "$BIN/$name.failed" ]; then failed+=("$name"); fi
done < "$QUEUE"

if [ ${#failed[@]} -gt 0 ]; then
    for name in "${failed[@]}"; do
        printf '\n\033[31m--- %s ---\033[0m\n' "$name"
        cat "$BIN/$name.log"
    done
    printf '\n\033[31mFAILED\033[0m  %d of %d harness(es) failed in %ds: %s\n' \
        "${#failed[@]}" "$ran" "$elapsed" "${failed[*]}" >&2
    exit 1
fi
printf '\n\033[32mPASSED\033[0m  All %d harness(es) passed in %ds.\n' "$ran" "$elapsed"
