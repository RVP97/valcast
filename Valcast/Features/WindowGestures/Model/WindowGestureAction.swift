import Foundation

enum WindowGestureAction: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case leftHalf = "left-half"
    case leftHalfOrThird = "left-half-or-third"
    case leftHalfOrPreviousDisplay = "left-half-or-previous-display"
    case rightHalf = "right-half"
    case rightHalfOrThird = "right-half-or-third"
    case rightHalfOrNextDisplay = "right-half-or-next-display"
    case topHalf = "top-half"
    case bottomHalf = "bottom-half"
    case topLeftQuarter = "top-left-quarter"
    case topRightQuarter = "top-right-quarter"
    case bottomLeftQuarter = "bottom-left-quarter"
    case bottomRightQuarter = "bottom-right-quarter"
    case firstThird = "first-third"
    case centerThird = "center-third"
    case lastThird = "last-third"
    case firstTwoThirds = "first-two-thirds"
    case lastTwoThirds = "last-two-thirds"
    case maximize
    case maximizeOrFullScreen = "maximize-or-fullscreen"
    case almostMaximize = "almost-maximize"
    case center
    case centerHalf = "center-half"
    case restore
    case restoreOrMinimize = "restore-or-minimize"
    case minimize
    case minimizeOrHide = "minimize-or-hide"
    case hideApp = "hide-app"
    case closeWindow = "close-window"
    case quitApp = "quit-app"
    case toggleFullScreen = "toggle-fullscreen"
    case previousDisplay = "previous-display"
    case nextDisplay = "next-display"
    case previousSpace = "previous-space"
    case nextSpace = "next-space"

    var id: Self { self }

    var windowCommand: WindowCommand.ID? {
        switch self {
        case .leftHalf, .leftHalfOrThird, .leftHalfOrPreviousDisplay: return .leftHalf
        case .rightHalf, .rightHalfOrThird, .rightHalfOrNextDisplay: return .rightHalf
        case .topHalf: return .topHalf
        case .bottomHalf: return .bottomHalf
        case .topLeftQuarter: return .topLeftQuarter
        case .topRightQuarter: return .topRightQuarter
        case .bottomLeftQuarter: return .bottomLeftQuarter
        case .bottomRightQuarter: return .bottomRightQuarter
        case .firstThird: return .firstThird
        case .centerThird: return .centerThird
        case .lastThird: return .lastThird
        case .firstTwoThirds: return .firstTwoThirds
        case .lastTwoThirds: return .lastTwoThirds
        case .maximize, .maximizeOrFullScreen: return .maximize
        case .almostMaximize: return .almostMaximize
        case .center: return .center
        case .centerHalf: return .centerHalf
        case .restore, .restoreOrMinimize: return .restore
        case .toggleFullScreen: return .toggleFullscreen
        case .previousDisplay: return .previousDisplay
        case .nextDisplay: return .nextDisplay
        case .previousSpace: return .previousSpace
        case .nextSpace: return .nextSpace
        case .none, .minimize, .minimizeOrHide, .hideApp, .closeWindow, .quitApp: return nil
        }
    }

    var isDestructive: Bool {
        self == .closeWindow || self == .quitApp
    }

    var isSpaceAction: Bool {
        self == .previousSpace || self == .nextSpace
    }

    var title: String {
        switch self {
        case .none: return String(localized: "Do Nothing")
        case .leftHalf: return String(localized: "Left Half")
        case .leftHalfOrThird: return String(localized: "Left Half (or Third)")
        case .leftHalfOrPreviousDisplay: return String(localized: "Left Half (or Previous Display)")
        case .rightHalf: return String(localized: "Right Half")
        case .rightHalfOrThird: return String(localized: "Right Half (or Third)")
        case .rightHalfOrNextDisplay: return String(localized: "Right Half (or Next Display)")
        case .topHalf: return String(localized: "Top Half")
        case .bottomHalf: return String(localized: "Bottom Half")
        case .topLeftQuarter: return String(localized: "Top Left Quarter")
        case .topRightQuarter: return String(localized: "Top Right Quarter")
        case .bottomLeftQuarter: return String(localized: "Bottom Left Quarter")
        case .bottomRightQuarter: return String(localized: "Bottom Right Quarter")
        case .firstThird: return String(localized: "Left Third")
        case .centerThird: return String(localized: "Center Third")
        case .lastThird: return String(localized: "Right Third")
        case .firstTwoThirds: return String(localized: "Left Two Thirds")
        case .lastTwoThirds: return String(localized: "Right Two Thirds")
        case .maximize: return String(localized: "Maximize")
        case .maximizeOrFullScreen: return String(localized: "Maximize (or Full Screen)")
        case .almostMaximize: return String(localized: "Almost Maximize")
        case .center: return String(localized: "Center Window")
        case .centerHalf: return String(localized: "Center Half")
        case .restore: return String(localized: "Restore Size")
        case .restoreOrMinimize: return String(localized: "Restore Size (or Minimize)")
        case .minimize: return String(localized: "Minimize Window")
        case .minimizeOrHide: return String(localized: "Minimize (or Hide App)")
        case .hideApp: return String(localized: "Hide Application")
        case .closeWindow: return String(localized: "Close Window")
        case .quitApp: return String(localized: "Quit Application")
        case .toggleFullScreen: return String(localized: "Toggle Full Screen")
        case .previousDisplay: return String(localized: "Previous Display")
        case .nextDisplay: return String(localized: "Next Display")
        case .previousSpace: return String(localized: "Previous Space")
        case .nextSpace: return String(localized: "Next Space")
        }
    }

    var shortPreviewTitle: String {
        switch self {
        case .leftHalf, .leftHalfOrThird, .leftHalfOrPreviousDisplay:
            return String(localized: "Left Half")
        case .rightHalf, .rightHalfOrThird, .rightHalfOrNextDisplay:
            return String(localized: "Right Half")
        case .maximize, .maximizeOrFullScreen:
            return String(localized: "Maximize")
        case .restore, .restoreOrMinimize:
            return String(localized: "Restore Size")
        case .minimize, .minimizeOrHide:
            return String(localized: "Minimize")
        case .hideApp:
            return String(localized: "Hide App")
        case .closeWindow:
            return String(localized: "Close Window")
        case .quitApp:
            return String(localized: "Quit App")
        case .toggleFullScreen:
            return String(localized: "Full Screen")
        default:
            return title
        }
    }

    var sfSymbol: String {
        switch self {
        case .none: return "nosign"
        case .leftHalf, .leftHalfOrThird, .leftHalfOrPreviousDisplay:
            return "rectangle.lefthalf.filled"
        case .rightHalf, .rightHalfOrThird, .rightHalfOrNextDisplay:
            return "rectangle.righthalf.filled"
        case .topHalf: return "rectangle.tophalf.filled"
        case .bottomHalf: return "rectangle.bottomhalf.filled"
        case .topLeftQuarter: return "rectangle.inset.topleft.filled"
        case .topRightQuarter: return "rectangle.inset.topright.filled"
        case .bottomLeftQuarter: return "rectangle.inset.bottomleft.filled"
        case .bottomRightQuarter: return "rectangle.inset.bottomright.filled"
        case .firstThird: return "rectangle.leadingthird.inset.filled"
        case .centerThird: return "rectangle.center.inset.filled"
        case .lastThird: return "rectangle.trailingthird.inset.filled"
        case .firstTwoThirds: return "rectangle.lefthalf.inset.filled"
        case .lastTwoThirds: return "rectangle.righthalf.inset.filled"
        case .maximize, .maximizeOrFullScreen: return "rectangle.inset.filled"
        case .almostMaximize: return "rectangle.center.inset.filled"
        case .center, .centerHalf: return "rectangle.center.inset.filled"
        case .restore, .restoreOrMinimize: return "arrow.uturn.backward.square"
        case .minimize, .minimizeOrHide: return "minus.square.fill"
        case .hideApp: return "eye.slash.fill"
        case .closeWindow: return "xmark.square.fill"
        case .quitApp: return "power.circle.fill"
        case .toggleFullScreen: return "arrow.up.left.and.arrow.down.right"
        case .previousDisplay: return "arrow.left.to.line"
        case .nextDisplay: return "arrow.right.to.line"
        case .previousSpace: return "rectangle.on.rectangle.angled"
        case .nextSpace: return "rectangle.on.rectangle.angled"
        }
    }
}

