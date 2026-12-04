import AppKit
import SwiftUI

struct ScratchpadCalcEditorView: NSViewRepresentable {
    let text: String
    let epoch: Int
    let fontSize: Double
    let result: ScratchpadSheetResult
    let copiedLineIndex: Int?
    let onTextChange: (String) -> Void
    let onCopyLine: (Int) -> Void

    func makeCoordinator() -> Coordinator {
        Coordinator(onTextChange: onTextChange, onCopyLine: onCopyLine)
    }

    func makeNSView(context: Context) -> ScratchpadCalcSplitView {
        let splitView = ScratchpadCalcSplitView()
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

        func textDidChange(_ notification: Notification) {
            guard !isApplyingProgrammaticChange, let textView = splitView?.textView else { return }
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

/// Synchronized single-scroll split view: syntax-colored `NSTextView` left, aligned results right.
@MainActor
final class ScratchpadCalcSplitView: NSView {
    private let scrollView = NSScrollView()
    private let documentView = ScratchpadDocumentView()
    private let dividerView = NSView()
    let textView: NSTextView
    let resultsView = ScratchpadResultsColumnView()

    private let layoutManager = NSLayoutManager()
    private let textStorage = NSTextStorage()
    private let textContainer = NSTextContainer()

    private var currentFontSize: CGFloat = 15
    private var lastResult: ScratchpadSheetResult = .empty
    private var styledLines: [StyledLine] = []
    private var pointerHoveredLineIndex: Int?
    private var frameObserver: NotificationToken?

    override init(frame frameRect: NSRect) {
        textStorage.addLayoutManager(layoutManager)
        textContainer.widthTracksTextView = true
        textContainer.heightTracksTextView = false
        textContainer.lineFragmentPadding = 0
        layoutManager.addTextContainer(textContainer)
        textView = NSTextView(frame: .zero, textContainer: textContainer)
        super.init(frame: frameRect)
        setup()
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    override var isFlipped: Bool { true }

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
        textView.textContainerInset = NSSize(width: 20, height: 18)
        textView.insertionPointColor = .controlAccentColor

        dividerView.wantsLayer = true
        updateDividerAppearance()

        documentView.addSubview(textView)
        documentView.addSubview(dividerView)
        documentView.addSubview(resultsView)

        addSubview(scrollView)

        resultsView.layoutManager = layoutManager
        resultsView.textStorage = textStorage
        resultsView.textView = textView

        documentView.onHoverPointChanged = { [weak self] point in
            self?.updateHoveredLine(atDocumentPoint: point)
        }
        resultsView.onHoverLineChanged = { [weak self] line in
            self?.applyHoveredLine(line)
        }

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
        updateDividerAppearance()
        styledLines.removeAll()
        applySyntaxHighlighting(result: lastResult, fontSize: currentFontSize)
        documentView.needsDisplay = true
        resultsView.needsDisplay = true
    }

    private func updateDividerAppearance() {
        let isDark = effectiveAppearance.isDark
        dividerView.layer?.backgroundColor = (
            isDark
                ? NSColor.white.withAlphaComponent(0.08)
                : NSColor.black.withAlphaComponent(0.09)
        ).cgColor
    }

    private func updateHoveredLine(atDocumentPoint point: NSPoint?) {
        guard let point else {
            applyHoveredLine(nil)
            return
        }
        let lineRects = ScratchpadLineGeometry.lineRects(
            nsText: textStorage.string as NSString,
            layoutManager: layoutManager,
            insetY: textView.textContainerInset.height,
            fontSize: currentFontSize,
            width: documentView.bounds.width,
            lineCountHint: lastResult.lines.count)
        let matched = lastResult.lines.first { line in
            guard line.formatted != nil, line.lineIndex < lineRects.count else { return false }
            let rect = lineRects[line.lineIndex].rect
            return point.y >= rect.minY - 3 && point.y <= rect.maxY + 3
        }?.lineIndex
        applyHoveredLine(matched)
    }

    private func applyHoveredLine(_ lineIndex: Int?) {
        pointerHoveredLineIndex = lineIndex
        refreshRowHighlight()
    }

    private func refreshRowHighlight() {
        let activeLine = pointerHoveredLineIndex ?? resultsView.copiedLineIndex
        let lineRects = ScratchpadLineGeometry.lineRects(
            nsText: textStorage.string as NSString,
            layoutManager: layoutManager,
            insetY: textView.textContainerInset.height,
            fontSize: currentFontSize,
            width: documentView.bounds.width,
            lineCountHint: lastResult.lines.count)
        let rowRect: NSRect? = activeLine.flatMap { idx in
            idx < lineRects.count ? lineRects[idx].rect : nil
        }
        let isCopied = activeLine != nil && activeLine == resultsView.copiedLineIndex
        documentView.updateHighlight(rowRect: rowRect, isCopied: isCopied)
        resultsView.setSharedHoveredLine(pointerHoveredLineIndex)
    }

    func applyFontSize(_ size: CGFloat) {
        currentFontSize = size
        let baseFont = NSFont.monospacedSystemFont(ofSize: size, weight: .regular)
        let style = makeParagraphStyle(fontSize: size)
        textView.font = baseFont
        textView.defaultParagraphStyle = style
        textView.typingAttributes = [
            .font: baseFont,
            .foregroundColor: NSColor.labelColor,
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

        let palette = SyntaxPalette(fontSize: fontSize, style: makeParagraphStyle(fontSize: fontSize))
        var nextStyled: [StyledLine] = []
        nextStyled.reserveCapacity(lineRanges.count)
        var began = false
        for (index, range) in lineRanges.enumerated() {
            let styled = StyledLine(text: text.substring(with: range), spans: spansByLine[index])
            nextStyled.append(styled)
            if index < styledLines.count, styledLines[index] == styled { continue }
            if !began {
                textStorage.beginEditing()
                began = true
            }
            palette.apply(styled.spans, lineRange: range, to: textStorage)
        }
        if began { textStorage.endEditing() }
        styledLines = nextStyled
        if began { relayoutDocumentHeight() }
    }

    func updateResults(result: ScratchpadSheetResult, copiedLineIndex: Int?) {
        lastResult = result
        resultsView.update(result: result, copiedLineIndex: copiedLineIndex)
        refreshRowHighlight()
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
        let resultsWidth = min(max(viewport.width * 0.38, 140), 250)
        let editorWidth = max(120, viewport.width - resultsWidth - 1)

        textContainer.containerSize = NSSize(
            width: max(80, editorWidth - textView.textContainerInset.width * 2),
            height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        let contentHeight = max(
            viewport.height,
            ceil(used.height + textView.textContainerInset.height * 2 + 56))

        documentView.frame = NSRect(x: 0, y: 0, width: viewport.width, height: contentHeight)
        textView.frame = NSRect(x: 0, y: 0, width: editorWidth, height: contentHeight)
        dividerView.frame = NSRect(x: editorWidth, y: 0, width: 1, height: contentHeight)
        resultsView.frame = NSRect(
            x: editorWidth + 1, y: 0, width: resultsWidth, height: contentHeight)
        documentView.needsDisplay = true
        resultsView.needsDisplay = true
    }

    private func makeParagraphStyle(fontSize: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = max(7, fontSize * 0.46)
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

/// The fonts and colours of one restyle, built once per pass instead of once per line.
@MainActor
private struct SyntaxPalette {
    let base: [NSAttributedString.Key: Any]
    let headingFont: NSFont
    let commentFont: NSFont

    init(fontSize: CGFloat, style: NSParagraphStyle) {
        let baseFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        base = [
            .font: baseFont,
            .foregroundColor: NSColor.labelColor.withAlphaComponent(0.92),
            .paragraphStyle: style
        ]
        headingFont = NSFont.systemFont(ofSize: fontSize + 1.5, weight: .semibold)
        commentFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
    }

    func apply(_ spans: [ScratchpadSyntaxSpan], lineRange: NSRange, to storage: NSTextStorage) {
        storage.setAttributes(base, range: lineRange)
        for span in spans {
            let location = lineRange.location + span.utf16Range.location
            let length = span.utf16Range.length
            guard length > 0, location >= lineRange.location, location + length <= NSMaxRange(lineRange)
            else { continue }
            let range = NSRange(location: location, length: length)
            switch span.kind {
            case .heading:
                storage.addAttributes([.font: headingFont, .foregroundColor: Self.color(.heading)], range: range)
            case .comment:
                storage.addAttributes(
                    [.font: commentFont, .foregroundColor: NSColor.tertiaryLabelColor], range: range)
            default:
                storage.addAttribute(.foregroundColor, value: Self.color(span.kind), range: range)
            }
        }
    }

    /// Numi-inspired high-contrast palette tuned for matte dark and crisp light canvases.
    private static func color(_ kind: ScratchpadSyntaxKind) -> NSColor {
        let dark = NSApp.effectiveAppearance.isDark
        switch kind {
        case .heading:
            return dark
                ? NSColor(srgbRed: 0.90, green: 0.66, blue: 0.23, alpha: 1)
                : NSColor(srgbRed: 0.72, green: 0.46, blue: 0.06, alpha: 1)
        case .comment:
            return NSColor.secondaryLabelColor.withAlphaComponent(0.75)
        case .variableDeclaration, .variableReference, .keyword, .function:
            return dark
                ? NSColor(srgbRed: 0.42, green: 0.71, blue: 0.93, alpha: 1)
                : NSColor(srgbRed: 0.10, green: 0.44, blue: 0.80, alpha: 1)
        case .number, .unit, .currency:
            return dark
                ? NSColor(srgbRed: 0.90, green: 0.91, blue: 0.93, alpha: 1)
                : NSColor(srgbRed: 0.12, green: 0.14, blue: 0.18, alpha: 1)
        case .operator, .prose:
            return dark
                ? NSColor(srgbRed: 0.74, green: 0.77, blue: 0.82, alpha: 0.85)
                : NSColor.secondaryLabelColor
        case .color:
            return .systemPink
        }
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
    var onHoverPointChanged: ((NSPoint?) -> Void)?

    private var highlightedRowRect: NSRect?
    private var highlightedIsCopied = false
    private var trackingArea: NSTrackingArea?

    override var isFlipped: Bool { true }

    func updateHighlight(rowRect: NSRect?, isCopied: Bool) {
        guard highlightedRowRect != rowRect || highlightedIsCopied != isCopied else { return }
        highlightedRowRect = rowRect
        highlightedIsCopied = isCopied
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
        onHoverPointChanged?(convert(event.locationInWindow, from: nil))
    }

    override func mouseExited(with event: NSEvent) {
        onHoverPointChanged?(nil)
    }

    override func draw(_ dirtyRect: NSRect) {
        super.draw(dirtyRect)
        guard let row = highlightedRowRect else { return }
        let band = NSRect(
            x: 8,
            y: row.minY - 3,
            width: max(0, bounds.width - 16),
            height: row.height + 6)
        guard band.intersects(dirtyRect) else { return }

        let isDark = effectiveAppearance.isDark
        let fill: NSColor
        if highlightedIsCopied {
            fill = NSColor.systemGreen.withAlphaComponent(isDark ? 0.09 : 0.07)
        } else {
            fill = isDark
                ? NSColor.white.withAlphaComponent(0.05)
                : NSColor.black.withAlphaComponent(0.04)
        }
        fill.setFill()
        NSBezierPath(roundedRect: band, xRadius: 7, yRadius: 7).fill()
    }
}

/// Right-hand column drawing pixel-synchronized results, color swatches, and click-to-copy pills.
@MainActor
final class ScratchpadResultsColumnView: NSView {
    weak var layoutManager: NSLayoutManager?
    weak var textStorage: NSTextStorage?
    weak var textView: NSTextView?

    var fontSize: CGFloat = 15
    var onCopyLine: ((Int) -> Void)?
    var onHoverLineChanged: ((Int?) -> Void)?

    private var result: ScratchpadSheetResult = .empty
    private(set) var copiedLineIndex: Int?
    private var hoveredLineIndex: Int?
    private var isPointerInsideColumn = false
    private var rowHitRects: [(lineIndex: Int, rect: NSRect)] = []
    private var trackingArea: NSTrackingArea?

    var activeHoveredLineIndex: Int? { hoveredLineIndex }

    override var isFlipped: Bool { true }

    func update(result: ScratchpadSheetResult, copiedLineIndex: Int?) {
        self.result = result
        self.copiedLineIndex = copiedLineIndex
        needsDisplay = true
    }

    func setSharedHoveredLine(_ lineIndex: Int?) {
        guard hoveredLineIndex != lineIndex else { return }
        hoveredLineIndex = lineIndex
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
        isPointerInsideColumn = true
        let point = convert(event.locationInWindow, from: nil)
        let next = rowHitRects.first(where: { $0.rect.contains(point) })?.lineIndex
        if next != hoveredLineIndex {
            hoveredLineIndex = next
            needsDisplay = true
            onHoverLineChanged?(next)
        }
        if next != nil { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
    }

    override func mouseExited(with event: NSEvent) {
        isPointerInsideColumn = false
        NSCursor.arrow.set()
        if hoveredLineIndex != nil {
            hoveredLineIndex = nil
            needsDisplay = true
            onHoverLineChanged?(nil)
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
        let resultFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
        let badgeFont = NSFont.systemFont(ofSize: max(11, fontSize - 2.5), weight: .semibold)
        let rightPad: CGFloat = 16
        let leftPad: CGFloat = 10
        let pillPadX: CGFloat = 9
        let iconGap: CGFloat = 5
        let symbolPointSize = max(10, fontSize - 3.5)

        for line in result.lines {
            guard let formatted = line.formatted, line.lineIndex < lineOrigins.count else { continue }
            let rowFrame = lineOrigins[line.lineIndex].rect
            let baseline = lineOrigins[line.lineIndex].baseline
            // The pill hugs the answer's glyphs, so a copied badge never changes its height.
            let glyphTop = baseline - resultFont.ascender
            let glyphHeight = resultFont.ascender - resultFont.descender
            let hitRect = NSRect(
                x: 6, y: rowFrame.minY - 3, width: bounds.width - 12, height: rowFrame.height + 6)
            rowHitRects.append((line.lineIndex, hitRect))

            guard hitRect.intersects(dirtyRect) else { continue }

            let isCopied = (copiedLineIndex == line.lineIndex)
            let isHovered = (hoveredLineIndex == line.lineIndex)
            let showPill = isCopied || isHovered

            let displayString: String = isCopied ? String(localized: "Copied") : formatted
            let numiGreen = isDark
                ? NSColor(srgbRed: 0.59, green: 0.85, blue: 0.36, alpha: 1)
                : NSColor(srgbRed: 0.16, green: 0.56, blue: 0.24, alpha: 1)
            let textColor: NSColor = isCopied ? .systemGreen : numiGreen
            let drawFont = isCopied ? badgeFont : resultFont
            let attrs: [NSAttributedString.Key: Any] = [
                .font: drawFont,
                .foregroundColor: textColor
            ]
            let attrStr = NSAttributedString(string: displayString, attributes: attrs)
            let textSize = attrStr.size()

            let symbolImage: NSImage? = showPill
                ? symbolIcon(
                    name: isCopied ? "checkmark.circle.fill" : "doc.on.doc",
                    pointSize: symbolPointSize,
                    tint: isCopied ? .systemGreen : numiGreen.withAlphaComponent(0.85))
                : nil
            let symbolWidth = symbolImage.map { $0.size.width + iconGap } ?? 0

            let hasSwatch = !isCopied && line.colorSwatch != nil
            let swatchSize: CGFloat = max(10, fontSize * 0.72)
            let swatchWidth: CGFloat = hasSwatch ? (swatchSize + 6) : 0

            let maxContentWidth = max(24, bounds.width - leftPad - rightPad - pillPadX * 2)
            let drawWidth = min(textSize.width, max(20, maxContentWidth - symbolWidth - swatchWidth))
            let contentWidth = symbolWidth + swatchWidth + drawWidth

            // Anchor right edge so hovering expands the pill smoothly without shifting digits.
            let textX = bounds.width - rightPad - pillPadX - drawWidth
            let textY = baseline - drawFont.ascender

            if showPill {
                let pillWidth = min(bounds.width - leftPad * 2, contentWidth + pillPadX * 2)
                let pillX = bounds.width - rightPad - pillWidth
                let pillRect = NSRect(
                    x: max(leftPad, pillX),
                    y: glyphTop - 4,
                    width: pillWidth,
                    height: glyphHeight + 8)
                let pillPath = NSBezierPath(roundedRect: pillRect, xRadius: 7, yRadius: 7)
                let fill: NSColor
                let stroke: NSColor
                if isCopied {
                    fill = NSColor.systemGreen.withAlphaComponent(isDark ? 0.22 : 0.16)
                    stroke = NSColor.systemGreen.withAlphaComponent(isDark ? 0.48 : 0.36)
                } else {
                    let boost: CGFloat = isPointerInsideColumn ? 0.04 : 0
                    fill = numiGreen.withAlphaComponent((isDark ? 0.14 : 0.10) + boost)
                    stroke = numiGreen.withAlphaComponent((isDark ? 0.32 : 0.24) + boost)
                }
                fill.setFill()
                pillPath.fill()
                stroke.setStroke()
                pillPath.lineWidth = 1
                pillPath.stroke()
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
        let config = NSImage.SymbolConfiguration(pointSize: pointSize, weight: .semibold)
            .applying(NSImage.SymbolConfiguration(hierarchicalColor: tint))
        return NSImage(systemSymbolName: name, accessibilityDescription: nil)?
            .withSymbolConfiguration(config)
    }
}
