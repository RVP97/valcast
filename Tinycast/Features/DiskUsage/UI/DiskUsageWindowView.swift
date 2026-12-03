import SwiftUI

struct DiskUsageWindowView: View {
    @Environment(DiskUsageCoordinator.self) private var coordinator
    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    private var session: DiskUsageSession { coordinator.session }

    var body: some View {
        ZStack {
            Theme.Colors.windowSurface.ignoresSafeArea()
            VStack(spacing: 0) {
                // Clearance under the transparent full-size titlebar so traffic lights never collide.
                Color.clear.frame(height: 28)

                Group {
                    switch session.phase {
                    case .home:
                        DiskUsageHomeView()
                    case .scanning(let targetName, let targetPath):
                        scanningView(targetName: targetName, targetPath: targetPath)
                    case .failed(let message):
                        errorView(message: message)
                    case .ready:
                        explorerView
                    }
                }
                .transition(.opacity)
            }
            .animation(.easeOut(duration: Theme.Duration.enter), value: session.phase)
        }
        .background { keyboardShortcutBindings }
    }

    private func scanningView(targetName: String, targetPath: String) -> some View {
        VStack(spacing: Theme.Spacing.xxl) {
            Spacer()
            ProgressView()
                .controlSize(.large)
            VStack(spacing: Theme.Spacing.sm) {
                Text("Scanning \(targetName)…")
                    .font(.title2.weight(.semibold))
                    .foregroundStyle(Theme.Colors.textPrimary)
                Text(targetPath)
                    .font(.caption)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 520)
            }

            if let progress = session.progress {
                HStack(spacing: Theme.Spacing.xxxl) {
                    metricStat(
                        title: String(localized: "Items"),
                        value: DiskSizeFormat.itemCount(progress.totalItems))
                    metricStat(
                        title: String(localized: "Counted"),
                        value: DiskSizeFormat.bytes(progress.bytesCounted))
                    if progress.permissionDeniedCount > 0 {
                        metricStat(
                            title: String(localized: "Skipped"),
                            value: DiskSizeFormat.itemCount(progress.permissionDeniedCount))
                    }
                }
                .padding(.horizontal, Theme.Spacing.xxl)
                .padding(.vertical, Theme.Spacing.xl)
                .background(
                    Theme.Colors.cardFill,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous))

                Text(progress.currentPath)
                    .font(.caption.monospaced())
                    .foregroundStyle(Theme.Colors.textSecondary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .frame(maxWidth: 620)
            }

            Button("Cancel") {
                coordinator.cancelScan()
            }
            .buttonStyle(.bordered)
            .keyboardShortcut(.cancelAction)
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(Theme.Spacing.xxxl)
    }

    private func metricStat(title: String, value: String) -> some View {
        VStack(spacing: Theme.Spacing.xxs) {
            Text(value)
                .font(.title3.weight(.semibold).monospacedDigit())
                .foregroundStyle(Theme.Colors.textPrimary)
            Text(title)
                .font(.caption)
                .foregroundStyle(Theme.Colors.textSecondary)
        }
    }

