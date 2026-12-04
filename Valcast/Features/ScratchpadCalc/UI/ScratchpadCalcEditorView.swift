import AppKit
import SwiftUI

struct ScratchpadCalcEditorView: NSViewRepresentable {
    let text: String
    let epoch: Int
    let fontSize: Double
    let compact: Bool
    let result: ScratchpadSheetResult
    let copiedLineIndex: Int?
    let onTextChange: (String) -> Void
    let onCopyLine: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTextChange: onTextChange, onCopyLine: onCopyLine)
    }

    func makeNSView(context: Context) -> ScratchpadCalcSplitView {
        let splitView = ScratchpadCalcSplitView(compact: compact)
        splitView.textView.delegate = context.coordinator
        splitView.resultsView.onCopyLine = { [weak coordinator = context.coordinator] line in
            coordinator?.onCopyLine(line)
        }
        context.coordinator.splitView = splitView
        context.coordinator.syncFromSwiftUI(
            text: text, epoch: epoch, fontSize: fontSize,
            result: result, copiedLineIndex: copiedLineIndex)
        return splitView
    }

    func updateNSView(_ nsView: ScratchpadCalcSplitView, context: Context) {
        context.coordinator.onTextChange = onTextChange
        context.coordinator.onCopyLine = onCopyLine
        context.coordinator.syncFromSwiftUI(
            text: text, epoch: epoch, fontSize: fontSize,
            result: result, copiedLineIndex: copiedLineIndex)
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var onTextChange: (String) -> Void
        var onCopyLine: (Int) -> Void
        weak var splitView: ScratchpadCalcSplitView?

        private var lastEpoch = -1
        private var lastFontSize: Double = 0
        private var isApplyingProgrammaticChange = false
        private var lastResult: ScratchpadSheetResult = .empty

        init(onTextChange: @escaping (String) -> Void, onCopyLine: @escaping (Int) -> Void) {
            self.onTextChange = onTextChange
            self.onCopyLine = onCopyLine
        }

        func syncFromSwiftUI(
            text: String,
            epoch: Int,
            fontSize: Double,
            result: ScratchpadSheetResult,
            copiedLineIndex: Int?
        ) {
            guard let splitView else { return }
            let textView = splitView.textView
            let fontChanged = abs(fontSize - lastFontSize) > 0.01
            let epochChanged = epoch != lastEpoch

            if epochChanged || (textView.string != text && !textView.hasMarkedText()) {
                isApplyingProgrammaticChange = true
                let selected = textView.selectedRange()
                textView.string = text
                splitView.invalidateStyling()
                if !epochChanged {
                    let maxLen = (text as NSString).length
                    let clampedLoc = min(selected.location, maxLen)
                    let clampedLen = min(selected.length, maxLen - clampedLoc)
                    textView.setSelectedRange(NSRange(location: clampedLoc, length: clampedLen))
                }
                isApplyingProgrammaticChange = false
                lastEpoch = epoch
            }

            if fontChanged {
                lastFontSize = fontSize
                splitView.applyFontSize(CGFloat(fontSize))
            }

            let spansChanged = result != lastResult || fontChanged || epochChanged
            lastResult = result
            if spansChanged && !textView.hasMarkedText() {
                splitView.applySyntaxHighlighting(result: result, fontSize: CGFloat(fontSize))
            }

            splitView.updateResults(result: result, copiedLineIndex: copiedLineIndex)
        }

        func textView(
            _ textView: NSTextView,
            shouldChangeTextIn affectedCharRange: NSRange,
            replacementString: String?
        ) -> Bool {
            // Invalidate cached line styles on paste, replace, or multi-char edits so attributes never drop.
            if affectedCharRange.length > 0 || (replacementString?.count ?? 0) > 1 {
                splitView?.invalidateStyling()
            }
            return true
        }

        func textDidChange(_ notification: Notification) {
            guard !isApplyingProgrammaticChange, let textView = splitView?.textView else { return }
            if textView.undoManager?.isUndoing == true || textView.undoManager?.isRedoing == true {
                splitView?.invalidateStyling()
            }
            onTextChange(textView.string)
            splitView?.layoutNow()
        }

        func textView(_ textView: NSTextView, doCommandBy commandSelector: Selector) -> Bool {
            if commandSelector == #selector(NSResponder.insertTab(_:)) {
                textView.insertText("  ", replacementRange: textView.selectedRange())
                return true
            }
            return false
        }
    }
}

