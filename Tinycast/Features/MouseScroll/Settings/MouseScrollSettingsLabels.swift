import Foundation

extension MouseScrollPreset {
    var title: String {
        switch self {
        case .crisp: String(localized: "Crisp")
        case .balanced: String(localized: "Balanced")
        case .fluid: String(localized: "Fluid")
        case .custom: String(localized: "Custom")
        }
    }
}

extension MouseScrollModifier {
    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .shift: String(localized: "Shift (⇧)")
        case .option: String(localized: "Option (⌥)")
        case .control: String(localized: "Control (⌃)")
        case .command: String(localized: "Command (⌘)")
        }
    }
}

extension MouseScrollExceptionMode {
    var title: String {
        switch self {
        case .blocklist: String(localized: "Exclude listed apps")
        case .allowlist: String(localized: "Only listed apps")
        }
    }
}

extension MouseScrollExceptionScope {
    var title: String {
        switch self {
        case .all: String(localized: "Bypass All")
        case .smoothOnly: String(localized: "No Smooth")
        case .reverseOnly: String(localized: "No Reverse")
        }
    }
}

extension MouseScrollSideButtonMode {
    var title: String {
        switch self {
        case .disabled: String(localized: "Off")
        case .standard: String(localized: "Back & Forward")
        case .swapped: String(localized: "Swapped (Forward & Back)")
        }
    }
}

extension MouseScrollMiddleClickAction {
    var title: String {
        switch self {
        case .native: String(localized: "Default")
        case .closeTab: String(localized: "Close Tab (⌘W)")
        case .newTab: String(localized: "New Tab (⌘T)")
        case .navigateBack: String(localized: "Navigate Back (⌘[)")
        }
    }
}
