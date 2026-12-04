import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// CleanShot X-grade screenshot editor with contextual tool inspector, live handles, Crop mode, and Background Studio.
struct AnnotateEditorView: View {
    @Bindable var session: AnnotateSession
    let onCopy: (Bool) -> Void
    let onSave: () -> Void
    let onPin: () -> Void
    let onCopyText: () -> Void
    let onShare: () -> Void
    let makeDragURL: () -> URL?

    @State private var showsColorPopover = false
    @State private var showsStrokePopover = false
    @State private var showsArrowStylePopover = false
    @State private var showsTextStylePopover = false
    @State private var showsTextSizePopover = false
    @State private var hoveredTool: AnnotateTool?
    @FocusState private var isEditingText: Bool

    private static let mainTools: [AnnotateTool] = [
        .select, .rectangle, .filledRectangle, .ellipse, .line, .arrow,
        .text, .redact, .spotlight, .counter, .freehand, .highlighter
    ]

    private static let fontSizes: [CGFloat] = [14, 16, 18, 22, 26, 32, 40, 48]

    var body: some View {
        VStack(spacing: 0) {
            if session.activeTool == .crop {
                cropToolbar
            } else {
                topToolbar
            }
            Divider().overlay(Color.white.opacity(0.08))
            HStack(spacing: 0) {
                if session.showsBackgroundBar && session.activeTool != .crop {
                    backgroundSidebar
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Divider().overlay(Color.white.opacity(0.08))
                }
                canvasContainer
            }
            Divider().overlay(Color.white.opacity(0.08))
            bottomBar
        }
        .background(Color(white: 0.145))
        .animation(.spring(duration: 0.24, bounce: 0), value: session.showsBackgroundBar)
        .animation(.easeOut(duration: 0.16), value: session.activeTool == .crop)
    }

    // MARK: - Top Toolbar (CleanShot X layout)

