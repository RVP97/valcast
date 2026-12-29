import AppKit
import SwiftUI

@MainActor
final class CheatSheetPanelController: NSObject, NSWindowDelegate {
    private var panel: NSPanel?

    var isVisible: Bool { panel?.isVisible == true }

    func show(
        appName: String,
        appIcon: NSImage?,
        groups: [CheatSheetGroup],
        metrics: InterfaceMetrics,
        onInvoke: @escaping (CheatSheetEntry) -> Void
    ) {
        dismiss()
        let content = CheatSheetView(
            appName: appName,
            appIcon: appIcon,
            groups: groups,
            onInvoke: { [weak self] entry in
                self?.dismiss()
                onInvoke(entry)
            },
            onClose: { [weak self] in self?.dismiss() }
        )
        .environment(\.metrics, metrics)

        let screen = NSScreen.main ?? NSScreen.screens.first
        let visible = screen?.visibleFrame ?? NSRect(x: 0, y: 0, width: 1200, height: 800)
        let width = min(880, visible.width - 64)
        let height = min(560, visible.height - 96)
        let frame = NSRect(
            x: visible.midX - width / 2,
            y: visible.midY - height / 2,
            width: width,
            height: height)

        let panel = CheatSheetKeyPanel(
            contentRect: frame,
            styleMask: [.borderless, .nonactivatingPanel],
            backing: .buffered,
            defer: false)
        panel.onEscape = { [weak self] in self?.dismiss() }
        panel.isOpaque = false
        panel.backgroundColor = .clear
        panel.level = .floating
        panel.hasShadow = true
        panel.isMovableByWindowBackground = true
        panel.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .transient]
        panel.delegate = self

        let hosting = NSHostingView(rootView: content)
        hosting.sizingOptions = []
        panel.contentView = hosting
        self.panel = panel
        panel.makeKeyAndOrderFront(nil)
    }

    func dismiss() {
        panel?.orderOut(nil)
        panel?.close()
        panel = nil
    }

    func windowDidResignKey(_ notification: Notification) {
        dismiss()
    }
}

private final class CheatSheetKeyPanel: NSPanel {
    var onEscape: (() -> Void)?

    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { false }

    override func cancelOperation(_ sender: Any?) {
        onEscape?()
    }
}

private struct CheatSheetView: View {
    @Environment(\.metrics) private var metrics
    let appName: String
    let appIcon: NSImage?
    let groups: [CheatSheetGroup]
    let onInvoke: (CheatSheetEntry) -> Void
    let onClose: () -> Void

    @State private var query = ""
    @FocusState private var searchFocused: Bool

    private var filtered: [CheatSheetGroup] {
        ShortcutCheatSheet.filter(groups, query: query)
    }

    private var columns: [GridItem] {
        [GridItem(.adaptive(minimum: 250, maximum: 320), spacing: metrics.spacing.lg, alignment: .top)]
    }

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.panel, style: .continuous)
        VStack(spacing: 0) {
            header
                .padding(.horizontal, metrics.spacing.xl)
                .padding(.vertical, metrics.spacing.md)
            Divider().overlay(Theme.Colors.separator)
            if filtered.isEmpty {
                EmptyResults(text: String(localized: "No matching keyboard shortcuts"))
                    .frame(maxWidth: .infinity, maxHeight: .infinity)
            } else {
                ScrollView {
                    LazyVGrid(columns: columns, alignment: .leading, spacing: metrics.spacing.lg) {
                        ForEach(filtered) { group in
                            groupCard(group)
                        }
                    }
                    .padding(metrics.spacing.xl)
                    .hideNativeScrollers()
                }
                .edgeDissolve()
                .thinScrollbar()
            }
        }
        .background(Theme.Colors.panelScrim)
        .background(GlassEffectView())
        .clipShape(shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
        .onAppear { searchFocused = true }
    }

    private var header: some View {
        HStack(spacing: metrics.spacing.md) {
            if let appIcon {
                Image(nsImage: appIcon)
                    .resizable()
                    .frame(width: 24, height: 24)
            }
            Text("\(appName) Shortcuts")
                .font(metrics.typography.panelTitle)
                .lineLimit(1)
            Spacer(minLength: metrics.spacing.md)
            HStack(spacing: metrics.spacing.xs) {
                Image(systemName: "magnifyingglass")
                    .foregroundStyle(.secondary)
                    .font(.system(size: 12))
                TextField("Filter shortcuts…", text: $query)
                    .textFieldStyle(.plain)
                    .font(metrics.typography.menuRow)
                    .focused($searchFocused)
                    .frame(width: 180)
                if !query.isEmpty {
                    Button {
                        query = ""
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                            .foregroundStyle(.secondary)
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel(String(localized: "Clear filter"))
                }
            }
            .padding(.horizontal, metrics.spacing.sm)
            .padding(.vertical, 5)
            .background(Theme.Colors.cardFill, in: Capsule())

            Button(action: onClose) {
                Image(systemName: "xmark")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.secondary)
                    .padding(6)
                    .background(Theme.Colors.cardFill, in: Circle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel(String(localized: "Close"))
        }
    }

    private func groupCard(_ group: CheatSheetGroup) -> some View {
        let shape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
        return VStack(alignment: .leading, spacing: metrics.spacing.xs) {
            Text(group.menuTitle)
                .font(metrics.typography.sectionHeader)
                .foregroundStyle(.secondary)
                .padding(.bottom, 2)
            ForEach(group.entries) { entry in
                Button {
                    onInvoke(entry)
                } label: {
                    HStack(spacing: metrics.spacing.sm) {
                        Text(entry.title)
                            .font(metrics.typography.menuRow)
                            .lineLimit(1)
                            .truncationMode(.tail)
                        Spacer(minLength: metrics.spacing.xs)
                        HStack(spacing: 2) {
                            ForEach(Array(entry.keycaps.enumerated()), id: \.offset) { _, cap in
                                Text(verbatim: cap)
                                    .font(metrics.typography.keyCap.monospaced())
                                    .foregroundStyle(.secondary)
                                    .padding(.horizontal, 5)
                                    .padding(.vertical, 2)
                                    .background(Theme.Colors.cardFill, in: RoundedRectangle(cornerRadius: 4))
                            }
                        }
                    }
                    .padding(.vertical, 3)
                    .padding(.horizontal, 4)
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(metrics.spacing.md)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(Theme.Colors.cardFill, in: shape)
        .overlay(shape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
    }
}
