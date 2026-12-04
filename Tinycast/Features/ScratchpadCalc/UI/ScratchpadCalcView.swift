import AppKit
import SwiftUI

struct ScratchpadCalcView: View {
    @Environment(ScratchpadCalcCoordinator.self) private var coordinator

    let compact: Bool

    @State private var renamingSheetID: UUID?
    @State private var renameDraft = ""
    @State private var isRatesHovered = false
    @State private var copiedTotal = false
    @State private var hoveredSheetID: UUID?
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        VStack(spacing: 0) {
            headerBar
            Divider().opacity(0.35)
            HStack(spacing: 0) {
                if !compact && coordinator.isSidebarVisible {
                    sidebar
                    Divider().opacity(0.35)
                }
                ScratchpadCalcEditorView(
                    text: coordinator.store.activeContent,
                    epoch: coordinator.store.editorEpoch,
                    fontSize: coordinator.fontSize,
                    result: coordinator.sheetResult,
                    copiedLineIndex: coordinator.copiedLineIndex,
                    onTextChange: coordinator.updateActiveContent,
                    onCopyLine: coordinator.copyResult
                )
            }
            Divider().opacity(0.35)
            footerBar
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background {
            if !compact {
                ZStack {
                    GlassEffectView()
                    Theme.Colors.panelScrim
                }
            }
        }
        .clipShape(
            RoundedRectangle(
                cornerRadius: compact ? 0 : Theme.Radius.panel,
                style: .continuous
            )
        )
        .ignoresSafeArea(.all, edges: compact ? [] : .all)
    }