/// Borderless single-scroll canvas: syntax-colored expressions left, right-aligned answers right.
@MainActor
final class ScratchpadCalcSplitView: NSView {
    private let scrollView = NSScrollView()
    private let documentView = ScratchpadDocumentView()
    let textView: NSTextView
    let resultsView = ScratchpadResultsColumnView()

    private let layoutManager = NSLayoutManager()
    private let textStorage = NSTextStorage()
    private let textContainer = NSTextContainer()
    private let compact: Bool

    private var currentFontSize: CGFloat = 15
    private var lastResult: ScratchpadSheetResult = .empty
    private var styledLines: [StyledLine] = []
    private var frameObserver: NotificationToken?

    init(compact: Bool) {
        self.compact = compact
        textStorage.addLayoutManager(layoutManager)
        textContainer.widthTracksTextView = true
        textContainer.heightTracksTextView = false
        textContainer.lineFragmentPadding = 0
        layoutManager.addTextContainer(textContainer)
        textView = NSTextView(frame: .zero, textContainer: textContainer)
        super.init(frame: .zero)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

    private var horizontalPad: CGFloat { compact ? 20 : 38 }
    private var topPad: CGFloat { compact ? 12 : 18 }

    private func setup() {
        scrollView.hasVerticalScroller = true
        scrollView.hasHorizontalScroller = false
        scrollView.autohidesScrollers = true
        scrollView.drawsBackground = false
        scrollView.borderType = .noBorder
        scrollView.scrollerStyle = .overlay
        scrollView.documentView = documentView

        textView.drawsBackground = false
        textView.isRichText = false
        textView.isEditable = true
        textView.isSelectable = true
        textView.allowsUndo = true
        textView.isAutomaticQuoteSubstitutionEnabled = false
        textView.isAutomaticDashSubstitutionEnabled = false
        textView.isAutomaticSpellingCorrectionEnabled = false
        textView.isAutomaticTextReplacementEnabled = false
        textView.isVerticallyResizable = false
        textView.isHorizontallyResizable = false
        textView.textContainerInset = NSSize(width: horizontalPad, height: topPad)
        updateCaretAppearance()

        documentView.addSubview(textView)
        documentView.addSubview(resultsView)

        addSubview(scrollView)

        resultsView.layoutManager = layoutManager
        resultsView.textStorage = textStorage
        resultsView.textView = textView
        resultsView.rightPad = horizontalPad

        frameObserver = NotificationToken(
            NotificationCenter.default.addObserver(
                forName: NSView.frameDidChangeNotification,
                object: scrollView.contentView,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.layoutSplit() }
            },
            center: .default
        )
        scrollView.contentView.postsFrameChangedNotifications = true
        applyFontSize(15)
    }

    override func layout() {
        super.layout()
        scrollView.frame = bounds
        layoutSplit()
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        updateCaretAppearance()
        styledLines.removeAll()
        applySyntaxHighlighting(result: lastResult, fontSize: currentFontSize)
        resultsView.needsDisplay = true
    }

    private func updateCaretAppearance() {
        let isDark = effectiveAppearance.isDark
        textView.insertionPointColor = isDark
            ? NSColor.white.withAlphaComponent(0.82)
            : NSColor.black.withAlphaComponent(0.75)
    }

    func applyFontSize(_ size: CGFloat) {
        currentFontSize = size
        let baseFont = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let style = makeParagraphStyle(fontSize: size)
        let isDark = effectiveAppearance.isDark
        let baseColor = SyntaxPalette.baseTextColor(isDark: isDark)
        textView.font = baseFont
        textView.defaultParagraphStyle = style
        textView.typingAttributes = [
            .font: baseFont,
            .foregroundColor: baseColor,
            .paragraphStyle: style
        ]
        resultsView.fontSize = size
        styledLines = []
        relayoutDocumentHeight()
    }

