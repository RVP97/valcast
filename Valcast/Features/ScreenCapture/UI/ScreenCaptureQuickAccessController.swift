import AppKit
import SwiftUI

/// One screenshot waiting in Quick Access: its preview, and the PNG it copies, saves or drags out.
@MainActor
@Observable
final class ScreenCaptureQuickAccessCard: Identifiable {
    let id = UUID()
    let thumbnail: CGImage
    let size: CGSize
    let baseName: String
    /// The saved copy, or a scratch one that leaves with the card unless something else took it.
    let file: URL
    let isScratch: Bool
    var savedURL: URL?
    var isHovered = false
    var isPinned = false
    var isDraggingOut = false
    var swipeOffset: CGFloat = 0
    @ObservationIgnored var isHandedOut = false
    @ObservationIgnored var dismissal: Task<Void, Never>?

    init(thumbnail: CGImage, size: CGSize, baseName: String, file: URL, isScratch: Bool) {
        self.thumbnail = thumbnail
        self.size = size
        self.baseName = baseName
        self.file = file
        self.isScratch = isScratch
        savedURL = isScratch ? nil : file
    }
}

/// The cards on screen, newest first, and the corner they stack in.
@MainActor
@Observable
final class ScreenCaptureQuickAccessStack {
    var cards: [ScreenCaptureQuickAccessCard] = []
    var corner: ScreenCaptureQuickAccessCorner = .bottomLeft
}

/// Quick Access: a stack of floating screenshot cards in a corner that never takes focus.
@MainActor
final class ScreenCaptureQuickAccessController {
    typealias Layout = ScreenCaptureQuickAccessLayout

    static let margin: CGFloat = 20
    static let spacing: CGFloat = 12
    /// Twice the card's longest side, so the preview stays sharp on a Retina display.
    static let thumbnailPixels = Int(
        max(Theme.Size.screenCaptureCardWidth, Theme.Size.screenCaptureCardMaxHeight) * 2)
    private static let lifetime: Duration = .seconds(15)
    private static let maximumCards = 5
    /// Long enough for a leaving card's spring to settle before the panel shrinks under it.
    private static let settle: Duration = .milliseconds(600)
    private static let previewBundleID = "com.apple.Preview"

    /// Where Save puts a screenshot, read when it is pressed so a new choice applies at once.
    var folder: () -> URL = { FileManager.default.urls(for: .desktopDirectory, in: .userDomainMask)[0] }
    var recognizeText: ((Data) -> Void)?
    var onAnnotate: ((Data, String, URL?) -> Void)?
    var onPinWindow: ((Data, String, URL?) -> Void)?
    var onSaved: ((URL) -> Void)?

    private let stack = ScreenCaptureQuickAccessStack()
    private let report: (String, DialogTone) -> Void
    private var panel: ScreenCaptureQuickAccessPanel?
    private var visibleFrame: CGRect = .zero
    private var resize: Task<Void, Never>?
    private var scrollCard: ScreenCaptureQuickAccessCard?
    private var scrollTranslation: CGFloat = 0
    private var scrollLastSample: (time: TimeInterval, x: CGFloat)?
    private var scrollLastVelocity: CGFloat = 0
    private var scrollPeakOutwardSpeed: CGFloat = 0
    private var scrollSettleWatchdog: Task<Void, Never>?

    init(report: @escaping (String, DialogTone) -> Void) {
        self.report = report
    }

    static var animation: Animation {
        NSWorkspace.shared.accessibilityDisplayShouldReduceMotion
            ? .easeOut(duration: Theme.Duration.enter) : .spring(duration: 0.38, bounce: 0.14)
    }

