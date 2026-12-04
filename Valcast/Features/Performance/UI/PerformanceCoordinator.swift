import AppKit
import SwiftUI

/// The Performance window. It lives in the main app because that is the process it measures.
@MainActor
final class PerformanceCoordinator {
    let openTimer: PaletteOpenTimer
    private unowned let core: AppCore
    private lazy var window = AppWindowController(
        title: String(localized: "Performance"), contentSize: PerformanceView.size,
        minimumSize: PerformanceView.minimumSize, resizable: true,
        autosaveName: "PerformanceWindow", activation: core.activationPolicy, closesOnEscape: true)

    init(openTimer: PaletteOpenTimer, core: AppCore) {
        self.openTimer = openTimer
        self.core = core
    }

    func show() {
        window.show {
            PerformanceView(openTimer: self.openTimer)
        }
    }
}
