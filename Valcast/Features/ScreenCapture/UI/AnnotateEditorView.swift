import AppKit
import SwiftUI
import UniformTypeIdentifiers

/// CleanShot-parity screenshot editor with unified top toolbar, left Background Studio sidebar, and Drag Me bottom dock.
struct AnnotateEditorView: View {
    @Bindable var session: AnnotateSession
    let onCopy: (Bool) -> Void
    let onSave: () -> Void
    let onPin: () -> Void
    let onCopyText: () -> Void
    let onShare: () -> Void
    let makeDragURL: () -> URL?

    @State private var dragStartImagePoint: CGPoint?
    @State private var movingItemStartPoint: CGPoint?
    @State private var showsColorPopover = false
    @State private var showsStylePopover = false
    @State private var hoveredTool: AnnotateTool?
    @FocusState private var isEditingText: Bool

    private static let mainTools: [AnnotateTool] = [
        .select, .rectangle, .ellipse, .line, .arrow, .text, .redact, .highlighter, .counter, .freehand
    ]

    var body: some View {
        VStack(spacing: 0) {
            topToolbar
            Divider().overlay(Color.white.opacity(0.08))
            HStack(spacing: 0) {
                if session.showsBackgroundBar {
                    backgroundSidebar
                        .transition(.move(edge: .leading).combined(with: .opacity))
                    Divider().overlay(Color.white.opacity(0.08))
                }
                canvasArea
            }
            Divider().overlay(Color.white.opacity(0.08))
            bottomBar
        }
        .background(Color(white: 0.145))
        .animation(.easeOut(duration: 0.18), value: session.showsBackgroundBar)
    }

    // MARK: - Unified Single-Row Top Toolbar (clear of NSTitlebarView so every button clicks cleanly)