    private func errorView(message: String) -> some View {
        VStack(spacing: Theme.Spacing.xl) {
            Spacer()
            SymbolImage(name: "exclamationmark.triangle.fill", size: 32)
                .foregroundStyle(Theme.Colors.warning)
            Text("Scan Could Not Complete")
                .font(.title3.weight(.semibold))
                .foregroundStyle(Theme.Colors.textPrimary)
            Text(message)
                .font(.callout)
                .foregroundStyle(Theme.Colors.textSecondary)
                .multilineTextAlignment(.center)
                .frame(maxWidth: 440)
            HStack(spacing: Theme.Spacing.md) {
                Button("Back to Volumes") {
                    session.returnHome()
                }
                .buttonStyle(.bordered)
                if !session.hasFullDiskAccess {
                    Button("Open Full Disk Access") {
                        Permissions.openFullDiskAccessSettings()
                    }
                    .buttonStyle(.borderedProminent)
                }
            }
            Spacer()
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }

    private var explorerView: some View {
        VStack(spacing: 0) {
            explorerToolbar
            Divider()
            noticeStrip
            HSplitView {
                Group {
                    switch session.visualizationMode {
                    case .sunburst:
                        DiskSunburstCanvasView()
                    case .treemap:
                        DiskTreemapCanvasView()
                    }
                }
                .transition(.opacity)
                .animation(.easeOut(duration: Theme.Duration.enter), value: session.visualizationMode)
                .frame(minWidth: 440, maxWidth: .infinity, maxHeight: .infinity)

                DiskUsageSidebarView()
                    .frame(minWidth: 300, idealWidth: 340, maxWidth: 460, maxHeight: .infinity)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            DiskCollectorTrayView()
        }
    }

    private var explorerToolbar: some View {
        @Bindable var bindableSession = session
        return HStack(spacing: Theme.Spacing.md) {
            Button {
                session.returnHome()
            } label: {
                HStack(spacing: Theme.Spacing.xs) {
                    SymbolImage(name: "chevron.left", size: 11)
                    Text("Volumes")
                        .font(.callout)
                }
            }
            .buttonStyle(.bordered)
            .controlSize(.small)

            breadcrumbBar
                .frame(maxWidth: .infinity, alignment: .leading)

            Picker(selection: $bindableSession.visualizationMode) {
                ForEach(DiskVisualizationMode.allCases) { mode in
                    Label(mode.title, systemImage: mode.systemImage).tag(mode)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .pickerStyle(.segmented)
            .frame(width: 176)
            .accessibilityLabel(String(localized: "Visualization mode"))

            Picker(selection: $bindableSession.sizeMetric) {
                ForEach(DiskSizeMetric.allCases) { metric in
                    Text(metric.shortTitle).tag(metric)
                }
            } label: {
                EmptyView()
            }
            .labelsHidden()
            .pickerStyle(.menu)
            .frame(width: 102)
            .onChange(of: session.sizeMetric) { _, _ in session.invalidateLayouts() }
            .accessibilityLabel(String(localized: "Size metric"))

            Toggle(isOn: $bindableSession.treatPackagesAsFiles) {
                SymbolImage(name: "shippingbox.fill", size: 12)
            }
            .toggleStyle(.button)
            .controlSize(.small)
            .help("Treat Packages as Single Files")
            .onChange(of: session.treatPackagesAsFiles) { _, _ in session.invalidateLayouts() }
            .accessibilityLabel(String(localized: "Treat Packages as Single Files"))

            Button {
                coordinator.rescanFocusedFolder()
            } label: {
                SymbolImage(name: "arrow.clockwise", size: 12)
            }
            .buttonStyle(.bordered)
            .controlSize(.small)
            .help("Rescan Current Folder")
            .accessibilityLabel(String(localized: "Rescan Current Folder"))
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
    }

    private var breadcrumbBar: some View {
        ScrollView(.horizontal, showsIndicators: false) {
            HStack(spacing: Theme.Spacing.xs) {
                if let tree = session.tree {
                    let crumbs = tree.breadcrumbs(for: session.focusedNodeIndex)
                    ForEach(Array(crumbs.enumerated()), id: \.element) { position, nodeIndex in
                        if position > 0 {
                            SymbolImage(name: "chevron.right", size: 9)
                                .foregroundStyle(Theme.Colors.textTertiary)
                        }
                        let isCurrent = position == crumbs.count - 1
                        DiskBreadcrumbButton(title: tree.nodes[nodeIndex].name, isCurrent: isCurrent) {
                            session.focus(nodeIndex: nodeIndex)
                        }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private var noticeStrip: some View {
        if let tree = session.tree {
            let showDenied = tree.permissionDeniedCount > 0
            let volume = tree.volumeSummary
            let hiddenBytes = volume?.hiddenSpaceBytes(scannedBytes: tree.size(of: 0, metric: .allocated)) ?? 0
            let purgeableBytes = volume?.purgeableBytes ?? 0
            let showVolumeNote = volume != nil && (hiddenBytes > 0 || purgeableBytes > 0)
            let showHardLinks = tree.hardLinkDuplicateCount > 0
            let showClones = tree.cloneSharedBytesSaved > 0

            if showDenied || showVolumeNote || showHardLinks || showClones {
                VStack(spacing: 0) {
                    HStack(spacing: Theme.Spacing.xl) {
                        if showDenied {
                            Button {
                                withAnimation(reduceMotion ? nil : .smooth(duration: 0.25)) {
                                    session.showDeniedList.toggle()
                                }
                            } label: {
                                HStack(spacing: Theme.Spacing.xs) {
                                    SymbolImage(name: "lock.fill", size: 11)
                                        .foregroundStyle(Theme.Colors.warning)
                                    Text("\(tree.permissionDeniedCount) folders skipped (permission denied)")
                                        .font(.caption)
                                        .foregroundStyle(Theme.Colors.textPrimary)
                                    SymbolImage(
                                        name: session.showDeniedList ? "chevron.up" : "chevron.down",
                                        size: 9)
                                        .foregroundStyle(Theme.Colors.textTertiary)
                                }
                            }
                            .buttonStyle(.plain)
                        }

                        if showVolumeNote {
                            HStack(spacing: Theme.Spacing.xs) {
                                SymbolImage(name: "internaldrive.fill", size: 11)
                                    .foregroundStyle(Theme.Colors.textSecondary)
                                Text(volumeNoticeText(hidden: hiddenBytes, purgeable: purgeableBytes))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.Colors.textSecondary)
                            }
                        }

                        if showHardLinks {
                            HStack(spacing: Theme.Spacing.xs) {
                                SymbolImage(name: "link", size: 11)
                                    .foregroundStyle(Theme.Colors.textTertiary)
                                let saved = DiskSizeFormat.bytes(tree.hardLinkDuplicateBytesSaved)
                                Text("\(tree.hardLinkDuplicateCount) hard links deduplicated (\(saved))")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.Colors.textTertiary)
                            }
                        }

                        if showClones {
                            HStack(spacing: Theme.Spacing.xs) {
                                SymbolImage(name: "doc.on.doc", size: 11)
                                    .foregroundStyle(Theme.Colors.textTertiary)
                                let shared = DiskSizeFormat.bytes(tree.cloneSharedBytesSaved)
                                Text("\(shared) shared by file clones, counted once")
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(Theme.Colors.textTertiary)
                            }
                            .help("APFS copies share storage until edited, so each copy counts only its own changes.")
                        }

                        Spacer()

                        if showDenied && !session.hasFullDiskAccess {
                            Button("Grant Full Disk Access") {
                                Permissions.openFullDiskAccessSettings()
                            }
                            .buttonStyle(.bordered)
                            .controlSize(.mini)
                        }
                    }
                    .padding(.horizontal, Theme.Spacing.xl)
                    .padding(.vertical, Theme.Spacing.sm)
                    .background(Theme.Colors.cardFill)

                    if showDenied && session.showDeniedList {
                        deniedPathsDrawer(paths: tree.permissionDeniedPaths)
                    }
                    Divider()
                }
            }
        }
    }

    private func volumeNoticeText(hidden: UInt64, purgeable: UInt64) -> String {
        if hidden > 0 && purgeable > 0 {
            return String(
                localized:
                    "APFS purgeable: \(DiskSizeFormat.bytes(purgeable)) · Hidden/system space: \(DiskSizeFormat.bytes(hidden))")
        }
        if purgeable > 0 {
            return String(localized: "APFS purgeable space: \(DiskSizeFormat.bytes(purgeable))")
        }
        return String(localized: "Hidden/system space: \(DiskSizeFormat.bytes(hidden))")
    }

    private func deniedPathsDrawer(paths: [String]) -> some View {
        ScrollView {
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                ForEach(paths, id: \.self) { path in
                    Text(path)
                        .font(.caption.monospaced())
                        .foregroundStyle(Theme.Colors.textSecondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
            .padding(.horizontal, Theme.Spacing.xl)
            .padding(.vertical, Theme.Spacing.sm)
        }
        .frame(maxHeight: 110)
        .background(Theme.Colors.cardFill)
    }

    private var keyboardShortcutBindings: some View {
        Group {
            if !session.isSearchFocused {
                Button {
                    if let index = session.activeTargetNodeIndex() {
                        coordinator.quickLook(nodeIndex: index)
                    }
                } label: {
                    EmptyView()
                }
                .keyboardShortcut(.space, modifiers: [])
            }

            Button {
                if let index = session.activeTargetNodeIndex() {
                    coordinator.stage(nodeIndex: index)
                }
            } label: {
                EmptyView()
            }
            .keyboardShortcut(.delete, modifiers: .command)

            Button {
                if let index = session.activeTargetNodeIndex() {
                    coordinator.revealInFinder(nodeIndex: index)
                }
            } label: {
                EmptyView()
            }
            .keyboardShortcut("r", modifiers: .command)

            Button {
                coordinator.rescanFocusedFolder()
            } label: {
                EmptyView()
            }
            .keyboardShortcut("r", modifiers: [.command, .shift])

            Button {
                if let index = session.activeTargetNodeIndex() {
                    coordinator.copyPath(nodeIndex: index)
                }
            } label: {
                EmptyView()
            }
            .keyboardShortcut("c", modifiers: [.command, .option])

            Button {
                session.zoomOut()
            } label: {
                EmptyView()
            }
            .keyboardShortcut(.upArrow, modifiers: .command)
        }
        .opacity(0)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

private struct DiskBreadcrumbButton: View {
    let title: String
    let isCurrent: Bool
    let action: () -> Void
    @State private var hovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(isCurrent ? .callout.weight(.semibold) : .callout)
                .foregroundStyle(
                    isCurrent || hovered ? Theme.Colors.textPrimary : Theme.Colors.textSecondary)
                .lineLimit(1)
                .padding(.horizontal, Theme.Spacing.xs)
                .padding(.vertical, Theme.Spacing.xxs)
                .background(
                    hovered && !isCurrent ? Theme.Colors.rowHover : .clear,
                    in: RoundedRectangle(cornerRadius: Theme.Radius.menuRow, style: .continuous))
                .animation(.easeOut(duration: Theme.Duration.hover), value: hovered)
        }
        .buttonStyle(PressableButtonStyle())
        .onHover { hovered = $0 }
    }
}