    private var topToolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                topIconPill(symbol: "crop", label: "Crop (C)", isActive: false) {
                    session.beginCropMode()
                }
                topIconPill(
                    symbol: "photo.on.rectangle.angled",
                    label: "Background",
                    isActive: session.showsBackgroundBar || session.state.background.isEnabled
                ) {
                    session.showsBackgroundBar.toggle()
                }
            }

            // Center frosted capsule tool strip matching CleanShot X's exact order.
            HStack(spacing: 1) {
                ForEach(Self.mainTools) { tool in
                    toolButton(tool)
                }
            }
            .padding(.horizontal, 4)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.09)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))

            // Contextual inline inspector adapting to active tool OR selected annotation.
            contextualInspector

            Spacer(minLength: 6)

            HStack(spacing: 4) {
                topIconPill(symbol: "arrow.uturn.backward", label: "Undo (⌘Z)", disabled: !session.history.canUndo) {
                    session.undo()
                }
                topIconPill(symbol: "arrow.uturn.forward", label: "Redo (⇧⌘Z)", disabled: !session.history.canRedo) {
                    session.redo()
                }
            }

            HStack(spacing: 7) {
                Button(action: onSave) {
                    Text("Save")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .padding(.horizontal, 13)
                        .frame(height: 29)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(Text("Save (⌘S)"))

                Button { onCopy(true) } label: {
                    Text("Done")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 15)
                        .frame(height: 29)
                        .background(Capsule().fill(Color.accentColor))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(Text("Copy & Close (⌘C)"))
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(Color(white: 0.21))
    }

    // MARK: - Crop Mode Top Toolbar (CleanShot X cs2-crop.png)

    private var cropToolbar: some View {
        let cropSize: CGSize = {
            if let r = session.draftCropRect?.standardized { return r.size }
            return CGSize(width: session.source.width, height: session.source.height)
        }()

        return HStack(spacing: 10) {
            topIconPill(symbol: "crop", label: "Crop", isActive: true) {
                session.cancelCrop()
            }

            Menu {
                ForEach(AnnotateAspectRatio.allCases) { ratio in
                    Button {
                        session.cropAspectRatio = ratio
                    } label: {
                        if session.cropAspectRatio == ratio {
                            Label(ratio.label, systemImage: "checkmark")
                        } else {
                            Text(verbatim: ratio.label)
                        }
                    }
                }
            } label: {
                HStack(spacing: 5) {
                    let ratioTitle = session.cropAspectRatio == .auto
                        ? String(localized: "Freeform") : session.cropAspectRatio.label
                    Text(verbatim: ratioTitle)
                        .font(.system(size: 12, weight: .medium))
                    Image(systemName: "chevron.down")
                        .font(.system(size: 8.5, weight: .bold))
                        .foregroundStyle(Color.white.opacity(0.65))
                }
                .foregroundStyle(.white)
                .padding(.horizontal, 11)
                .frame(height: 29)
                .background(Capsule().fill(Color.white.opacity(0.12)))
                .contentShape(Capsule())
            }
            .menuStyle(.borderlessButton)
            .fixedSize()

            Divider().frame(height: 18).overlay(Color.white.opacity(0.15))

            HStack(spacing: 5) {
                topIconPill(symbol: "rotate.right", label: "Rotate 90°") {
                    session.rotateImageClockwise()
                }
                topIconPill(symbol: "arrow.left.and.right.righttriangle.left.righttriangle.right", label: "Flip Horizontal") {
                    session.flipImageHorizontal()
                }
            }

            Divider().frame(height: 18).overlay(Color.white.opacity(0.15))

            Text(verbatim: "\(Int(cropSize.width.rounded())) × \(Int(cropSize.height.rounded())) px")
                .font(.system(size: 12, weight: .medium).monospacedDigit())
                .foregroundStyle(Color.white.opacity(0.75))
                .padding(.horizontal, 10)
                .frame(height: 28)
                .background(Capsule().fill(Color.white.opacity(0.08)))

            Spacer()

            HStack(spacing: 8) {
                Button("Reset") { session.resetCrop() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.78))
                    .padding(.horizontal, 12)
                    .frame(height: 29)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                    .contentShape(Capsule())

                Button("Cancel") { session.cancelCrop() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.92))
                    .padding(.horizontal, 14)
                    .frame(height: 29)
                    .background(Capsule().fill(Color.white.opacity(0.14)))
                    .contentShape(Capsule())

                Button("Crop") { session.applyCrop() }
                    .buttonStyle(.plain)
                    .font(.system(size: 12.5, weight: .semibold))
                    .foregroundStyle(.white)
                    .padding(.horizontal, 16)
                    .frame(height: 29)
                    .background(Capsule().fill(Color.accentColor))
                    .contentShape(Capsule())
            }
        }
        .padding(.horizontal, 12)
        .frame(height: 46)
        .background(Color(white: 0.21))
    }

    // MARK: - Contextual Live Inspector (CleanShot X per-tool toolbar controls)

    @ViewBuilder
    private var contextualInspector: some View {
        let tool = session.inspectorTool
        switch tool {
        case .select, .crop:
            EmptyView()

        case .redact:
            HStack(spacing: 8) {
                redactModeInlinePills
                if session.activeStyle.redactMode != .solid {
                    Slider(
                        value: Binding(
                            get: { session.activeStyle.redactIntensity },
                            set: { value in
                                var style = session.activeStyle
                                style.redactIntensity = value
                                session.activeStyle = style
                            }),
                        in: 6...44
                    )
                    .controlSize(.small)
                    .frame(width: 82)
                    .help(Text("Strength"))
                }
            }

        case .spotlight:
            HStack(spacing: 6) {
                Image(systemName: "sun.min.fill")
                    .font(.system(size: 11))
                    .foregroundStyle(Color.white.opacity(0.65))
                Slider(
                    value: Binding(
                        get: { session.activeStyle.spotlightDim },
                        set: { value in
                            var style = session.activeStyle
                            style.spotlightDim = value
                            session.activeStyle = style
                        }),
                    in: 0.25...0.85
                )
                .controlSize(.small)
                .frame(width: 84)
            }
            .padding(.horizontal, 8)
            .frame(height: 29)
            .background(Capsule().fill(Color.white.opacity(0.09)))

        case .arrow:
            HStack(spacing: 6) {
                colorDropdownPill
                strokeDropdownPill
                arrowStyleDropdownPill
            }

        case .text:
            HStack(spacing: 6) {
                colorDropdownPill
                textSizeDropdownPill
                textStyleDropdownPill
            }

        case .counter:
            HStack(spacing: 6) {
                colorDropdownPill
                HStack(spacing: 6) {
                    Text(verbatim: "#\(session.state.nextCounter)")
                        .font(.system(size: 11.5, weight: .semibold).monospacedDigit())
                        .foregroundStyle(Color.white.opacity(0.88))
                    Button("Reset") {
                        session.history.commit { $0.nextCounter = 1 }
                    }
                    .buttonStyle(.plain)
                    .font(.system(size: 11, weight: .medium))
                    .foregroundStyle(Color.accentColor)
                }
                .padding(.horizontal, 10)
                .frame(height: 29)
                .background(Capsule().fill(Color.white.opacity(0.10)))
            }

        case .rectangle, .filledRectangle, .ellipse, .line, .freehand, .highlighter:
            HStack(spacing: 6) {
                colorDropdownPill
                if tool != .filledRectangle {
                    strokeDropdownPill
                }
            }
        }
    }

    private var redactModeInlinePills: some View {
        HStack(spacing: 2) {
            ForEach(AnnotateRedactMode.allCases) { mode in
                let active = session.activeStyle.redactMode == mode
                Button {
                    var style = session.activeStyle
                    style.redactMode = mode
                    session.activeStyle = style
                } label: {
                    Text(mode.shortTitle)
                        .font(.system(size: 11, weight: active ? .semibold : .medium))
                        .foregroundStyle(active ? .white : Color.white.opacity(0.78))
                        .padding(.horizontal, 8)
                        .frame(height: 23)
                        .background(
                            Capsule().fill(active ? Color.accentColor : Color.white.opacity(0.001))
                        )
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
            }
        }
        .padding(3)
        .background(Capsule().fill(Color.white.opacity(0.09)))
        .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))
    }

    private func toolButton(_ tool: AnnotateTool) -> some View {
        let active = session.activeTool == tool
        let hovered = hoveredTool == tool && !active
        return Button {
            session.commitPendingText()
            session.activeTool = tool
            if tool != .select { session.selectedItemID = nil }
        } label: {
            Image(systemName: tool.systemImage)
                .font(.system(size: 13, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Color.white : Color.white.opacity(hovered ? 0.98 : 0.84))
                .frame(width: 31, height: 28)
                .background(
                    Capsule().fill(
                        active
                            ? Color.accentColor
                            : (hovered ? Color.white.opacity(0.14) : Color.white.opacity(0.001))
                    )
                )
                .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .onHover { isOver in
            hoveredTool = isOver ? tool : (hoveredTool == tool ? nil : hoveredTool)
        }
        .help(Text(verbatim: "\(tool.title) (\(tool.shortcutKey.uppercased()))"))
        .accessibilityLabel(Text(verbatim: tool.title))
    }

    private func topIconPill(
        symbol: String, label: LocalizedStringKey, isActive: Bool = false, disabled: Bool = false,
        action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(
                    disabled
                        ? Color.white.opacity(0.28)
                        : (isActive ? .white : Color.white.opacity(0.88))
                )
                .frame(width: 30, height: 29)
                .background(
                    Circle().fill(isActive ? Color.accentColor : Color.white.opacity(0.10))
                )
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .disabled(disabled)
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }

    private var colorDropdownPill: some View {
        Button { showsColorPopover.toggle() } label: {
            HStack(spacing: 4) {
                Circle()
                    .fill(swiftColor(session.activeStyle.color))
                    .frame(width: 14, height: 14)
                    .overlay(Circle().strokeBorder(Color.white.opacity(0.85), lineWidth: 1.2))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .padding(.horizontal, 8)
            .frame(height: 29)
            .background(Capsule().fill(Color.white.opacity(0.11)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showsColorPopover, arrowEdge: .bottom) {
            HStack(spacing: 8) {
                ForEach(AnnotateColor.palette, id: \.self) { color in
                    let selected = session.activeStyle.color == color
                    Button {
                        var style = session.activeStyle
                        style.color = color
                        session.activeStyle = style
                        showsColorPopover = false
                    } label: {
                        Circle()
                            .fill(swiftColor(color))
                            .frame(width: 22, height: 22)
                            .overlay(
                                Circle().strokeBorder(
                                    selected ? Color.white : Color.white.opacity(0.28),
                                    lineWidth: selected ? 2.5 : 1)
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(12)
        }
    }

    private var strokeDropdownPill: some View {
        Button { showsStrokePopover.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: "line.diagonal")
                    .font(.system(size: 11.5, weight: .semibold))
                    .foregroundStyle(Color.white.opacity(0.9))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .padding(.horizontal, 8)
            .frame(height: 29)
            .background(Capsule().fill(Color.white.opacity(0.11)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showsStrokePopover, arrowEdge: .bottom) {
            VStack(alignment: .leading, spacing: 10) {
                let widths: [CGFloat] = session.inspectorTool == .highlighter
                    ? [14, 22, 32] : [2, 4, 6, 9, 13]
                HStack(spacing: 7) {
                    ForEach(widths, id: \.self) { width in
                        let selected = abs(session.activeStyle.strokeWidth - width) < 0.6
                        Button {
                            var style = session.activeStyle
                            style.strokeWidth = width
                            session.activeStyle = style
                        } label: {
                            Circle()
                                .fill(selected ? Color.accentColor : Color.primary.opacity(0.7))
                                .frame(width: min(max(width + 3, 6), 17), height: min(max(width + 3, 6), 17))
                                .frame(width: 26, height: 26)
                                .background(
                                    Circle().fill(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.08))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                if session.inspectorTool == .ellipse {
                    Toggle("Fill", isOn: Binding(
                        get: { session.activeStyle.filled },
                        set: { value in
                            var style = session.activeStyle
                            style.filled = value
                            session.activeStyle = style
                        }
                    ))
                    .toggleStyle(.checkbox)
                }
            }
            .padding(12)
        }
    }

    private var arrowStyleDropdownPill: some View {
        Button { showsArrowStylePopover.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: session.activeStyle.arrowStyle.systemImage)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .padding(.horizontal, 8)
            .frame(height: 29)
            .background(Capsule().fill(Color.white.opacity(0.11)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showsArrowStylePopover, arrowEdge: .bottom) {
            HStack(spacing: 6) {
                ForEach(AnnotateArrowStyle.allCases) { arrowStyle in
                    let selected = session.activeStyle.arrowStyle == arrowStyle
                    Button {
                        var style = session.activeStyle
                        style.arrowStyle = arrowStyle
                        session.activeStyle = style
                        showsArrowStylePopover = false
                    } label: {
                        VStack(spacing: 3) {
                            Image(systemName: arrowStyle.systemImage)
                                .font(.system(size: 13, weight: .semibold))
                            Text(verbatim: arrowStyle.title)
                                .font(.system(size: 10, weight: .medium))
                        }
                        .foregroundStyle(selected ? .white : .primary)
                        .frame(width: 56, height: 42)
                        .background(
                            RoundedRectangle(cornerRadius: 8, style: .continuous)
                                .fill(selected ? Color.accentColor : Color.primary.opacity(0.08))
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
        }
    }

    private var textSizeDropdownPill: some View {
        Button { showsTextSizePopover.toggle() } label: {
            HStack(spacing: 4) {
                Text(verbatim: "\(Int(session.activeStyle.fontSize)) pt")
                    .font(.system(size: 11.5, weight: .medium).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.9))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .padding(.horizontal, 9)
            .frame(height: 29)
            .background(Capsule().fill(Color.white.opacity(0.11)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showsTextSizePopover, arrowEdge: .bottom) {
            VStack(spacing: 4) {
                ForEach(Self.fontSizes, id: \.self) { size in
                    let selected = abs(session.activeStyle.fontSize - size) < 0.5
                    Button {
                        var style = session.activeStyle
                        style.fontSize = size
                        session.activeStyle = style
                        showsTextSizePopover = false
                    } label: {
                        HStack {
                            Text(verbatim: "\(Int(size)) pt")
                                .font(.system(size: 12, weight: selected ? .semibold : .regular).monospacedDigit())
                            Spacer()
                            if selected { Image(systemName: "checkmark").font(.system(size: 10, weight: .bold)) }
                        }
                        .padding(.horizontal, 10)
                        .frame(width: 92, height: 24)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(selected ? Color.accentColor.opacity(0.2) : .clear)
                        )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(8)
        }
    }

    private var textStyleDropdownPill: some View {
        Button { showsTextStylePopover.toggle() } label: {
            HStack(spacing: 4) {
                Text(verbatim: session.activeStyle.textStyle.title)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .padding(.horizontal, 9)
            .frame(height: 29)
            .background(Capsule().fill(Color.white.opacity(0.11)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showsTextStylePopover, arrowEdge: .bottom) {
            HStack(spacing: 6) {
                ForEach(AnnotateTextStyle.allCases) { tStyle in
                    let selected = session.activeStyle.textStyle == tStyle
                    Button {
                        var style = session.activeStyle
                        style.textStyle = tStyle
                        style.textBackground = tStyle == .pill || tStyle == .box
                        session.activeStyle = style
                        showsTextStylePopover = false
                    } label: {
                        Text(verbatim: tStyle.title)
                            .font(.system(size: 11.5, weight: .semibold))
                            .foregroundStyle(selected ? .white : .primary)
                            .padding(.horizontal, 10)
                            .frame(height: 28)
                            .background(
                                RoundedRectangle(cornerRadius: 7, style: .continuous)
                                    .fill(selected ? Color.accentColor : Color.primary.opacity(0.08))
                            )
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(10)
        }
    }

    // MARK: - Left Background Studio Sidebar (CleanShot X cs2-bg.png)

    private var backgroundSidebar: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 14) {
                Button {
                    session.updateBackground { $0.preset = .none }
                } label: {
                    Text("None")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(.white)
                        .frame(maxWidth: .infinity, minHeight: 32)
                        .background(RoundedRectangle(cornerRadius: 8, style: .continuous).fill(Color.white.opacity(0.11)))
                        .overlay(
                            RoundedRectangle(cornerRadius: 8, style: .continuous).strokeBorder(
                                session.state.background.preset == .none
                                    ? Color.accentColor : Color.white.opacity(0.12),
                                lineWidth: session.state.background.preset == .none ? 2 : 0.75)
                        )
                }
                .buttonStyle(.plain)

                VStack(alignment: .leading, spacing: 8) {
                    Text("Gradients")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.62))

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: 4),
                        spacing: 7
                    ) {
                        ForEach(AnnotateBackgroundPreset.gradients, id: \.self) { preset in
                            gradientTile(preset)
                        }
                    }
                }

                VStack(alignment: .leading, spacing: 8) {
                    Text("Plain color")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.62))

                    HStack(spacing: 7) {
                        ForEach(AnnotateColor.palette, id: \.self) { color in
                            let selected = session.state.background.preset == .solid(color)
                            Button {
                                session.updateBackground { $0.preset = .solid(color) }
                            } label: {
                                Circle()
                                    .fill(swiftColor(color))
                                    .frame(width: 19, height: 19)
                                    .overlay(
                                        Circle().strokeBorder(
                                            selected ? Color.accentColor : Color.white.opacity(0.22),
                                            lineWidth: selected ? 2.5 : 0.75)
                                    )
                            }
                            .buttonStyle(.plain)
                        }
                    }
                }

                if session.state.background.isEnabled {
                    Divider().overlay(Color.white.opacity(0.08))

                    VStack(alignment: .leading, spacing: 10) {
                        sidebarSlider(
                            title: "Padding",
                            value: Binding(
                                get: { session.state.background.padding },
                                set: { value in session.updateBackground { $0.padding = value } }),
                            range: 0...140)

                        sidebarSlider(
                            title: "Inset",
                            value: Binding(
                                get: { session.state.background.inset },
                                set: { value in session.updateBackground { $0.inset = value } }),
                            range: 0...32)

                        sidebarSlider(
                            title: "Shadow",
                            value: Binding(
                                get: { session.state.background.shadowRadius },
                                set: { value in session.updateBackground { $0.shadowRadius = value } }),
                            range: 0...56)

                        sidebarSlider(
                            title: "Corners",
                            value: Binding(
                                get: { session.state.background.cornerRadius },
                                set: { value in session.updateBackground { $0.cornerRadius = value } }),
                            range: 0...36)

                        HStack(alignment: .top, spacing: 14) {
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Alignment")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color.white.opacity(0.75))
                                alignmentGrid
                            }
                            VStack(alignment: .leading, spacing: 6) {
                                Text("Ratio")
                                    .font(.system(size: 11.5))
                                    .foregroundStyle(Color.white.opacity(0.75))
                                Menu {
                                    ForEach(AnnotateAspectRatio.allCases) { ratio in
                                        Button {
                                            session.updateBackground { $0.aspectRatio = ratio }
                                        } label: {
                                            Text(verbatim: ratio.label)
                                        }
                                    }
                                } label: {
                                    HStack {
                                        Text(verbatim: session.state.background.aspectRatio.label)
                                            .font(.system(size: 12, weight: .medium))
                                        Spacer()
                                        Image(systemName: "chevron.down")
                                            .font(.system(size: 8.5, weight: .bold))
                                            .foregroundStyle(Color.white.opacity(0.6))
                                    }
                                    .foregroundStyle(.white)
                                    .padding(.horizontal, 9)
                                    .frame(height: 26)
                                    .background(
                                        RoundedRectangle(cornerRadius: 7, style: .continuous)
                                            .fill(Color.white.opacity(0.11))
                                    )
                                }
                                .menuStyle(.borderlessButton)
                            }
                        }
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 224)
        .background(Color(white: 0.19))
    }

    private var alignmentGrid: some View {
        let rows: [[AnnotateAlignment]] = [
            [.topLeading, .top, .topTrailing],
            [.leading, .center, .trailing],
            [.bottomLeading, .bottom, .bottomTrailing]
        ]
        return VStack(spacing: 4) {
            ForEach(0..<3, id: \.self) { r in
                HStack(spacing: 4) {
                    ForEach(0..<3, id: \.self) { c in
                        let align = rows[r][c]
                        let selected = session.state.background.alignment == align
                        Button {
                            session.updateBackground { $0.alignment = align }
                        } label: {
                            RoundedRectangle(cornerRadius: 3, style: .continuous)
                                .fill(selected ? Color.accentColor : Color.white.opacity(0.14))
                                .frame(width: 16, height: 13)
                                .overlay(
                                    RoundedRectangle(cornerRadius: 3, style: .continuous)
                                        .strokeBorder(
                                            selected ? Color.white.opacity(0.75) : Color.white.opacity(0.12),
                                            lineWidth: 0.75)
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
            }
        }
    }

    private func gradientTile(_ preset: AnnotateBackgroundPreset) -> some View {
        let selected = session.state.background.preset == preset
        let stops = preset.gradientColors.map(swiftColor)
        return Button {
            session.updateBackground { $0.preset = preset }
        } label: {
            RoundedRectangle(cornerRadius: 8, style: .continuous)
                .fill(LinearGradient(colors: stops, startPoint: .topLeading, endPoint: .bottomTrailing))
                .aspectRatio(1, contentMode: .fit)
                .overlay(
                    RoundedRectangle(cornerRadius: 8, style: .continuous)
                        .strokeBorder(
                            selected ? Color.accentColor : Color.white.opacity(0.14),
                            lineWidth: selected ? 2.5 : 0.75)
                )
        }
        .buttonStyle(.plain)
    }

    private func sidebarSlider(
        title: LocalizedStringKey, value: Binding<CGFloat>, range: ClosedRange<CGFloat>
    ) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(title)
                    .font(.system(size: 11.5))
                    .foregroundStyle(Color.white.opacity(0.75))
                Spacer()
                Text(verbatim: "\(Int(round(value.wrappedValue)))")
                    .font(.system(size: 11).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.5))
            }
            Slider(value: value, in: range)
                .controlSize(.small)
        }
    }

    // MARK: - Studio Canvas + Inline Text Input

    private var canvasContainer: some View {
        GeometryReader { geo in
            ZStack(alignment: .topLeading) {
                AnnotateCanvasView(
                    session: session,
                    renderToken: session.renderToken,
                    onCommitTextIfNeeded: { session.commitPendingText() },
                    onBeginTextEdit: { origin, editingID, text in
                        session.beginTextEdit(at: origin, editingID: editingID, initialText: text)
                    }
                )

                if let textOrigin = session.pendingTextOrigin {
                    let viewPt = inlineTextViewPoint(for: textOrigin, in: geo.size)
                    TextField("Type text…", text: $session.pendingText)
                        .textFieldStyle(.plain)
                        .font(.system(size: max(14, session.toolDefaults[.text].fontSize * 0.76), weight: .semibold))
                        .foregroundStyle(swiftColor(session.toolDefaults[.text].color))
                        .padding(.horizontal, 10)
                        .padding(.vertical, 6)
                        .background(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .fill(Color.black.opacity(0.84))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 7, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 1.5)
                        )
                        .frame(width: 240)
                        .focused($isEditingText)
                        .onSubmit { session.commitPendingText() }
                        .position(
                            x: min(max(viewPt.x + 120, 130), max(130, geo.size.width - 130)),
                            y: min(max(viewPt.y, 26), max(26, geo.size.height - 26)))
                        .onAppear { isEditingText = true }
                }
            }
        }
    }

    // MARK: - Iconic CleanShot X Bottom Bar

    private var bottomBar: some View {
        HStack {
            HStack(spacing: 8) {
                Menu {
                    Button("Fit") { session.zoomMode = .fit }
                    Divider()
                    Button("50%") { session.zoomMode = .scale(0.5) }
                    Button("100%") { session.zoomMode = .scale(1.0) }
                    Button("150%") { session.zoomMode = .scale(1.5) }
                    Button("200%") { session.zoomMode = .scale(2.0) }
                } label: {
                    HStack(spacing: 4) {
                        Text(verbatim: session.zoomMode.label)
                            .font(.system(size: 12, weight: .medium).monospacedDigit())
                        Image(systemName: "chevron.down")
                            .font(.system(size: 8.5, weight: .bold))
                            .foregroundStyle(Color.white.opacity(0.65))
                    }
                    .foregroundStyle(Color.white.opacity(0.88))
                    .padding(.horizontal, 10)
                    .frame(height: 28)
                    .background(Capsule().fill(Color.white.opacity(0.10)))
                }
                .menuStyle(.borderlessButton)
                .fixedSize()

                Text(verbatim: "\(session.rendered.width) × \(session.rendered.height)")
                    .font(.system(size: 11.5).monospacedDigit())
                    .foregroundStyle(Color.white.opacity(0.45))

                if session.selectedItemID != nil {
                    Text("⌫ Delete · ⌘D Duplicate")
                        .font(.system(size: 11))
                        .foregroundStyle(Color.white.opacity(0.42))
                        .padding(.leading, 4)
                }
            }

            Spacer()

            HStack(spacing: 7) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.45))
                Text("Drag Me")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.84))
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.45))
            }
            .padding(.horizontal, 16)
            .frame(height: 30)
            .background(Capsule().fill(Color.white.opacity(0.08)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.12), lineWidth: 0.75))
            .onDrag {
                guard let url = makeDragURL() else { return NSItemProvider() }
                return NSItemProvider(object: url as NSURL)
            }
            .help(Text("Drag the annotated image into any app"))

            Spacer()

            HStack(spacing: 7) {
                bottomCircleButton(symbol: "square.and.arrow.up", label: "Share", action: onShare)
                bottomCircleButton(symbol: "pin.fill", label: "Pin to Screen", action: onPin)
                bottomCircleButton(symbol: "doc.on.doc", label: "Copy & Close (⌘C)") { onCopy(true) }
                bottomCircleButton(symbol: "text.viewfinder", label: "Copy Text", action: onCopyText)
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 46)
        .background(Color(white: 0.21))
    }

    private func bottomCircleButton(
        symbol: String, label: LocalizedStringKey, action: @escaping () -> Void
    ) -> some View {
        Button(action: action) {
            Image(systemName: symbol)
                .font(.system(size: 12.5, weight: .medium))
                .foregroundStyle(Color.white.opacity(0.88))
                .frame(width: 30, height: 30)
                .background(Circle().fill(Color.white.opacity(0.11)))
                .contentShape(Circle())
        }
        .buttonStyle(.plain)
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }

    private func inlineTextViewPoint(for imgPt: CGPoint, in container: CGSize) -> CGPoint {
        let imgSize = CGSize(width: session.rendered.width, height: session.rendered.height)
        guard imgSize.width > 0, imgSize.height > 0 else { return CGPoint(x: container.width / 2, y: container.height / 2) }
        let display: CGRect
        switch session.zoomMode {
        case .fit:
            let inset = CGRect(origin: .zero, size: container).insetBy(dx: 28, dy: 28)
            let scale = min(inset.width / imgSize.width, inset.height / imgSize.height, 1.0)
            let w = imgSize.width * scale
            let h = imgSize.height * scale
            display = CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
        case .scale(let factor):
            let backing = NSScreen.main?.backingScaleFactor ?? 2
            let w = (imgSize.width / backing) * factor
            let h = (imgSize.height / backing) * factor
            display = CGRect(x: (container.width - w) / 2, y: (container.height - h) / 2, width: w, height: h)
        }
        let scale = display.width / imgSize.width
        let cropOrigin = session.state.cropRect?.standardized.origin ?? .zero
        return CGPoint(
            x: display.minX + (imgPt.x - cropOrigin.x) * scale,
            y: display.minY + (imgPt.y - cropOrigin.y) * scale)
    }

    private func swiftColor(_ color: AnnotateColor) -> Color {
        Color(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

private extension AnnotateTool {
    var title: String {
        switch self {
        case .select: String(localized: "Select")
        case .arrow: String(localized: "Arrow")
        case .line: String(localized: "Line")
        case .rectangle: String(localized: "Rectangle")
        case .filledRectangle: String(localized: "Filled Rectangle")
        case .ellipse: String(localized: "Ellipse")
        case .freehand: String(localized: "Freehand")
        case .highlighter: String(localized: "Highlighter")
        case .text: String(localized: "Text")
        case .counter: String(localized: "Counter")
        case .redact: String(localized: "Blur & Redact")
        case .spotlight: String(localized: "Spotlight")
        case .crop: String(localized: "Crop")
        }
    }
}
