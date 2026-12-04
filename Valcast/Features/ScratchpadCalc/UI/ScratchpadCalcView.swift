import AppKit
import SwiftUI

struct ScratchpadCalcView: View {
    @Environment(ScratchpadCalcCoordinator.self) private var coordinator
    @Environment(\.colorScheme) private var colorScheme

    let compact: Bool

    @State private var renamingSheetID: UUID?
    @State private var renameDraft = ""
    @State private var hoveredSheetID: UUID?
    @State private var copiedTotal = false
    @State private var copiedAll = false
    @State private var isTitleHovered = false
    @State private var isTotalHovered = false
    @State private var isGearHovered = false

    private var mutedChrome: Color {
        colorScheme == .dark ? Color.white.opacity(0.38) : Color.black.opacity(0.42)
    }

    private var activeChrome: Color {
        colorScheme == .dark ? Color.white.opacity(0.84) : Color.black.opacity(0.82)
    }

    private var numiGreen: Color {
        colorScheme == .dark
            ? Color(red: 0.635, green: 0.839, blue: 0.369)
            : Color(red: 0.169, green: 0.541, blue: 0.243)
    }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 0) {
                headerBar
                ScratchpadCalcEditorView(
                    text: coordinator.store.activeContent,
                    epoch: coordinator.store.editorEpoch,
                    fontSize: coordinator.fontSize,
                    compact: compact,
                    result: coordinator.sheetResult,
                    copiedLineIndex: coordinator.copiedLineIndex,
                    onTextChange: coordinator.updateActiveContent,
                    onCopyLine: coordinator.copyResult
                )
                footerBar
            }

            if coordinator.isSidebarVisible {
                Color.clear
                    .contentShape(Rectangle())
                    .onTapGesture {
                        coordinator.isSidebarVisible = false
                        renamingSheetID = nil
                    }

                sheetsDropdown
                    .padding(.top, (compact ? 34 : 38) + 4)
                    .padding(.trailing, compact ? 10 : 14)
                    .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .topTrailing)))
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !compact {
                Color(nsColor: ScratchpadCalcPanel.numiCanvasNSColor)
            }
        }
        .ignoresSafeArea(.all, edges: compact ? [] : .all)
    }

    private var headerBar: some View {
        ZStack {
            if !compact {
                ScratchpadWindowDragView()
            }

            sheetSwitcherMenu

            HStack(spacing: 2) {
                Spacer()

                if compact {
                    Button {
                        coordinator.showWindow()
                    } label: {
                        Image(systemName: "arrow.up.left.and.arrow.down.right")
                            .font(.system(size: 12, weight: .regular))
                            .frame(width: 26, height: 26)
                    }
                    .buttonStyle(NumiGhostIconButtonStyle(muted: mutedChrome, active: activeChrome))
                    .help("Open in Window")
                    .accessibilityLabel("Open in Window")
                }

                Button {
                    coordinator.createNewSheet(openWindow: false)
                } label: {
                    Image(systemName: "plus")
                        .font(.system(size: 15, weight: .light))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(NumiGhostIconButtonStyle(muted: mutedChrome, active: activeChrome))
                .help("New Sheet (⌘N)")
                .accessibilityLabel("New Sheet")

                Button {
                    coordinator.toggleSidebar()
                } label: {
                    Image(systemName: "line.3.horizontal")
                        .font(.system(size: 14, weight: .light))
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(
                    NumiGhostIconButtonStyle(
                        muted: coordinator.isSidebarVisible ? activeChrome : mutedChrome,
                        active: activeChrome
                    )
                )
                .help("Sheets (⌘\\)")
                .accessibilityLabel("Sheets")
            }
            .padding(.trailing, compact ? 10 : 14)
        }
        .frame(height: compact ? 34 : 38)
    }

    private var sheetSwitcherMenu: some View {
        Menu {
            ForEach(Array(coordinator.store.sheets.enumerated()), id: \.element.id) { index, sheet in
                Button {
                    coordinator.selectSheet(id: sheet.id)
                } label: {
                    HStack {
                        if sheet.id == coordinator.store.activeSheetID {
                            Image(systemName: "checkmark")
                        }
                        Text(sheet.title)
                        if index < 9 {
                            Text(verbatim: "⌘\(index + 1)")
                        }
                    }
                }
            }
            Divider()
            Button("New Sheet") {
                coordinator.createNewSheet(openWindow: false)
            }
        } label: {
            Text(coordinator.store.activeTitle)
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(isTitleHovered ? activeChrome : mutedChrome)
                .lineLimit(1)
                .padding(.horizontal, 10)
                .padding(.vertical, 4)
                .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
        .onHover { isTitleHovered = $0 }
    }

    private var sheetsDropdown: some View {
        @Bindable var bindable = coordinator
        let surface = colorScheme == .dark
            ? Color(red: 0.133, green: 0.137, blue: 0.153)
            : Color(red: 0.99, green: 0.99, blue: 1.0)
        let border = colorScheme == .dark ? Color.white.opacity(0.10) : Color.black.opacity(0.10)
        return VStack(spacing: 0) {
            HStack(spacing: 6) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11.5))
                    .foregroundStyle(mutedChrome)
                TextField("Search", text: $bindable.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5))
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 7)
            .background(Theme.Colors.textPrimary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .padding(10)

            let sheets = coordinator.store.filteredSheets(matching: coordinator.searchQuery)
            let listHeight = min(CGFloat(max(sheets.count, 1)) * 44 + 10, 260)
            ScrollView {
                LazyVStack(spacing: 2) {
                    ForEach(Array(sheets.enumerated()), id: \.element.id) { index, sheet in
                        sheetRow(sheet: sheet, shortcutIndex: index)
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 10)
            }
            .frame(height: listHeight)
        }
        .frame(width: 224)
        .background(surface)
        .clipShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
        .overlay(
            RoundedRectangle(cornerRadius: 10, style: .continuous)
                .strokeBorder(border, lineWidth: 1)
        )
        .shadow(color: .black.opacity(colorScheme == .dark ? 0.45 : 0.14), radius: 18, y: 8)
    }

    @ViewBuilder
    private func sheetRow(sheet: ScratchpadSheet, shortcutIndex: Int) -> some View {
        let isSelected = sheet.id == coordinator.store.activeSheetID
        Group {
            if renamingSheetID == sheet.id {
                TextField("Sheet name", text: $renameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .background(Theme.Colors.textPrimary.opacity(0.08))
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .onSubmit {
                        coordinator.renameSheet(id: sheet.id, to: renameDraft)
                        renamingSheetID = nil
                    }
                    .onExitCommand {
                        renamingSheetID = nil
                    }
            } else {
                Button {
                    coordinator.selectSheet(id: sheet.id)
                    coordinator.isSidebarVisible = false
                } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sheet.title)
                                .font(.system(size: 12.5, weight: isSelected ? .semibold : .regular))
                                .foregroundStyle(Theme.Colors.textPrimary)
                                .lineLimit(1)
                            if !sheet.previewLine.isEmpty {
                                Text(sheet.previewLine)
                                    .font(.system(size: 11, design: .monospaced))
                                    .foregroundStyle(Theme.Colors.textTertiary)
                                    .lineLimit(1)
                            }
                        }
                        Spacer(minLength: 2)
                        if shortcutIndex < 9 {
                            Text(verbatim: "⌘\(shortcutIndex + 1)")
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(Theme.Colors.textTertiary)
                        }
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 6)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(
                        isSelected
                            ? Theme.Colors.textPrimary.opacity(0.10)
                            : (hoveredSheetID == sheet.id ? Theme.Colors.rowHover : Color.clear)
                    )
                    .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                    .contentShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
                }
                .buttonStyle(.plain)
                .onHover { inside in
                    if inside {
                        hoveredSheetID = sheet.id
                    } else if hoveredSheetID == sheet.id {
                        hoveredSheetID = nil
                    }
                }
                .contextMenu {
                    Button("Rename") {
                        renameDraft = sheet.title
                        renamingSheetID = sheet.id
                    }
                    Button("Duplicate") {
                        coordinator.duplicateSheet(id: sheet.id)
                    }
                    Divider()
                    Button("Delete", role: .destructive) {
                        coordinator.deleteSheet(id: sheet.id)
                    }
                }
            }
        }
    }

    private var computedSheetTotal: String? {
        let config = coordinator.activeConfig
        guard let total = ScratchpadSheetEngine.sheetTotal(
            text: coordinator.store.activeContent,
            result: coordinator.sheetResult,
            config: config
        ) else { return nil }
        return ScratchpadFormatter.format(total, config: config)
    }

    private var footerBar: some View {
        ZStack {
            if let sheetTotal = computedSheetTotal {
                Button {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(sheetTotal, forType: .string)
                    copiedTotal = true
                    Task {
                        try? await Task.sleep(for: .milliseconds(900))
                        copiedTotal = false
                    }
                } label: {
                    Text(
                        copiedTotal
                            ? String(localized: "Copied")
                            : String(localized: "Total: \(sheetTotal)")
                    )
                    .font(.system(size: 13, weight: .regular).monospacedDigit())
                    .foregroundStyle(
                        copiedTotal ? numiGreen : (isTotalHovered ? activeChrome : mutedChrome)
                    )
                    .padding(.horizontal, 8)
                    .padding(.vertical, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .onHover { isTotalHovered = $0 }
                .help("Click to copy sheet total")
            }

            HStack {
                settingsMenu

                Spacer()

                Button {
                    coordinator.copyAllWithResults()
                    copiedAll = true
                    Task {
                        try? await Task.sleep(for: .milliseconds(900))
                        copiedAll = false
                    }
                } label: {
                    Image(systemName: copiedAll ? "checkmark" : "arrow.right")
                        .font(.system(size: 13.5, weight: .regular))
                        .foregroundStyle(copiedAll ? numiGreen : mutedChrome)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(
                    NumiGhostIconButtonStyle(
                        muted: copiedAll ? numiGreen : mutedChrome,
                        active: copiedAll ? numiGreen : activeChrome
                    )
                )
                .help("Copy All with Results (⌘⇧C)")
                .accessibilityLabel("Copy All with Results")
            }
            .padding(.horizontal, compact ? 10 : 14)
        }
        .frame(height: compact ? 32 : 36)
    }

    private var settingsMenu: some View {
        Menu {
            if !compact {
                Button {
                    coordinator.toggleFloatOnTop()
                } label: {
                    HStack {
                        if coordinator.isFloatingOnTop {
                            Image(systemName: "checkmark")
                        }
                        Text("Float Window on Top")
                    }
                }
                Divider()
            }

            Button {
                coordinator.refreshCurrencyRates()
            } label: {
                Text(
                    coordinator.isRefreshingRates
                        ? String(localized: "Updating rates…")
                        : (coordinator.hasLiveRates
                            ? String(localized: "Refresh Currency Rates (Live)")
                            : String(localized: "Refresh Currency Rates (Offline)"))
                )
            }
            .disabled(coordinator.isRefreshingRates)

            Divider()

            Button("Copy All with Results") {
                coordinator.copyAllWithResults()
            }
            Button("Export as Markdown…") {
                coordinator.exportSheet(asMarkdown: true)
            }
            Button("Export as Plain Text…") {
                coordinator.exportSheet(asMarkdown: false)
            }

            if let active = coordinator.store.activeSheet {
                Divider()
                Button("Rename Sheet") {
                    renameDraft = active.title
                    renamingSheetID = active.id
                    coordinator.isSidebarVisible = true
                }
                Button("Duplicate Sheet") {
                    coordinator.duplicateSheet(id: active.id)
                }
                Button("Clear Sheet") {
                    coordinator.updateActiveContent("")
                }
                Button("Delete Sheet", role: .destructive) {
                    coordinator.deleteSheet(id: active.id)
                }
            }

            Divider()

            Button("Settings…") {
                coordinator.openSettings()
            }
        } label: {
            Image(systemName: "gearshape")
                .font(.system(size: 13.5, weight: .regular))
                .frame(width: 26, height: 26)
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: 26)
        .opacity(isGearHovered ? 0.84 : 0.38)
        .onHover { isGearHovered = $0 }
        .help("Sheet & Calculator Options")
        .accessibilityLabel("Sheet & Calculator Options")
    }
}

/// Transparent hit target inside the header so dragging moves the floating panel natively.
private struct ScratchpadWindowDragView: NSViewRepresentable {
    func makeNSView(context: Context) -> DragNSView { DragNSView() }
    func updateNSView(_ nsView: DragNSView, context: Context) {}

    final class DragNSView: NSView {
        override var mouseDownCanMoveWindow: Bool { true }
        override func mouseDown(with event: NSEvent) {
            window?.performDrag(with: event)
        }
    }
}

private struct NumiGhostIconButtonStyle: ButtonStyle {
    let muted: Color
    let active: Color

    func makeBody(configuration: Configuration) -> some View {
        NumiGhostIconButton(configuration: configuration, muted: muted, active: active)
    }
}

private struct NumiGhostIconButton: View {
    let configuration: ButtonStyle.Configuration
    let muted: Color
    let active: Color
    @State private var hovered = false

    var body: some View {
        configuration.label
            .foregroundStyle(hovered || configuration.isPressed ? active : muted)
            .opacity(configuration.isPressed ? 0.65 : 1)
            .contentShape(Rectangle())
            .onHover { hovered = $0 }
    }
}