    /// Restyles only lines whose text or spans changed, so a keystroke never relayouts the sheet.
    func applySyntaxHighlighting(result: ScratchpadSheetResult, fontSize: CGFloat) {
        lastResult = result
        let fullLength = textStorage.length
        guard fullLength > 0 else {
            styledLines = []
            return
        }

        let text = textStorage.string as NSString
        var lineRanges: [NSRange] = []
        lineRanges.reserveCapacity(result.lines.count)
        var offset = 0
        while offset < fullLength {
            let range = text.lineRange(for: NSRange(location: offset, length: 0))
            lineRanges.append(range)
            let next = NSMaxRange(range)
            if next <= offset { break }
            offset = next
        }
        var spansByLine = [[ScratchpadSyntaxSpan]](repeating: [], count: lineRanges.count)
        for line in result.lines where line.lineIndex < lineRanges.count {
            spansByLine[line.lineIndex] = line.spans
        }

        let palette = SyntaxPalette(
            fontSize: fontSize,
            style: makeParagraphStyle(fontSize: fontSize),
            isDark: effectiveAppearance.isDark)
        var nextStyled: [StyledLine] = []
        nextStyled.reserveCapacity(lineRanges.count)
        var began = false
        for (index, range) in lineRanges.enumerated() {
            let lineText = text.substring(with: range)
            let styled = StyledLine(text: lineText, spans: spansByLine[index])
            nextStyled.append(styled)
            if index < styledLines.count, styledLines[index] == styled { continue }
            if !began {
                textStorage.beginEditing()
                began = true
            }
            palette.apply(styled.spans, lineText: lineText, lineRange: range, to: textStorage)
        }
        if began { textStorage.endEditing() }
        styledLines = nextStyled
        if began { relayoutDocumentHeight() }
    }

    func updateResults(result: ScratchpadSheetResult, copiedLineIndex: Int?) {
        lastResult = result
        resultsView.update(result: result, copiedLineIndex: copiedLineIndex)
        relayoutDocumentHeight()
    }

    /// Replacing the whole string drops every attribute, so no line may be skipped as unchanged.
    func invalidateStyling() {
        styledLines = []
    }

    /// Coalesced into the next layout pass; typing calls `layoutNow()` so the caret can scroll.
    func relayoutDocumentHeight() {
        needsLayout = true
    }

    func layoutNow() {
        layoutSplit()
    }

    private func layoutSplit() {
        let viewport = scrollView.contentView.bounds.size
        guard viewport.width > 100 else { return }
        let resultsWidth = min(max(viewport.width * 0.36, 150), 255)
        let editorWidth = max(140, viewport.width - resultsWidth)

        textContainer.containerSize = NSSize(
            width: max(80, editorWidth - textView.textContainerInset.width - 10),
            height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        let contentHeight = max(
            viewport.height,
            ceil(used.height + textView.textContainerInset.height * 2 + 56))

        documentView.frame = NSRect(x: 0, y: 0, width: viewport.width, height: contentHeight)
        textView.frame = NSRect(x: 0, y: 0, width: editorWidth, height: contentHeight)
        resultsView.frame = NSRect(
            x: editorWidth, y: 0, width: resultsWidth, height: contentHeight)
        resultsView.needsDisplay = true
    }

    private func makeParagraphStyle(fontSize: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = max(7.5, fontSize * 0.50)
        return style
    }
}

/// One logical line's first fragment, and the baseline its glyphs sit on.
private struct ScratchpadLineBox {
    let rect: NSRect
    let baseline: CGFloat
}

private struct StyledLine: Equatable {
    let text: String
    let spans: [ScratchpadSyntaxSpan]
}

/// Numi-matched monospace palette built once per restyle pass instead of once per line.
@MainActor
private struct SyntaxPalette {
    private static let blueKeywords: Set<String> = [
        "sum", "total", "avg", "average", "prev", "pi", "tau", "phi",
        "now", "today", "tomorrow", "yesterday"
    ]

    let base: [NSAttributedString.Key: Any]
    let commentFont: NSFont
    let isDark: Bool

