import CoreGraphics
import Foundation

enum MenuBarRevealState: Equatable, Sendable {
    case collapsed
    case expandedHidden
    case expandedAll
    case panelHidden
    case panelAll

    var isRevealed: Bool { self != .collapsed }
    var showsPanel: Bool { self == .panelHidden || self == .panelAll }
    var showsAlwaysHidden: Bool { self == .expandedAll || self == .panelAll }
    var expandsHiddenDivider: Bool { self == .expandedHidden || self == .expandedAll }
    var expandsAlwaysHiddenDivider: Bool { self == .expandedAll }
}

enum MenuBarDividerOrderStatus: Equatable, Sendable {
    case valid
    case hiddenDividerRightOfToggle
    case alwaysHiddenDividerRightOfToggle
    case alwaysHiddenDividerRightOfHidden
}

struct MenuBarDividerFrames: Equatable, Sendable {
    let toggle: CGRect?
    let hiddenDivider: CGRect?
    let alwaysHiddenDivider: CGRect?

    static let empty = Self(toggle: nil, hiddenDivider: nil, alwaysHiddenDivider: nil)
}

struct MenuBarDividerLengths: Equatable, Sendable {
    static let collapsed: CGFloat = 10_000
    static let expanded: CGFloat = 20
    /// Any divider wider than this is collapsed (macOS 27 caps single items below half-screen width).
    static let collapsedThreshold: CGFloat = 120

    let hidden: CGFloat
    let alwaysHidden: CGFloat

    /// Stays below macOS 27 MenuBarAgent's half-screen eviction cap while filling the right bar.
    static func collapsedLength(forScreenWidth screenWidth: CGFloat?) -> CGFloat {
        guard let screenWidth, screenWidth > 0 else { return collapsed }
        return min(max(floor(screenWidth * 0.44), 320), collapsed)
    }
}

struct MenuBarVisibilityTransition: Equatable, Sendable {
    let state: MenuBarRevealState
    let fellBackFromPanel: Bool
}

struct MenuBarVisibilityMachine: Equatable, Sendable {
    /// Two points absorb sub-pixel rounding when macOS lays out adjacent status items.
    static let orderTolerance: CGFloat = 2

    private(set) var isEnabled: Bool
    private(set) var displayMode: MenuBarDisplayMode
    private(set) var hasScreenRecording: Bool
    private(set) var alwaysHiddenEnabled: Bool
    private(set) var state: MenuBarRevealState

    init(
        isEnabled: Bool = false,
        displayMode: MenuBarDisplayMode = .inPlace,
        hasScreenRecording: Bool = false,
        alwaysHiddenEnabled: Bool = true,
        state: MenuBarRevealState = .collapsed
    ) {
        self.isEnabled = isEnabled
        self.displayMode = displayMode
        self.hasScreenRecording = hasScreenRecording
        self.alwaysHiddenEnabled = alwaysHiddenEnabled
        self.state = isEnabled ? state : .collapsed
    }

    var effectiveDisplayMode: MenuBarDisplayMode {
        displayMode == .panel && hasScreenRecording ? .panel : .inPlace
    }

    var wantsPanelFallbackNotice: Bool {
        displayMode == .panel && !hasScreenRecording
    }

    mutating func configure(
        isEnabled: Bool,
        displayMode: MenuBarDisplayMode,
        hasScreenRecording: Bool,
        alwaysHiddenEnabled: Bool
    ) {
        self.isEnabled = isEnabled
        self.displayMode = displayMode
        self.hasScreenRecording = hasScreenRecording
        self.alwaysHiddenEnabled = alwaysHiddenEnabled
        if !isEnabled {
            state = .collapsed
            return
        }
        if !alwaysHiddenEnabled {
            if state == .expandedAll { state = .expandedHidden }
            if state == .panelAll { state = .panelHidden }
        }
        if state.showsPanel, effectiveDisplayMode == .inPlace {
            state = state.showsAlwaysHidden ? .expandedAll : .expandedHidden
        }
    }

    @discardableResult
    mutating func toggleHidden(optionPressed: Bool = false) -> MenuBarVisibilityTransition {
        guard isEnabled else {
            state = .collapsed
            return MenuBarVisibilityTransition(state: .collapsed, fellBackFromPanel: false)
        }
        if optionPressed, alwaysHiddenEnabled {
            return toggleAlwaysHidden()
        }
        if state.isRevealed {
            state = .collapsed
            return MenuBarVisibilityTransition(state: .collapsed, fellBackFromPanel: false)
        }
        return reveal(includeAlwaysHidden: false)
    }

