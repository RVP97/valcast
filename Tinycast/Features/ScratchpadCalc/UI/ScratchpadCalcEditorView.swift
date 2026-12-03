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
            splitView?.relayoutDocumentHeight()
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
        textView.textContainerInset = NSSize(width: 16, height: 14)
        textView.insertionPointColor = .controlAccentColor

        dividerView.wantsLayer = true
        dividerView.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor

        documentView.addSubview(textView)
        documentView.addSubview(dividerView)
        documentView.addSubview(resultsView)

        addSubview(scrollView)

        resultsView.layoutManager = layoutManager
        resultsView.textStorage = textStorage
        resultsView.textView = textView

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
        dividerView.layer?.backgroundColor = NSColor.separatorColor.withAlphaComponent(0.35).cgColor
        applySyntaxHighlighting(result: lastResult, fontSize: currentFontSize)
        resultsView.needsDisplay = true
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
        relayoutDocumentHeight()
    }

    func applySyntaxHighlighting(result: ScratchpadSheetResult, fontSize: CGFloat) {
        lastResult = result
        let fullLength = textStorage.length
        guard fullLength > 0 else { return }

        let baseFont = NSFont.monospacedSystemFont(ofSize: fontSize, weight: .regular)
        let headingFont = NSFont.systemFont(ofSize: fontSize + 1.5, weight: .semibold)
        let commentFont = NSFontManager.shared.convert(baseFont, toHaveTrait: .italicFontMask)
        let style = makeParagraphStyle(fontSize: fontSize)

        let text = textStorage.string as NSString
        var lineOffsets: [Int] = []
        lineOffsets.reserveCapacity(result.lines.count)
        var offset = 0
        while offset <= fullLength {
            lineOffsets.append(offset)
            let range = text.lineRange(for: NSRange(location: offset, length: 0))
            let next = NSMaxRange(range)
            if next <= offset || next >= fullLength { break }
            offset = next
        }

        textStorage.beginEditing()
        textStorage.setAttributes(
            [
                .font: baseFont,
                .foregroundColor: NSColor.labelColor.withAlphaComponent(0.92),
                .paragraphStyle: style
            ],
            range: NSRange(location: 0, length: fullLength)
        )

        for lineResult in result.lines {
            guard lineResult.lineIndex < lineOffsets.count else { break }
            let lineStart = lineOffsets[lineResult.lineIndex]
            for span in lineResult.spans {
                let loc = lineStart + span.utf16Range.location
                let len = span.utf16Range.length
                guard loc >= 0, loc + len <= fullLength, len > 0 else { continue }
                let nsRange = NSRange(location: loc, length: len)
                switch span.kind {
                case .heading:
                    textStorage.addAttributes(
                        [.font: headingFont, .foregroundColor: NSColor.labelColor], range: nsRange)
                case .comment:
                    textStorage.addAttributes(
                        [.font: commentFont, .foregroundColor: NSColor.tertiaryLabelColor],
                        range: nsRange)
                case .variableDeclaration:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.systemIndigo, range: nsRange)
                case .variableReference:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.systemPurple, range: nsRange)
                case .number:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.systemBlue, range: nsRange)
                case .unit:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.systemTeal, range: nsRange)
                case .currency:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.systemGreen, range: nsRange)
                case .operator:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.secondaryLabelColor, range: nsRange)
                case .keyword:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.systemOrange, range: nsRange)
                case .function:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.systemCyan, range: nsRange)
                case .color:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.systemPink, range: nsRange)
                case .prose:
                    textStorage.addAttribute(
                        .foregroundColor, value: NSColor.secondaryLabelColor, range: nsRange)
                }
            }
        }
        textStorage.endEditing()
        relayoutDocumentHeight()
    }

    func updateResults(result: ScratchpadSheetResult, copiedLineIndex: Int?) {
        lastResult = result
        resultsView.update(result: result, copiedLineIndex: copiedLineIndex)
        relayoutDocumentHeight()
    }

    func relayoutDocumentHeight() {
        layoutSplit()
    }

    private func layoutSplit() {
        let viewport = scrollView.contentView.bounds.size
        guard viewport.width > 100 else { return }
        let resultsWidth = min(max(viewport.width * 0.36, 130), 230)
        let editorWidth = max(120, viewport.width - resultsWidth - 1)

        textContainer.containerSize = NSSize(
            width: max(80, editorWidth - textView.textContainerInset.width * 2),
            height: .greatestFiniteMagnitude)
        layoutManager.ensureLayout(for: textContainer)
        let used = layoutManager.usedRect(for: textContainer)
        let contentHeight = max(
            viewport.height,
            ceil(used.height + textView.textContainerInset.height * 2 + 48))

        documentView.frame = NSRect(x: 0, y: 0, width: viewport.width, height: contentHeight)
        textView.frame = NSRect(x: 0, y: 0, width: editorWidth, height: contentHeight)
        dividerView.frame = NSRect(x: editorWidth, y: 0, width: 1, height: contentHeight)
        resultsView.frame = NSRect(
            x: editorWidth + 1, y: 0, width: resultsWidth, height: contentHeight)
        resultsView.needsDisplay = true
    }

    private func makeParagraphStyle(fontSize: CGFloat) -> NSParagraphStyle {
        let style = NSMutableParagraphStyle()
        style.lineSpacing = max(5, fontSize * 0.38)
        return style
    }
}

