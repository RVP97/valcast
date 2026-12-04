import Foundation

/// Pure policy deciding when an unmodified Space keyDown in Finder triggers Universal File Preview.
enum FinderSpacePolicy {
    static let spaceKeyCode: Int64 = 49

    /// Shift, Control, Option, Command masks matching CoreGraphics `CGEventFlags` bit positions.
    static let relevantModifierMask: UInt64 =
        (1 << 17) // Shift
        | (1 << 18) // Control
        | (1 << 19) // Option
        | (1 << 20) // Command

    private static let blockedRoles: Set<String> = [
        "AXTextField",
        "AXTextArea",
        "AXSearchField",
        "AXComboBox",
        "AXWebArea",
        "AXButton",
        "AXPopUpButton",
        "AXMenuButton",
        "AXCheckBox",
        "AXRadioButton",
        "AXMenuItem",
        "AXMenu",
        "AXMenuBarItem",
        "AXSlider",
        "AXTabGroup",
        "AXIncrementor"
    ]

    private static let blockedSubroles: Set<String> = [
        "AXSearchField",
        "AXSecureTextField"
    ]

    private static let blockedWindowSubroles: Set<String> = [
        "AXDialog",
        "AXSystemDialog",
        "AXSheet",
        "AXFloatingWindow"
    ]

    static func shouldInterceptKeyDown(
        keyCode: Int64,
        modifierFlags: UInt64,
        isAutoRepeat: Bool,
        isFinderFrontmost: Bool
    ) -> Bool {
        guard isFinderFrontmost, keyCode == spaceKeyCode, !isAutoRepeat else { return false }
        return (modifierFlags & relevantModifierMask) == 0
    }

    static func isEditableOrControlRole(_ role: String?, subrole: String?) -> Bool {
        if let role, blockedRoles.contains(role) { return true }
        if let subrole, blockedSubroles.contains(subrole) { return true }
        return false
    }

    static func isModalWindowSubrole(_ subrole: String?) -> Bool {
        guard let subrole else { return false }
        return blockedWindowSubroles.contains(subrole)
    }
}