    private var topToolbar: some View {
        HStack(spacing: 8) {
            HStack(spacing: 6) {
                topIconPill(
                    symbol: "crop",
                    label: "Crop",
                    isActive: session.activeTool == .crop
                ) {
                    session.commitPendingText()
                    session.activeTool = session.activeTool == .crop ? .select : .crop
                    session.selectedItemID = nil
                }

                topIconPill(
                    symbol: "photo.on.rectangle.angled",
                    label: "Background",
                    isActive: session.showsBackgroundBar || session.state.background.isEnabled
                ) {
                    session.showsBackgroundBar.toggle()
                }
            }

            Spacer(minLength: 6)

            // Center frosted capsule tool strip.
            HStack(spacing: 2) {
                ForEach(Self.mainTools) { tool in
                    toolButton(tool)
                }
            }
            .padding(.horizontal, 5)
            .padding(.vertical, 3)
            .background(Capsule().fill(Color.white.opacity(0.09)))
            .overlay(Capsule().strokeBorder(Color.white.opacity(0.08), lineWidth: 0.5))

            // Compact inline Color & Style popovers (per-tool persistent defaults!).
            if session.activeTool != .select && session.activeTool != .crop {
                HStack(spacing: 6) {
                    if session.activeTool == .redact {
                        redactModeInlinePills
                    } else {
                        colorDropdownPill
                    }
                    styleDropdownPill
                }
            }

            HStack(spacing: 4) {
                topIconPill(symbol: "arrow.uturn.backward", label: "Undo", disabled: !session.history.canUndo) {
                    session.undo()
                }
                topIconPill(symbol: "arrow.uturn.forward", label: "Redo", disabled: !session.history.canRedo) {
                    session.redo()
                }
            }

            Spacer(minLength: 6)

            HStack(spacing: 8) {
                Button(action: onSave) {
                    Text("Save")
                        .font(.system(size: 12.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.92))
                        .padding(.horizontal, 14)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.white.opacity(0.14)))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(Text("Save (⌘S)"))

                Button { onCopy(true) } label: {
                    Text("Done")
                        .font(.system(size: 12.5, weight: .semibold))
                        .foregroundStyle(.white)
                        .padding(.horizontal, 16)
                        .frame(height: 30)
                        .background(Capsule().fill(Color.accentColor))
                        .contentShape(Capsule())
                }
                .buttonStyle(.plain)
                .help(Text("Copy & Close (⌘C)"))
            }
        }
        .padding(.horizontal, 14)
        .frame(height: 48)
        .background(Color(white: 0.21))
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
                        .frame(height: 24)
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
                .font(.system(size: 13.5, weight: active ? .semibold : .regular))
                .foregroundStyle(active ? Color.white : Color.white.opacity(hovered ? 0.98 : 0.84))
                .frame(width: 34, height: 30)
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
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(
                    disabled
                        ? Color.white.opacity(0.28)
                        : (isActive ? .white : Color.white.opacity(0.88))
                )
                .frame(width: 32, height: 30)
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
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Capsule().fill(Color.white.opacity(0.11)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showsColorPopover, arrowEdge: .bottom) {
            colorPopoverContent
        }
    }

    private var colorPopoverContent: some View {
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
                        .frame(width: 20, height: 20)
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

    private var styleDropdownPill: some View {
        Button { showsStylePopover.toggle() } label: {
            HStack(spacing: 4) {
                Image(systemName: stylePillSymbol)
                    .font(.system(size: 11.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.9))
                Image(systemName: "chevron.down")
                    .font(.system(size: 8.5, weight: .bold))
                    .foregroundStyle(Color.white.opacity(0.7))
            }
            .padding(.horizontal, 9)
            .frame(height: 30)
            .background(Capsule().fill(Color.white.opacity(0.11)))
            .contentShape(Capsule())
        }
        .buttonStyle(.plain)
        .popover(isPresented: $showsStylePopover, arrowEdge: .bottom) {
            stylePopoverContent
        }
    }

    private var stylePillSymbol: String {
        switch session.activeTool {
        case .text: "textformat.size"
        case .redact: "slider.horizontal.3"
        case .counter: "1.circle"
        default: "lineweight"
        }
    }

    private var stylePopoverContent: some View {
        VStack(alignment: .leading, spacing: 10) {
            switch session.activeTool {
            case .arrow, .line, .rectangle, .ellipse, .freehand, .highlighter:
                HStack(spacing: 8) {
                    let widths: [CGFloat] = session.activeTool == .highlighter
                        ? [14, 22, 32] : [2, 4, 7, 12]
                    ForEach(widths, id: \.self) { width in
                        let selected = abs(session.activeStyle.strokeWidth - width) < 0.5
                        Button {
                            var style = session.activeStyle
                            style.strokeWidth = width
                            session.activeStyle = style
                        } label: {
                            Circle()
                                .fill(selected ? Color.accentColor : Color.primary.opacity(0.65))
                                .frame(width: min(max(width + 4, 7), 18), height: min(max(width + 4, 7), 18))
                                .frame(width: 26, height: 26)
                                .background(
                                    Circle().fill(selected ? Color.accentColor.opacity(0.22) : Color.primary.opacity(0.08))
                                )
                        }
                        .buttonStyle(.plain)
                    }
                }
                if session.activeTool == .rectangle || session.activeTool == .ellipse {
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

            case .text:
                HStack(spacing: 8) {
                    Text("Size")
                        .font(.system(size: 12))
                    Slider(
                        value: Binding(
                            get: { session.activeStyle.fontSize },
                            set: { value in
                                var style = session.activeStyle
                                style.fontSize = value
                                session.activeStyle = style
                            }),
                        in: 14...48, step: 2
                    )
                    .frame(width: 120)
                }
                Toggle("Pill", isOn: Binding(
                    get: { session.activeStyle.textBackground },
                    set: { value in
                        var style = session.activeStyle
                        style.textBackground = value
                        session.activeStyle = style
                    }
                ))
                .toggleStyle(.checkbox)

            case .counter:
                HStack {
                    Text(verbatim: "#\(session.state.nextCounter)")
                        .font(.system(size: 12, weight: .semibold).monospacedDigit())
                    Spacer()
                    Button("Reset") {
                        session.history.commit { $0.nextCounter = 1 }
                    }
                }
                .frame(width: 140)

            case .redact:
                Picker(selection: Binding(
                    get: { session.activeStyle.redactMode },
                    set: { value in
                        var style = session.activeStyle
                        style.redactMode = value
                        session.activeStyle = style
                    }
                )) {
                    Text("Pixelate").tag(AnnotateRedactMode.pixelate)
                    Text("Blur").tag(AnnotateRedactMode.blur)
                    Text("Solid").tag(AnnotateRedactMode.solid)
                } label: {
                    EmptyView()
                }
                .labelsHidden()
                .pickerStyle(.segmented)
                .frame(width: 196)

                if session.activeStyle.redactMode != .solid {
                    HStack(spacing: 8) {
                        Text("Strength")
                            .font(.system(size: 12))
                        Slider(
                            value: Binding(
                                get: { session.activeStyle.redactIntensity },
                                set: { value in
                                    var style = session.activeStyle
                                    style.redactIntensity = value
                                    session.activeStyle = style
                                }),
                            in: 8...44
                        )
                        .frame(width: 120)
                    }
                }

            default:
                EmptyView()
            }
        }
        .padding(12)
    }

    // MARK: - Left Background Studio Sidebar (CleanShot X layout)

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
                    Text("Background")
                        .font(.system(size: 11.5, weight: .medium))
                        .foregroundStyle(Color.white.opacity(0.62))

                    LazyVGrid(
                        columns: Array(repeating: GridItem(.flexible(), spacing: 8), count: 5),
                        spacing: 8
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
                                    .frame(width: 18, height: 18)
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
                            range: 16...140)

                        sidebarSlider(
                            title: "Corners",
                            value: Binding(
                                get: { session.state.background.cornerRadius },
                                set: { value in session.updateBackground { $0.cornerRadius = value } }),
                            range: 0...32)

                        sidebarSlider(
                            title: "Shadow",
                            value: Binding(
                                get: { session.state.background.shadowRadius },
                                set: { value in session.updateBackground { $0.shadowRadius = value } }),
                            range: 0...56)

                        Picker(selection: Binding(
                            get: { session.state.background.aspectRatio },
                            set: { value in session.updateBackground { $0.aspectRatio = value } }
                        )) {
                            ForEach(AnnotateAspectRatio.allCases) { ratio in
                                Text(verbatim: ratio.label).tag(ratio)
                            }
                        } label: {
                            EmptyView()
                        }
                        .labelsHidden()
                        .pickerStyle(.segmented)
                    }
                }
            }
            .padding(14)
        }
        .frame(width: 224)
        .background(Color(white: 0.19))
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

    // MARK: - Studio Canvas

    private var canvasArea: some View {
        GeometryReader { geo in
            let rendered = session.rendered
            let imgSize = CGSize(width: rendered.width, height: rendered.height)
            let fitRect = fittedRect(imageSize: imgSize, in: geo.size.insetBy(dx: 28, dy: 28))
            let displayRect = zoomedRect(fitRect: fitRect, imageSize: imgSize, in: geo.size)

            ZStack(alignment: .topLeading) {
                Color(white: 0.145)
                    .contentShape(Rectangle())
                    .onTapGesture {
                        session.commitPendingText()
                        session.selectedItemID = nil
                    }

                Image(decorative: rendered, scale: 1)
                    .resizable()
                    .interpolation(.high)
                    .frame(width: displayRect.width, height: displayRect.height)
                    .shadow(color: .black.opacity(0.45), radius: 18, y: 6)
                    .position(x: displayRect.midX, y: displayRect.midY)

                if let selectedID = session.selectedItemID,
                    let item = session.state.items.first(where: { $0.id == selectedID }),
                    let selRect = viewRect(forImageRect: item.bounds, displayRect: displayRect)
                {
                    Rectangle()
                        .strokeBorder(
                            Color.accentColor,
                            style: StrokeStyle(lineWidth: 1.5, dash: [5, 3]))
                        .frame(width: max(selRect.width + 8, 16), height: max(selRect.height + 8, 16))
                        .position(x: selRect.midX, y: selRect.midY)
                        .allowsHitTesting(false)
                }

                if let crop = session.draftCropRect?.standardized,
                    let cropViewRect = viewRect(forImageRect: crop, displayRect: displayRect)
                {
                    Rectangle()
                        .strokeBorder(Color.white, lineWidth: 1.5)
                        .background(Color.accentColor.opacity(0.14))
                        .frame(width: cropViewRect.width, height: cropViewRect.height)
                        .position(x: cropViewRect.midX, y: cropViewRect.midY)
                        .allowsHitTesting(false)
                }

                if session.activeTool == .crop && (session.draftCropRect != nil || session.state.cropRect != nil) {
                    HStack(spacing: 8) {
                        if session.draftCropRect != nil {
                            Button("Apply Crop") { session.applyCrop() }
                                .buttonStyle(.borderedProminent)
                                .controlSize(.small)
                        }
                        Button("Reset") { session.resetCrop() }
                            .buttonStyle(.bordered)
                            .controlSize(.small)
                    }
                    .padding(8)
                    .background(Capsule().fill(Color(white: 0.18).opacity(0.95)))
                    .overlay(Capsule().strokeBorder(Color.white.opacity(0.14), lineWidth: 0.5))
                    .shadow(color: .black.opacity(0.35), radius: 10, y: 4)
                    .position(x: geo.size.width / 2, y: geo.size.height - 28)
                }

                if let textOrigin = session.pendingTextOrigin,
                    let viewPt = viewPoint(forImagePoint: textOrigin, displayRect: displayRect)
                {
                    TextField("Type text…", text: $session.pendingText)
                        .textFieldStyle(.plain)
                        .font(.system(size: max(14, session.toolDefaults[.text].fontSize * 0.72), weight: .semibold))
                        .foregroundStyle(swiftColor(session.toolDefaults[.text].color))
                        .padding(.horizontal, 8)
                        .padding(.vertical, 5)
                        .background(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .fill(Color.black.opacity(0.82))
                        )
                        .overlay(
                            RoundedRectangle(cornerRadius: 6, style: .continuous)
                                .strokeBorder(Color.accentColor, lineWidth: 1.5)
                        )
                        .frame(width: 220)
                        .focused($isEditingText)
                        .onSubmit { session.commitPendingText() }
                        .position(x: min(max(viewPt.x + 110, 120), geo.size.width - 120),
                            y: min(max(viewPt.y, 24), geo.size.height - 24))
                        .onAppear { isEditingText = true }
                }
            }
            .gesture(canvasDragGesture(displayRect: displayRect))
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
                    .foregroundStyle(Color.white.opacity(0.42))
            }

            Spacer()

            // Iconic CleanShot X "≡ Drag Me ≡" draggable export handle.
            HStack(spacing: 7) {
                Image(systemName: "line.3.horizontal")
                    .font(.system(size: 10, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.45))
                Text("Drag Me")
                    .font(.system(size: 12.5, weight: .medium))
                    .foregroundStyle(Color.white.opacity(0.82))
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
                bottomCircleButton(symbol: "doc.on.doc", label: "Copy") { onCopy(false) }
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
        }
        .buttonStyle(.plain)
        .help(Text(label))
        .accessibilityLabel(Text(label))
    }

    // MARK: - Pointer & Coordinate Mapping

    private func canvasDragGesture(displayRect: CGRect) -> some Gesture {
        DragGesture(minimumDistance: 0)
            .onChanged { value in
                guard let imgPt = imagePoint(forViewPoint: value.location, displayRect: displayRect) else { return }
                let startPt = dragStartImagePoint ?? {
                    dragStartImagePoint = imgPt
                    session.commitPendingText()
                    return imgPt
                }()
                let shift = NSEvent.modifierFlags.contains(.shift)

                switch session.activeTool {
                case .select:
                    if movingItemStartPoint == nil {
                        let hit = session.state.items.reversed().first { $0.hitTest(point: imgPt, tolerance: 14) }
                        session.selectedItemID = hit?.id
                        movingItemStartPoint = imgPt
                    } else if let selectedID = session.selectedItemID,
                        let prev = movingItemStartPoint,
                        let index = session.state.items.firstIndex(where: { $0.id == selectedID })
                    {
                        let delta = CGSize(width: imgPt.x - prev.x, height: imgPt.y - prev.y)
                        var items = session.history.current.items
                        items[index] = items[index].translated(by: delta)
                        session.draftItem = items[index]
                        session.rerender()
                    }
                case .crop:
                    session.draftCropRect = CGRect(
                        x: min(startPt.x, imgPt.x), y: min(startPt.y, imgPt.y),
                        width: abs(imgPt.x - startPt.x), height: abs(imgPt.y - startPt.y))
                case .arrow, .line, .rectangle, .ellipse, .redact:
                    session.draftItem = makeDragItem(
                        tool: session.activeTool, start: startPt, current: imgPt, shift: shift)
                    session.rerender()
                case .freehand, .highlighter:
                    var points: [CGPoint]
                    if case .freehand(let existing, _, _, _) = session.draftItem?.kind {
                        points = existing
                    } else {
                        points = [startPt]
                    }
                    if hypot(imgPt.x - (points.last?.x ?? 0), imgPt.y - (points.last?.y ?? 0)) >= 2 {
                        points.append(imgPt)
                    }
                    let style = session.activeStyle
                    session.draftItem = AnnotateItem(kind: .freehand(
                        points: points, strokeWidth: style.strokeWidth,
                        color: style.color, isHighlighter: session.activeTool == .highlighter))
                    session.rerender()
                case .text, .counter:
                    break
                }
            }
            .onEnded { value in
                defer {
                    dragStartImagePoint = nil
                    movingItemStartPoint = nil
                }
                guard let imgPt = imagePoint(forViewPoint: value.location, displayRect: displayRect) else {
                    session.draftItem = nil
                    session.rerender()
                    return
                }
                let startPt = dragStartImagePoint ?? imgPt
                let shift = NSEvent.modifierFlags.contains(.shift)

                switch session.activeTool {
                case .select:
                    if let prev = movingItemStartPoint {
                        let delta = CGSize(width: imgPt.x - prev.x, height: imgPt.y - prev.y)
                        session.draftItem = nil
                        session.translateSelected(by: delta)
                    }
                case .crop:
                    break
                case .counter:
                    let style = session.toolDefaults[.counter]
                    session.commitItem(
                        AnnotateItem(kind: .counter(
                            center: imgPt, number: session.state.nextCounter,
                            radius: 16, color: style.color)),
                        incrementCounter: true)
                case .text:
                    session.pendingTextOrigin = imgPt
                    session.pendingText = ""
                case .arrow, .line, .rectangle, .ellipse, .redact:
                    if hypot(imgPt.x - startPt.x, imgPt.y - startPt.y) >= 4 {
                        session.commitItem(makeDragItem(
                            tool: session.activeTool, start: startPt, current: imgPt, shift: shift))
                    } else {
                        session.draftItem = nil
                        session.rerender()
                    }
                case .freehand, .highlighter:
                    if let draft = session.draftItem {
                        session.commitItem(draft)
                    }
                }
            }
    }

    private func makeDragItem(
        tool: AnnotateTool, start: CGPoint, current: CGPoint, shift: Bool
    ) -> AnnotateItem {
        let style = session.activeStyle
        switch tool {
        case .arrow:
            let end = shift ? AnnotateItem.snappedEnd(from: start, to: current) : current
            return AnnotateItem(kind: .arrow(
                start: start, end: end, strokeWidth: style.strokeWidth, color: style.color))
        case .line:
            let end = shift ? AnnotateItem.snappedEnd(from: start, to: current) : current
            return AnnotateItem(kind: .line(
                start: start, end: end, strokeWidth: style.strokeWidth, color: style.color))
        case .rectangle:
            return AnnotateItem(kind: .rectangle(
                rect: makeRect(from: start, to: current, square: shift),
                strokeWidth: style.strokeWidth, color: style.color, filled: style.filled))
        case .ellipse:
            return AnnotateItem(kind: .ellipse(
                rect: makeRect(from: start, to: current, square: shift),
                strokeWidth: style.strokeWidth, color: style.color, filled: style.filled))
        case .redact:
            return AnnotateItem(kind: .redact(
                rect: makeRect(from: start, to: current, square: shift),
                mode: style.redactMode, intensity: style.redactIntensity))
        default:
            return AnnotateItem(kind: .line(
                start: start, end: current, strokeWidth: style.strokeWidth, color: style.color))
        }
    }

    private func makeRect(from start: CGPoint, to current: CGPoint, square: Bool) -> CGRect {
        var dx = current.x - start.x
        var dy = current.y - start.y
        if square {
            let side = max(abs(dx), abs(dy))
            dx = dx >= 0 ? side : -side
            dy = dy >= 0 ? side : -side
        }
        return CGRect(
            x: min(start.x, start.x + dx), y: min(start.y, start.y + dy),
            width: abs(dx), height: abs(dy))
    }

    private func fittedRect(imageSize: CGSize, in bounds: CGSize) -> CGRect {
        guard imageSize.width > 0, imageSize.height > 0, bounds.width > 0, bounds.height > 0 else {
            return .zero
        }
        let scale = min(bounds.width / imageSize.width, bounds.height / imageSize.height, 1.0)
        let w = imageSize.width * scale
        let h = imageSize.height * scale
        return CGRect(
            x: (bounds.width - w) / 2 + 28,
            y: (bounds.height - h) / 2 + 28,
            width: w, height: h)
    }

    private func zoomedRect(fitRect: CGRect, imageSize: CGSize, in container: CGSize) -> CGRect {
        switch session.zoomMode {
        case .fit:
            return fitRect
        case .scale(let factor):
            let backing = NSScreen.main?.backingScaleFactor ?? 2
            let w = (imageSize.width / backing) * factor
            let h = (imageSize.height / backing) * factor
            return CGRect(
                x: (container.width - w) / 2,
                y: (container.height - h) / 2,
                width: w, height: h)
        }
    }

    private func contentTransform(displayRect: CGRect) -> (origin: CGPoint, scale: CGFloat) {
        let renderedSize = CGSize(width: session.rendered.width, height: session.rendered.height)
        guard renderedSize.width > 0, renderedSize.height > 0 else { return (.zero, 1) }
        let displayScale = displayRect.width / renderedSize.width
        let cropOrigin = session.state.cropRect?.standardized.origin ?? .zero
        if session.state.background.isEnabled {
            let croppedSize: CGSize = {
                if let crop = session.state.cropRect?.standardized, crop.width >= 4, crop.height >= 4 {
                    return crop.size
                }
                return CGSize(width: session.source.width, height: session.source.height)
            }()
            let layout = session.state.background.layout(for: croppedSize)
            let imageOriginInView = CGPoint(
                x: displayRect.minX + layout.imageRect.minX * displayScale - cropOrigin.x * displayScale,
                y: displayRect.minY + layout.imageRect.minY * displayScale - cropOrigin.y * displayScale)
            return (imageOriginInView, displayScale)
        }
        let imageOriginInView = CGPoint(
            x: displayRect.minX - cropOrigin.x * displayScale,
            y: displayRect.minY - cropOrigin.y * displayScale)
        return (imageOriginInView, displayScale)
    }

    private func imagePoint(forViewPoint pt: CGPoint, displayRect: CGRect) -> CGPoint? {
        let (origin, scale) = contentTransform(displayRect: displayRect)
        guard scale > 0 else { return nil }
        return CGPoint(x: (pt.x - origin.x) / scale, y: (pt.y - origin.y) / scale)
    }

    private func viewPoint(forImagePoint pt: CGPoint, displayRect: CGRect) -> CGPoint? {
        let (origin, scale) = contentTransform(displayRect: displayRect)
        return CGPoint(x: origin.x + pt.x * scale, y: origin.y + pt.y * scale)
    }

    private func viewRect(forImageRect rect: CGRect, displayRect: CGRect) -> CGRect? {
        let (origin, scale) = contentTransform(displayRect: displayRect)
        return CGRect(
            x: origin.x + rect.minX * scale, y: origin.y + rect.minY * scale,
            width: rect.width * scale, height: rect.height * scale)
    }

    private func swiftColor(_ color: AnnotateColor) -> Color {
        Color(.sRGB, red: color.red, green: color.green, blue: color.blue, opacity: color.alpha)
    }
}

private extension CGSize {
    func insetBy(dx: CGFloat, dy: CGFloat) -> CGSize {
        CGSize(width: max(width - dx * 2, 1), height: max(height - dy * 2, 1))
    }
}

private extension AnnotateTool {
    var title: String {
        switch self {
        case .select: String(localized: "Select")
        case .arrow: String(localized: "Arrow")
        case .line: String(localized: "Line")
        case .rectangle: String(localized: "Rectangle")
        case .ellipse: String(localized: "Ellipse")
        case .freehand: String(localized: "Pen")
        case .highlighter: String(localized: "Highlighter")
        case .text: String(localized: "Text")
        case .counter: String(localized: "Counter")
        case .redact: String(localized: "Redact")
        case .crop: String(localized: "Crop")
        }
    }
}