private final class ScratchpadDocumentView: NSView {
    override var isFlipped: Bool { true }
}

/// Right-hand column drawing pixel-synchronized results, color swatches, and click-to-copy pills.
@MainActor
final class ScratchpadResultsColumnView: NSView {
    weak var layoutManager: NSLayoutManager?
    weak var textStorage: NSTextStorage?
    weak var textView: NSTextView?

    var fontSize: CGFloat = 15
    var onCopyLine: ((Int) -> Void)?

    private var result: ScratchpadSheetResult = .empty
    private var copiedLineIndex: Int?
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
            if next != nil { NSCursor.pointingHand.set() } else { NSCursor.arrow.set() }
        }
    }

    override func mouseExited(with event: NSEvent) {
        if hoveredLineIndex != nil {
            hoveredLineIndex = nil
            needsDisplay = true
            NSCursor.arrow.set()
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
        let fullLength = nsText.length
        let insetY = textView.textContainerInset.height
        let lineOrigins = computeLineYOffsets(
            nsText: nsText, fullLength: fullLength, layoutManager: layoutManager, insetY: insetY)

        let resultFont = NSFont.monospacedDigitSystemFont(ofSize: fontSize, weight: .medium)
        let badgeFont = NSFont.systemFont(ofSize: max(10, fontSize - 3.5), weight: .semibold)
        let rightPad: CGFloat = 14
        let leftPad: CGFloat = 10

        for line in result.lines {
            guard let formatted = line.formatted, line.lineIndex < lineOrigins.count else { continue }
            let rowFrame = lineOrigins[line.lineIndex]
            let hitRect = NSRect(
                x: 6, y: rowFrame.minY - 2, width: bounds.width - 12, height: rowFrame.height + 4)
            rowHitRects.append((line.lineIndex, hitRect))

            guard hitRect.intersects(dirtyRect) else { continue }

            let isCopied = (copiedLineIndex == line.lineIndex)
            let isHovered = (hoveredLineIndex == line.lineIndex)

            if isCopied || isHovered {
                let fill: NSColor =
                    isCopied
                    ? NSColor.systemGreen.withAlphaComponent(0.16)
                    : NSColor.controlAccentColor.withAlphaComponent(0.10)
                fill.setFill()
                NSBezierPath(roundedRect: hitRect, xRadius: 6, yRadius: 6).fill()
            }

            let displayString: String = isCopied ? String(localized: "Copied") : formatted
            let textColor: NSColor = isCopied ? .systemGreen : .controlAccentColor
            let attrs: [NSAttributedString.Key: Any] = [
                .font: isCopied ? badgeFont : resultFont,
                .foregroundColor: textColor
            ]
            let attrStr = NSAttributedString(string: displayString, attributes: attrs)
            let textSize = attrStr.size()
            let drawWidth = min(textSize.width, max(20, bounds.width - leftPad - rightPad))
            let textX = bounds.width - rightPad - drawWidth
            let textY = rowFrame.minY + max(0, (rowFrame.height - textSize.height) * 0.5)

            if !isCopied, let swatch = line.colorSwatch {
                let swatchSize: CGFloat = max(10, fontSize * 0.72)
                let swatchX = textX - swatchSize - 6
                let swatchY = rowFrame.minY + (rowFrame.height - swatchSize) * 0.5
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

    private func computeLineYOffsets(
        nsText: NSString,
        fullLength: Int,
        layoutManager: NSLayoutManager,
        insetY: CGFloat
    ) -> [NSRect] {
        var rects: [NSRect] = []
        rects.reserveCapacity(result.lines.count)
        let defaultHeight = ceil(fontSize * 1.45)

        if fullLength == 0 {
            return [NSRect(x: 0, y: insetY, width: bounds.width, height: defaultHeight)]
        }

        var charOffset = 0
        while charOffset < fullLength {
            let lineRange = nsText.lineRange(for: NSRange(location: charOffset, length: 0))
            let glyphIndex = layoutManager.glyphIndexForCharacter(at: lineRange.location)
            let fragRect = layoutManager.lineFragmentUsedRect(
                forGlyphAt: glyphIndex, effectiveRange: nil, withoutAdditionalLayout: false)
            let height = max(defaultHeight, fragRect.height)
            rects.append(NSRect(x: 0, y: insetY + fragRect.minY, width: bounds.width, height: height))
            let next = NSMaxRange(lineRange)
            if next <= charOffset { break }
            charOffset = next
        }

        // Trailing empty line after final newline
        if fullLength > 0 && nsText.character(at: fullLength - 1) == 10 {
            let extra = layoutManager.extraLineFragmentRect
            let y = extra.height > 0 ? (insetY + extra.minY) : (rects.last?.maxY ?? insetY)
            rects.append(NSRect(x: 0, y: y, width: bounds.width, height: defaultHeight))
        }
        return rects
    }
}