    init(fontSize: CGFloat, style: NSParagraphStyle, isDark: Bool) {
        self.isDark = isDark
        let baseFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        base = [
            .font: baseFont,
            .foregroundColor: Self.baseTextColor(isDark: isDark),
            .paragraphStyle: style
        ]
        commentFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
    }

    static func baseTextColor(isDark: Bool) -> NSColor {
        isDark
            ? NSColor(srgbRed: 0.918, green: 0.925, blue: 0.937, alpha: 1)
            : NSColor(srgbRed: 0.110, green: 0.122, blue: 0.149, alpha: 1)
    }

    func apply(
        _ spans: [ScratchpadSyntaxSpan],
        lineText: String,
        lineRange: NSRange,
        to storage: NSTextStorage
    ) {
        storage.setAttributes(base, range: lineRange)
        let nsLine = lineText as NSString
        for span in spans {
            let location = lineRange.location + span.utf16Range.location
            let length = span.utf16Range.length
            guard length > 0, location >= lineRange.location, location + length <= NSMaxRange(lineRange)
            else { continue }
            let range = NSRange(location: location, length: length)
            switch span.kind {
            case .heading:
                storage.addAttribute(.foregroundColor, value: headingColor, range: range)
            case .comment:
                storage.addAttributes([.font: commentFont, .foregroundColor: commentColor], range: range)
            case .variableDeclaration, .variableReference, .function:
                storage.addAttribute(.foregroundColor, value: accentBlueColor, range: range)
            case .keyword:
                let word = nsLine.substring(with: span.utf16Range).lowercased()
                if Self.blueKeywords.contains(word) {
                    storage.addAttribute(.foregroundColor, value: accentBlueColor, range: range)
                }
            case .color:
                storage.addAttribute(.foregroundColor, value: NSColor.systemPink, range: range)
            case .number, .unit, .currency, .operator, .prose:
                break
            }
        }
    }

    private var headingColor: NSColor {
        isDark
            ? NSColor(srgbRed: 0.910, green: 0.710, blue: 0.275, alpha: 1)
            : NSColor(srgbRed: 0.722, green: 0.463, blue: 0.039, alpha: 1)
    }

    private var accentBlueColor: NSColor {
        isDark
            ? NSColor(srgbRed: 0.471, green: 0.741, blue: 0.902, alpha: 1)
            : NSColor(srgbRed: 0.078, green: 0.392, blue: 0.722, alpha: 1)
    }