    private var headerBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            if !compact {
                Color.clear.frame(width: 28, height: 1)
                Button {
                    withAnimation(Motion.isEnabled && !reduceMotion ? .easeOut(duration: 0.16) : nil) {
                        coordinator.toggleSidebar()
                    }
                } label: {
                    Image(systemName: "sidebar.left")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(
                            coordinator.isSidebarVisible
                                ? Color.accentColor : Theme.Colors.textSecondary
                        )
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(ScratchpadChromeButtonStyle())
                .help("Toggle Sheets Sidebar (⌘\\)")
                .accessibilityLabel("Toggle Sheets Sidebar")
            }

            sheetSwitcherMenu

            Spacer(minLength: 4)
                .overlay {
                    if !compact {
                        ScratchpadWindowDragView()
                    }
                }

            Button {
                coordinator.createNewSheet(openWindow: false)
            } label: {
                Image(systemName: "plus")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .buttonStyle(ScratchpadChromeButtonStyle())
            .help("New Sheet (⌘N)")
            .accessibilityLabel("New Sheet")

            if compact {
                Button {
                    coordinator.showWindow()
                } label: {
                    Image(systemName: "macwindow")
                        .font(.system(size: 13, weight: .medium))
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(ScratchpadChromeButtonStyle())
                .help("Open in Window")
                .accessibilityLabel("Open in Window")
            } else {
                Button {
                    coordinator.toggleFloatOnTop()
                } label: {
                    Image(systemName: coordinator.isFloatingOnTop ? "pin.fill" : "pin")
                        .font(.system(size: 12, weight: .medium))
                        .foregroundStyle(
                            coordinator.isFloatingOnTop
                                ? Color.accentColor : Theme.Colors.textSecondary
                        )
                        .frame(width: 26, height: 26)
                }
                .buttonStyle(ScratchpadChromeButtonStyle())
                .help("Float Window on Top")
                .accessibilityLabel("Float Window on Top")
            }

            Menu {
                Button("Copy All with Results") {
                    coordinator.copyAllWithResults()
                }
                Divider()
                Button("Export as Markdown…") {
                    coordinator.exportSheet(asMarkdown: true)
                }
                Button("Export as Plain Text…") {
                    coordinator.exportSheet(asMarkdown: false)
                }
                if let active = coordinator.store.activeSheet {
                    Divider()
                    Button("Duplicate Sheet") {
                        coordinator.duplicateSheet(id: active.id)
                    }
                    Button("Delete Sheet", role: .destructive) {
                        coordinator.deleteSheet(id: active.id)
                    }
                }
            } label: {
                Image(systemName: "ellipsis.circle")
                    .font(.system(size: 13, weight: .medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .frame(width: 26, height: 26)
            }
            .menuStyle(.borderlessButton)
            .menuIndicator(.hidden)
            .frame(width: 26)
            .help("Sheet Actions")
            .accessibilityLabel("Sheet Actions")
        }
        .padding(.horizontal, Theme.Spacing.md)
        .frame(height: compact ? 40 : 48)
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
            HStack(spacing: 4) {
                Text(coordinator.store.activeTitle)
                    .font(.system(size: 13, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                    .lineLimit(1)
                Image(systemName: "chevron.down")
                    .font(.system(size: 9, weight: .semibold))
                    .foregroundStyle(Theme.Colors.textTertiary)
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 4)
            .contentShape(Rectangle())
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .fixedSize()
    }

    private var sidebar: some View {
        @Bindable var bindable = coordinator
        return VStack(spacing: 0) {
            HStack(spacing: Theme.Spacing.xs) {
                Image(systemName: "magnifyingglass")
                    .font(.system(size: 11))
                    .foregroundStyle(Theme.Colors.textTertiary)
                TextField("Filter sheets", text: $bindable.searchQuery)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12))
            }
            .padding(.horizontal, 8)
            .padding(.vertical, 6)
            .background(Theme.Colors.textPrimary.opacity(0.06))
            .clipShape(RoundedRectangle(cornerRadius: 7, style: .continuous))
            .padding(Theme.Spacing.sm)

            ScrollView {
                LazyVStack(spacing: 2) {
                    let sheets = coordinator.store.filteredSheets(matching: coordinator.searchQuery)
                    ForEach(Array(sheets.enumerated()), id: \.element.id) { index, sheet in
                        sidebarRow(sheet: sheet, shortcutIndex: index)
                    }
                }
                .padding(.horizontal, Theme.Spacing.sm)
                .padding(.bottom, Theme.Spacing.sm)
            }
        }
        .frame(width: 184)
        .background(Theme.Colors.textPrimary.opacity(0.03))
    }

    @ViewBuilder
    private func sidebarRow(sheet: ScratchpadSheet, shortcutIndex: Int) -> some View {
        let isSelected = sheet.id == coordinator.store.activeSheetID
        Group {
            if renamingSheetID == sheet.id {
                TextField("Sheet name", text: $renameDraft)
                    .textFieldStyle(.plain)
                    .font(.system(size: 12, weight: .medium))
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
                } label: {
                    HStack(spacing: 6) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(sheet.title)
                                .font(.system(size: 12, weight: isSelected ? .semibold : .medium))
                                .foregroundStyle(Theme.Colors.textPrimary)
                                .lineLimit(1)
                            if !sheet.previewLine.isEmpty {
                                Text(sheet.previewLine)
                                    .font(.system(size: 10.5))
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
                            ? Color.accentColor.opacity(0.16)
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


    /// Sums all compatible numeric results on the active sheet, like Numi's bottom total bar.
    private var computedSheetTotal: String? {
        let values = coordinator.sheetResult.lines.compactMap(\.value)
        guard values.count >= 2 else { return nil }
        var sum = 0.0
        var commonUnit: ScratchpadUnit?
        for val in values {
            guard case .number(let amount, let unit, let isPercent, _) = val, !isPercent else {
                return nil
            }
            if let unit {
                if let existing = commonUnit, existing != unit { return nil }
                commonUnit = unit
            }
            sum += amount
        }
        let total = ScratchpadValue.number(sum, unit: commonUnit, isPercent: false, display: .standard)
        return ScratchpadFormatter.format(total, config: ScratchpadCalcConfig())
    }

    private var footerBar: some View {
        let calculatedCount = coordinator.sheetResult.lines.reduce(0) {
            $0 + ($1.formatted != nil ? 1 : 0)
        }
        let statusColor: Color = coordinator.hasLiveRates ? Theme.Colors.success : Theme.Colors.warning
        return HStack(spacing: Theme.Spacing.sm) {
            Text("\(calculatedCount) results")
                .font(.caption.monospacedDigit())
                .foregroundStyle(Theme.Colors.textSecondary)

            if coordinator.sheetResult.variableCount > 0 {
                Text(verbatim: "·")
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                Text("\(coordinator.sheetResult.variableCount) vars")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(Theme.Colors.textSecondary)
            }

            Spacer()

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
                    HStack(spacing: 4) {
                        if copiedTotal {
                            Image(systemName: "checkmark.circle.fill")
                                .font(.caption2)
                                .foregroundStyle(Theme.Colors.success)
                        }
                        Text(copiedTotal ? String(localized: "Copied") : String(localized: "Total: \(sheetTotal)"))
                            .font(.caption.weight(.medium).monospacedDigit())
                            .foregroundStyle(copiedTotal ? Theme.Colors.success : Theme.Colors.textSecondary)
                    }
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(Capsule().fill(Theme.Colors.controlSurface.opacity(0.65)))
                }
                .buttonStyle(.plain)
                .help("Click to copy sheet total")
            }

            Spacer()

            HStack(spacing: Theme.Spacing.sm) {
                HStack(spacing: 5) {
                    ZStack {
                        Circle()
                            .fill(statusColor.opacity(0.28))
                            .frame(width: 11, height: 11)
                        Circle()
                            .fill(statusColor)
                            .frame(width: 6.5, height: 6.5)
                    }
                    Text(
                        coordinator.isRefreshingRates
                            ? String(localized: "Updating rates…")
                            : (coordinator.hasLiveRates
                                ? String(localized: "Live rates")
                                : String(localized: "Offline rates"))
                    )
                    .font(.caption.weight(.medium))
                    .foregroundStyle(Theme.Colors.textSecondary)
                }

                Button {
                    coordinator.refreshCurrencyRates()
                } label: {
                    Image(systemName: "arrow.clockwise")
                        .font(.system(size: 10.5, weight: .semibold))
                        .foregroundStyle(isRatesHovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                        .symbolEffect(.rotate, options: .repeating, isActive: coordinator.isRefreshingRates)
                        .frame(width: 20, height: 20)
                        .background(
                            isRatesHovered ? Theme.Colors.controlSurface : Color.clear,
                            in: Circle()
                        )
                }
                .buttonStyle(.plain)
                .disabled(coordinator.isRefreshingRates)
                .onHover { isRatesHovered = $0 }
                .help("Refresh Currency Exchange Rates")
                .accessibilityLabel(String(localized: "Refresh Currency Exchange Rates"))
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .frame(height: 30)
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

/// Hover lifts a faint fill and a press sinks the glyph, matching the palette's bar buttons.
private struct ScratchpadChromeButtonStyle: ButtonStyle {
    func makeBody(configuration: Configuration) -> some View {
        ScratchpadChromeButton(configuration: configuration)
    }
}

private struct ScratchpadChromeButton: View {
    let configuration: ButtonStyle.Configuration
    @State private var hovered = false
    @Environment(\.isEnabled) private var isEnabled

    var body: some View {
        let pressed = configuration.isPressed && isEnabled
        configuration.label
            .background(
                RoundedRectangle(cornerRadius: 7, style: .continuous)
                    .fill(pressed ? Theme.Colors.selection : hovered ? Theme.Colors.rowHover : .clear))
            .pressScale(pressed)
            .contentShape(Rectangle())
            .onHover { hovered = $0 && isEnabled }
    }
}