    func show(
        thumbnail: CGImage, file: URL, isScratch: Bool, baseName: String,
        corner: ScreenCaptureQuickAccessCorner, metrics: InterfaceMetrics
    ) {
        resize?.cancel()
        if stack.cards.isEmpty {
            let pointer = NSEvent.mouseLocation
            let screen = NSScreen.screens.first { $0.frame.contains(pointer) } ?? NSScreen.main
            visibleFrame = screen?.visibleFrame ?? .zero
            stack.corner = corner
        }
        let size = Layout.cardSize(
            for: CGSize(width: thumbnail.width, height: thumbnail.height),
            width: Theme.Size.screenCaptureCardWidth, minimumHeight: Theme.Size.screenCaptureCardMinHeight,
            maximumHeight: Theme.Size.screenCaptureCardMaxHeight)
        let card = ScreenCaptureQuickAccessCard(
            thumbnail: thumbnail, size: size, baseName: baseName, file: file, isScratch: isScratch)
        let cards = [card] + stack.cards
        let fitting = Layout.fittingCount(
            cards.map(\.size.height), spacing: Self.spacing, available: visibleFrame.height - Self.margin * 2)
        let kept = Array(cards.prefix(min(fitting, Self.maximumCards)))
        let panel = panel ?? makePanel(metrics: metrics)
        fit(panel, to: kept, growOnly: panel.isVisible)
        panel.orderFrontRegardless()
        stack.cards = kept
        cards.dropFirst(kept.count).forEach(release)
        scheduleDismissal(of: card)
    }

    func dismissAll() {
        resetScrollSwipe()
        stack.cards.forEach(release)
        stack.cards = []
        resize?.cancel()
        panel?.orderOut(nil)
    }

    // MARK: - Card actions

    func hover(_ card: ScreenCaptureQuickAccessCard, _ hovering: Bool) {
        card.isHovered = hovering
        if hovering {
            card.dismissal?.cancel()
        } else if !card.isDraggingOut, !card.isPinned {
            scheduleDismissal(of: card)
        }
    }

    func togglePin(_ card: ScreenCaptureQuickAccessCard) {
        if let onPinWindow {
            card.dismissal?.cancel()
            let file = card.savedURL ?? card.file
            let baseName = card.baseName
            let savedURL = card.savedURL
            Task { [weak self] in
                guard let png = try? await ScreenCaptureRunner.read(file) else { return }
                onPinWindow(png, baseName, savedURL)
                self?.dismiss(card)
            }
            return
        }
        card.isPinned.toggle()
        if card.isPinned {
            card.dismissal?.cancel()
        } else if !card.isHovered, !card.isDraggingOut {
            scheduleDismissal(of: card)
        }
    }

    func annotate(_ card: ScreenCaptureQuickAccessCard) {
        guard let onAnnotate else { return open(card) }
        card.dismissal?.cancel()
        let file = card.savedURL ?? card.file
        let baseName = card.baseName
        let savedURL = card.savedURL
        Task { [weak self] in
            guard let png = try? await ScreenCaptureRunner.read(file) else { return }
            onAnnotate(png, baseName, savedURL)
            self?.dismiss(card)
        }
    }

    func copyText(_ card: ScreenCaptureQuickAccessCard) {
        let file = card.savedURL ?? card.file
        Task {
            guard let png = try? await ScreenCaptureRunner.read(file) else {
                return report(String(localized: "Couldn’t read the text"), .danger)
            }
            recognizeText?(png)
            if !card.isPinned { dismiss(card) }
        }
    }

    /// Unmarked, so the copy enters Clipboard History like the capture's own did.
    func copy(_ card: ScreenCaptureQuickAccessCard) {
        card.dismissal?.cancel()
        let file = card.savedURL ?? card.file
        Task {
            guard let png = try? await ScreenCaptureRunner.read(file) else {
                return report(String(localized: "Couldn’t copy the screenshot"), .danger)
            }
            let board = NSPasteboard.general
            board.clearContents()
            board.setData(png, forType: .png)
            report(String(localized: "Copied screenshot"), .success)
            dismiss(card)
        }
    }