enum WindowGestureDockAction: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case unhideOrActivate
    case minimizeAll
    case hideApp
    case quitApp

    var id: Self { self }

    var isDestructive: Bool { self == .quitApp }

    var title: String {
        switch self {
        case .none: return String(localized: "Do Nothing")
        case .unhideOrActivate: return String(localized: "Show Application")
        case .minimizeAll: return String(localized: "Minimize Windows")
        case .hideApp: return String(localized: "Hide Application")
        case .quitApp: return String(localized: "Quit Application")
        }
    }

    var sfSymbol: String {
        switch self {
        case .none: return "nosign"
        case .unhideOrActivate: return "macwindow"
        case .minimizeAll: return "minus.square.fill"
        case .hideApp: return "eye.slash.fill"
        case .quitApp: return "power.circle.fill"
        }
    }

    static func resolve(
        for trigger: WindowGestureTrigger,
        isStrong: Bool,
        strongPinchQuitsApp: Bool
    ) -> WindowGestureDockAction {
        switch trigger {
        case .swipeUp, .doubleTap, .pinchOut:
            return .unhideOrActivate
        case .swipeDown:
            return isStrong ? .hideApp : .minimizeAll
        case .swipeLeft, .swipeRight:
            return .hideApp
        case .pinchIn:
            return .hideApp
        case .strongPinchIn:
            return strongPinchQuitsApp ? .quitApp : .hideApp
        default:
            return .none
        }
    }
}