    private var commentColor: NSColor {
        isDark
            ? NSColor(srgbRed: 0.455, green: 0.475, blue: 0.518, alpha: 1)
            : NSColor(srgbRed: 0.541, green: 0.561, blue: 0.600, alpha: 1)
    }
}

@MainActor
private enum ScratchpadLineGeometry {
    static func lineRects(
        nsText: NSString,
        layoutManager: NSLayoutManager,
        insetY: CGFloat,
        fontSize: CGFloat,
        width: CGFloat,
        lineCountHint: Int
    ) -> [ScratchpadLineBox] {
        var rects: [ScratchpadLineBox] = []
        rects.reserveCapacity(lineCountHint)
        let defaultHeight = ceil(fontSize * 1.48)
        let fullLength = nsText.length

        let defaultAscent = ceil(fontSize * 0.95)
        if fullLength == 0 {
            let rect = NSRect(x: 0, y: insetY, width: width, height: defaultHeight)
            return [ScratchpadLineBox(rect: rect, baseline: rect.minY + defaultAscent)]
        }

        var charOffset = 0
        while charOffset < fullLength {
            let lineRange = nsText.lineRange(for: NSRange(location: charOffset, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
            let fragRect = layoutManager.lineFragmentUsedRect(
                forGlyphAt: glyphIndex, effectiveRange: nil, withoutAdditionalLayout: false)
            let height = max(defaultHeight, fragRect.height)
            let rect = NSRect(x: 0, y: insetY + fragRect.minY, width: width, height: height)
            let baseline = insetY + fragRect.minY + layoutManager.location(forGlyphAt: glyphIndex).y
            rects.append(ScratchpadLineBox(rect: rect, baseline: baseline))
            let next = NSMaxRange(lineRange)
            if next <= charOffset { break }
            charOffset = next
        }

        if fullLength > 0 && nsText.character(at: fullLength - 1) == 10 {
            let extra = layoutManager.extraLineFragmentRect
            let y = extra.height > 0 ? (insetY + extra.minY) : (rects.last?.rect.maxY ?? insetY)
            let rect = NSRect(x: 0, y: y, width: width, height: defaultHeight)
            rects.append(ScratchpadLineBox(rect: rect, baseline: y + defaultAscent))
        }
        return rects
    }
}

@MainActor
private final class ScratchpadDocumentView: NSView {
    override var isFlipped: Bool { true }
}

/// Right-hand column drawing baseline-aligned monospace answers with subtle click-to-copy hover.
@MainActor
final class ScratchpadResultsColumnView: NSView {
    weak var layoutManager: NSLayoutManager?
    weak var textStorage: NSTextStorage?
    weak var textView: NSTextView?

    var fontSize: CGFloat = 15
    var rightPad: CGFloat = 38
    var onCopyLine: ((Int) -> Void)?

    private var result: ScratchpadSheetResult = .empty
    private(set) var copiedLineIndex: Int?
    private var hoveredLineIndex: Int?
    private var rowHitRects: [(lineIndex: Int, rect: NSRect)] = []
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    func update(result: ScratchpadSheetResult, copiedLineIndex: Int?) {
        self.result = result
        self.copiedLineIndex = copiedLineIndex
        needsDisplay = true
    }

    override func updateTrackingAreas() {
        super.updateTrackingAreas()
        if let trackingArea { removeTrackingArea(trackingArea) }
        let area = NSTrackingArea(
            rect: bounds,
            options: [.activeInActiveApp, .mouseMoved, .mouseEnteredAndExited, .inVisibleRect],
            owner: self,
            userInfo: nil
        )
        addTrackingArea(area)
        trackingArea = area
    }

    override func mouseMoved(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        let next = rowHitRects.first(where: { $0.rect.contains(point) })?.lineIndex
        if next != hoveredLineIndex {
            hoveredLineIndex = next
            needsDisplay = true
        }
        if next != nil { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
    }

    override func mouseExited(with event: NSEvent) {
        NSCursor.arrow.set()
        if hoveredLineIndex != nil {
            hoveredLineIndex = nil
            needsDisplay = true
        }
    }

    override func mouseDown(with event: NSEvent) {
        let point = convert(event.locationInWindow, from: nil)
        if let hit = rowHitRects.first(where: { $0.rect.contains(point) }) {
            onCopyLine?(hit.lineIndex)
        }
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        rowHitRects.removeAll(keepingCapacity: true)
        guard let layoutManager, let textStorage, let textView else { return }

        let nsText = textStorage.string as NSString
        let insetY = textView.textContainerInset.height
        let lineOrigins = ScratchpadLineGeometry.lineRects(
            nsText: nsText,
            layoutManager: layoutManager,
            insetY: insetY,
            fontSize: fontSize,
            width: bounds.width,
            lineCountHint: result.lines.count)

        let isDark = effectiveAppearance.isDark
        let resultFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let badgeFont = NSFont.systemFont(ofSize: max(11, fontSize - 2.5), weight: .medium)
        let leftPad: CGFloat = 10
        let pillPadX: CGFloat = 8
        let iconGap: CGFloat = 5
        let symbolPointSize = max(10, fontSize - 4)
        let numiGreen = isDark
            ? NSColor(srgbRed: 0.635, green: 0.839, blue: 0.369, alpha: 1)
            : NSColor(srgbRed: 0.169, green: 0.541, blue: 0.243, alpha: 1)

        for line in result.lines {
            guard let formatted = line.formatted, line.lineIndex < lineOrigins.count else { continue }
            let rowFrame = lineOrigins[line.lineIndex].rect
            let baseline = lineOrigins[line.lineIndex].baseline
            let glyphTop = baseline - resultFont.ascender
            let glyphHeight = resultFont.ascender - resultFont.descender
            let hitRect = NSRect(
                x: leftPad, y: rowFrame.minY - 3, width: bounds.width - leftPad - 8, height: rowFrame.height + 6)
            rowHitRects.append((line.lineIndex, hitRect))

            guard hitRect.intersects(dirtyRect) else { continue }

            let isCopied = (copiedLineIndex == line.lineIndex)
            let isHovered = (hoveredLineIndex == line.lineIndex)
            let showPill = isCopied || isHovered

            let displayString: String = isCopied ? String(localized: "Copied") : formatted
            let drawFont = isCopied ? badgeFont : resultFont
            let attrs: [NSAttributedString.Key: Any] = [
                .font: drawFont,
                .foregroundColor: numiGreen
            ]
            let attrStr = NSAttributedString(string: displayString, attributes: attrs)
            let textSize = attrStr.size()

            let symbolImage: NSImage? = showPill
                ? symbolIcon(
                    name: isCopied ? "checkmark" : "doc.on.doc",
                    pointSize: symbolPointSize,
                    tint: numiGreen.withAlphaComponent(isCopied ? 0.95 : 0.72))
                : nil
            let symbolWidth = symbolImage.map { $0.size.width + iconGap } ?? 0

            let hasSwatch = !isCopied && line.colorSwatch != nil
            let swatchSize: CGFloat = max(10, fontSize * 0.72)
            let swatchWidth: CGFloat = hasSwatch ? (swatchSize + 6) : 0

            let maxContentWidth = max(24, bounds.width - leftPad - rightPad)
            let drawWidth = min(textSize.width, max(20, maxContentWidth - symbolWidth - swatchWidth))
            let contentWidth = symbolWidth + swatchWidth + drawWidth

            // Anchor right edge at exact rightPad so hovering wraps cleanly without shifting digits.
            let textX = bounds.width - rightPad - drawWidth
            let textY = baseline - drawFont.ascender

            if showPill {
                let pillWidth = min(bounds.width - leftPad * 2, contentWidth + pillPadX * 2)
                let pillX = bounds.width - rightPad + pillPadX - pillWidth
                let pillRect = NSRect(
                    x: max(leftPad, pillX),
                    y: glyphTop - 3,
                    width: pillWidth,
                    height: glyphHeight + 6)
                let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 6, yRadius: 6)
                let fill: NSColor
                if isCopied {
                    fill = numiGreen.withAlphaComponent(isDark ? 0.16 : 0.14)
                } else {
                    fill = isDark
                        ? NSColor.white.withAlphaComponent(0.07)
                        : NSColor.black.withAlphaComponent(0.05)
                }
                fill.setFill()
                pillPath.fill()
            }

            if let symbolImage {
                let iconX = textX - swatchWidth - symbolWidth
                let iconY = glyphTop + (glyphHeight - symbolImage.size.height) * 0.5
                if iconX >= leftPad {
                    symbolImage.draw(
                        in: NSRect(
                            x: iconX, y: iconY,
                            width: symbolImage.size.width, height: symbolImage.size.height),
                        from: .zero, operation: .sourceOver, fraction: 1.0,
                        respectFlipped: true, hints: nil)
                }
            }

            if !isCopied, let swatch = line.colorSwatch {
                let swatchX = textX - swatchSize - 6
                let swatchY = glyphTop + (glyphHeight - swatchSize) * 0.5
                if swatchX > leftPad {
                    let swatchRect = NSRect(x: swatchX, y: swatchY, width: swatchSize, height: swatchSize)
                    let swatchPath = NSBezierPath(roundedRect: swatchRect, xRadius: 3, yRadius: 3)
                    NSColor(
                        srgbRed: swatch.red, green: swatch.green, blue: swatch.blue, alpha: swatch.alpha
                    ).setFill()
                    swatchPath.fill()
                    NSColor.labelColor.withAlphaComponent(0.25).setStroke()
                    swatchPath.lineWidth = 1
                    swatchPath.stroke()
                }
            }

            attrStr.draw(
                with: NSRect(x: textX, y: textY, width: drawWidth, height: textSize.height),
                options: [.usesLineFragmentOrigin, .truncatesLastVisibleLine]
            )
        }
    }

    private func symbolIcon(name: String, pointSize: CGFloat, tint: NSColor) -> NSImage? {
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .medium)
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: tint))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }
}