    /// Saves into the screenshots folder, or reveals the file once it has been saved.
    func save(_ card: ScreenCaptureQuickAccessCard) {
        card.dismissal?.cancel()
        if let saved = card.savedURL {
            NSWorkspace.shared.activateFileViewerSelecting([saved])
            return dismiss(card)
        }
        let folder = folder()
        Task {
            do {
                let png = try await ScreenCaptureRunner.read(card.file)
                let saved = try await ScreenCaptureRunner.save(png, in: folder, baseName: card.baseName)
                card.savedURL = saved
                onSaved?(saved)
                report(String(localized: "Saved to \(FileManager.default.displayName(atPath: folder.path))"), .success)
                dismiss(card)
            } catch {
                report(String(localized: "Couldn’t save the screenshot"), .danger)
                scheduleDismissal(of: card)
            }
        }
    }

    /// Valcast has no editor of its own, so the screenshot opens in Preview to mark up.
    func open(_ card: ScreenCaptureQuickAccessCard) {
        card.isHandedOut = true
        let file = card.savedURL ?? card.file
        if let preview = NSWorkspace.shared.urlForApplication(withBundleIdentifier: Self.previewBundleID) {
            NSWorkspace.shared.open(
                [file], withApplicationAt: preview, configuration: .init(), completionHandler: nil)
        } else {
            NSWorkspace.shared.open(file)
        }
        dismiss(card)
    }

    func close(_ card: ScreenCaptureQuickAccessCard) {
        dismiss(card)
    }

    func swipe(_ card: ScreenCaptureQuickAccessCard, translation: CGFloat) {
        card.dismissal?.cancel()
        card.swipeOffset = Layout.swipeOffset(for: translation, corner: stack.corner)
    }

    func dismissBySwipe(_ card: ScreenCaptureQuickAccessCard) {
        dismiss(card)
    }

    func endSwipe(_ card: ScreenCaptureQuickAccessCard, velocity: CGFloat) {
        let dismisses = Layout.dismisses(
            offset: card.swipeOffset, velocity: velocity, cardWidth: card.size.width, corner: stack.corner)
        guard !dismisses else { return dismiss(card) }
        withAnimation(Self.animation) { card.swipeOffset = 0 }
        if !card.isHovered, !card.isPinned { scheduleDismissal(of: card) }
    }

    var stackCorner: ScreenCaptureQuickAccessCorner { stack.corner }

    func cardForScrollSwipe() -> ScreenCaptureQuickAccessCard? {
        stack.cards.first(where: \.isHovered) ?? stack.cards.first
    }

    /// Single panel-level scroll swipe handler so sliding under buttons or off-card never splits events.
    func handleScrollSwipe(_ event: NSEvent) -> Bool {
        guard event.hasPreciseScrollingDeltas else { return false }
        let corner = stack.corner
        let fingers = event.scrollingDeltaX * (event.isDirectionInvertedFromDevice ? 1 : -1)
        if event.momentumPhase == .began {
            if let card = scrollCard ?? cardForScrollSwipe() {
                if fingers * corner.outward > 1.0, card.swipeOffset * corner.outward > 6 {
                    resetScrollSwipe()
                    dismissBySwipe(card)
                } else {
                    finishScrollSwipe(card)
                }
            }
            return true
        }
        guard event.momentumPhase.isEmpty else { return true }
        switch event.phase {
        case .began, .mayBegin:
            if let previous = scrollCard, previous.swipeOffset != 0 {
                finishScrollSwipe(previous)
            }
            scrollCard = cardForScrollSwipe()
            scrollTranslation = 0
            scrollLastSample = nil
            scrollLastVelocity = 0
            scrollPeakOutwardSpeed = 0
            armScrollWatchdog()
            return true
        case .changed:
            let card = scrollCard ?? cardForScrollSwipe()
            guard let card else { return false }
            if scrollCard == nil {
                guard abs(event.scrollingDeltaX) >= abs(event.scrollingDeltaY) * 0.75 else { return false }
                scrollCard = card
            }
            scrollTranslation += fingers
            if let last = scrollLastSample, event.timestamp > last.time {
                scrollLastVelocity = (scrollTranslation - last.x) / (event.timestamp - last.time)
                let outwardSpeed = scrollLastVelocity * corner.outward
                if outwardSpeed > scrollPeakOutwardSpeed { scrollPeakOutwardSpeed = outwardSpeed }
            }
            scrollLastSample = (event.timestamp, scrollTranslation)
            swipe(card, translation: scrollTranslation)
            if card.swipeOffset * corner.outward >= card.size.width * 0.42 {
                resetScrollSwipe()
                dismissBySwipe(card)
                return true
            }
            armScrollWatchdog()
            return true
        case .ended, .cancelled:
            if let card = scrollCard {
                finishScrollSwipe(card)
            } else {
                resetScrollSwipe()
            }
            return true
        default:
            return false
        }
    }