    @discardableResult
    mutating func showAlwaysHidden() -> MenuBarVisibilityTransition {
        guard isEnabled else {
            state = .collapsed
            return MenuBarVisibilityTransition(state: .collapsed, fellBackFromPanel: false)
        }
        if state.showsAlwaysHidden {
            state = .collapsed
            return MenuBarVisibilityTransition(state: .collapsed, fellBackFromPanel: false)
        }
        return reveal(includeAlwaysHidden: alwaysHiddenEnabled)
    }

    @discardableResult
    mutating func triggerReveal() -> MenuBarVisibilityTransition {
        guard isEnabled else {
            state = .collapsed
            return MenuBarVisibilityTransition(state: .collapsed, fellBackFromPanel: false)
        }
        if state.isRevealed {
            return MenuBarVisibilityTransition(state: state, fellBackFromPanel: false)
        }
        return reveal(includeAlwaysHidden: false)
    }

    mutating func collapse() {
        state = .collapsed
    }

    mutating func disable() {
        isEnabled = false
        state = .collapsed
    }

    private mutating func toggleAlwaysHidden() -> MenuBarVisibilityTransition {
        if state.showsAlwaysHidden {
            state = .collapsed
            return MenuBarVisibilityTransition(state: .collapsed, fellBackFromPanel: false)
        }
        return reveal(includeAlwaysHidden: true)
    }

    private mutating func reveal(includeAlwaysHidden: Bool) -> MenuBarVisibilityTransition {
        let fellBack = wantsPanelFallbackNotice
        switch (effectiveDisplayMode, includeAlwaysHidden) {
        case (.panel, false): state = .panelHidden
        case (.panel, true): state = .panelAll
        case (.inPlace, false): state = .expandedHidden
        case (.inPlace, true): state = .expandedAll
        }
        return MenuBarVisibilityTransition(state: state, fellBackFromPanel: fellBack)
    }

    static func dividerOrderStatus(for frames: MenuBarDividerFrames) -> MenuBarDividerOrderStatus {
        guard let toggle = frames.toggle else { return .valid }
        if let hidden = frames.hiddenDivider, hidden.minX >= toggle.minX - orderTolerance {
            return .hiddenDividerRightOfToggle
        }
        if let alwaysHidden = frames.alwaysHiddenDivider {
            if alwaysHidden.minX >= toggle.minX - orderTolerance {
                return .alwaysHiddenDividerRightOfToggle
            }
            if let hidden = frames.hiddenDivider,
                alwaysHidden.minX >= hidden.minX - orderTolerance
            {
                return .alwaysHiddenDividerRightOfHidden
            }
        }
        return .valid
    }

    /// Never collapses a divider that sits to the right of the toggle, or the toggle would vanish.
    func dividerLengths(
        for frames: MenuBarDividerFrames, screenWidth: CGFloat? = nil
    ) -> MenuBarDividerLengths {
        guard isEnabled else {
            return MenuBarDividerLengths(
                hidden: MenuBarDividerLengths.expanded,
                alwaysHidden: MenuBarDividerLengths.expanded)
        }
        let collapsedWidth = MenuBarDividerLengths.collapsedLength(forScreenWidth: screenWidth)
        let canCollapseHidden = Self.isStrictlyLeft(frames.hiddenDivider, of: frames.toggle)
        let canCollapseAlwaysHidden =
            alwaysHiddenEnabled
            && Self.isStrictlyLeft(frames.alwaysHiddenDivider, of: frames.toggle)
            && (frames.hiddenDivider == nil
                || Self.isStrictlyLeft(frames.alwaysHiddenDivider, of: frames.hiddenDivider))

        let hiddenLength: CGFloat =
            state.expandsHiddenDivider || !canCollapseHidden
            ? MenuBarDividerLengths.expanded
            : collapsedWidth

        let alwaysHiddenLength: CGFloat =
            !alwaysHiddenEnabled || state.expandsAlwaysHiddenDivider || !canCollapseAlwaysHidden
            ? MenuBarDividerLengths.expanded
            : collapsedWidth

        return MenuBarDividerLengths(hidden: hiddenLength, alwaysHidden: alwaysHiddenLength)
    }

    private static func isStrictlyLeft(_ candidate: CGRect?, of reference: CGRect?) -> Bool {
        guard let candidate, let reference else { return false }
        return candidate.minX < reference.minX - orderTolerance
    }
}