    private func finishScrollSwipe(_ card: ScreenCaptureQuickAccessCard) {
        let peak = scrollPeakOutwardSpeed * stack.corner.outward
        let finalVelocity = abs(peak) > abs(scrollLastVelocity) ? peak : scrollLastVelocity
        resetScrollSwipe()
        endSwipe(card, velocity: finalVelocity)
    }

    private func resetScrollSwipe() {
        scrollSettleWatchdog?.cancel()
        scrollSettleWatchdog = nil
        scrollCard = nil
        scrollTranslation = 0
        scrollLastSample = nil
        scrollLastVelocity = 0
        scrollPeakOutwardSpeed = 0
    }

    /// Guarantees a swipe always commits or springs back even if AppKit drops `.ended`.
    private func armScrollWatchdog() {
        scrollSettleWatchdog?.cancel()
        scrollSettleWatchdog = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(220))
            guard !Task.isCancelled, let self, let card = self.scrollCard else { return }
            self.finishScrollSwipe(card)
        }
    }

    func makeContextMenu(for card: ScreenCaptureQuickAccessCard) -> NSMenu {
        let menu = NSMenu()
        let saveTitle = card.savedURL == nil ? String(localized: "Save") : String(localized: "Reveal")
        let entries: [(String, (() -> Void)?)] = [
            (String(localized: "Copy"), { [weak self, weak card] in if let card { self?.copy(card) } }),
            (saveTitle, { [weak self, weak card] in if let card { self?.save(card) } }),
            (String(localized: "Annotate"), { [weak self, weak card] in if let card { self?.annotate(card) } }),
            (String(localized: "Pin"), { [weak self, weak card] in if let card { self?.togglePin(card) } }),
            (String(localized: "Copy Text"), { [weak self, weak card] in if let card { self?.copyText(card) } }),
            ("", nil),
            (String(localized: "Close"), { [weak self, weak card] in if let card { self?.close(card) } })
        ]
        for (title, action) in entries {
            guard let action else {
                menu.addItem(.separator())
                continue
            }
            let item = NSMenuItem(
                title: title,
                action: #selector(QuickAccessMenuTarget.performAction(_:)),
                keyEquivalent: "")
            item.representedObject = action
            item.target = QuickAccessMenuTarget.shared
            menu.addItem(item)
        }
        return menu
    }

    func beginDragOut(_ card: ScreenCaptureQuickAccessCard) {
        card.dismissal?.cancel()
        card.isDraggingOut = true
    }

    /// A drop elsewhere took the file, so the card's job is done and its file must outlive it.
    func endDragOut(_ card: ScreenCaptureQuickAccessCard, delivered: Bool) {
        card.isDraggingOut = false
        guard delivered else {
            if !card.isPinned { scheduleDismissal(of: card) }
            return
        }
        card.isHandedOut = true
        if !card.isPinned { dismiss(card) }
    }

    // MARK: - Stack

    private func dismiss(_ card: ScreenCaptureQuickAccessCard) {
        if scrollCard === card { resetScrollSwipe() }
        guard let index = stack.cards.firstIndex(where: { $0 === card }) else { return }
        _ = withAnimation(Self.animation) {
            stack.cards.remove(at: index)
        }
        release(card)
        resize?.cancel()
        resize = Task { [weak self] in
            try? await Task.sleep(for: Self.settle)
            guard !Task.isCancelled, let self, let panel = self.panel else { return }
            if self.stack.cards.isEmpty {
                panel.orderOut(nil)
            } else {
                self.fit(panel, to: self.stack.cards, growOnly: false)
            }
        }
    }

    private func release(_ card: ScreenCaptureQuickAccessCard) {
        card.dismissal?.cancel()
        card.dismissal = nil
        guard card.isScratch, !card.isHandedOut else { return }
        let folder = card.file.deletingLastPathComponent()
        Task { await ScreenCaptureRunner.remove(folder) }
    }

    private func scheduleDismissal(of card: ScreenCaptureQuickAccessCard) {
        card.dismissal?.cancel()
        guard !card.isPinned else { return }
        card.dismissal = Task { [weak self, weak card] in
            try? await Task.sleep(for: Self.lifetime)
            guard !Task.isCancelled, let self, let card, !card.isHovered, !card.isPinned else { return }
            self.dismiss(card)
        }
    }

    /// Grows at once so an arriving card has room; shrinks only after a leaving one has gone.
    private func fit(_ panel: ScreenCaptureQuickAccessPanel, to cards: [ScreenCaptureQuickAccessCard], growOnly: Bool) {
        let frame = Layout.panelFrame(
            stackHeight: Layout.stackHeight(cards.map(\.size.height), spacing: Self.spacing),
            cardWidth: Theme.Size.screenCaptureCardWidth, margin: Self.margin, corner: stack.corner,
            in: visibleFrame)
        guard !growOnly || frame.height > panel.frame.height || frame.minX != panel.frame.minX else { return }
        panel.setFrame(frame, display: true)
    }

    private func makePanel(metrics: InterfaceMetrics) -> ScreenCaptureQuickAccessPanel {
        let root = ScreenCaptureQuickAccessView(stack: stack, controller: self)
            .environment(\.metrics, metrics)
            .motionScope()
        let host = ScreenCaptureQuickAccessHostingView(rootView: root)
        host.sizingOptions = []
        host.safeAreaRegions = []
        let panel = ScreenCaptureQuickAccessPanel(content: host)
        panel.onScrollWheel = { [weak self] event in
            self?.handleScrollSwipe(event) ?? false
        }
        self.panel = panel
        return panel
    }
}

@MainActor
private final class QuickAccessMenuTarget: NSObject {
    static let shared = QuickAccessMenuTarget()

    @objc func performAction(_ sender: NSMenuItem) {
        (sender.representedObject as? () -> Void)?()
    }
}

/// Accepts first clicks on a non-activating Quick Access panel.
private final class ScreenCaptureQuickAccessHostingView<Content: View>: NSHostingView<Content> {
    override func acceptsFirstMouse(for event: NSEvent?) -> Bool { true }
}

/// Never key and never main, so a card can be used without the app in front losing focus.
final class ScreenCaptureQuickAccessPanel: NSPanel {
    var onScrollWheel: ((NSEvent) -> Bool)?

    init(content: NSView) {
        super.init(
            contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered,
            defer: false)
        level = .screenCaptureQuickAccess
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        animationBehavior = .none
        becomesKeyOnlyIfNeeded = true
        contentView = content
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    override func sendEvent(_ event: NSEvent) {
        if event.type == .scrollWheel, onScrollWheel?(event) == true { return }
        super.sendEvent(event)
    }
}
