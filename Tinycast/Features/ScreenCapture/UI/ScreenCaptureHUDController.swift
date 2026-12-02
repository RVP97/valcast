import AppKit
import SwiftUI

/// Reports a finished capture with what it copied, on the message pill's presenter.
@MainActor
final class ScreenCaptureHUDController {
    enum Outcome {
        case text(preview: String)
        case code(payload: String)
        case screenshot(thumbnail: CGImage?, savedIn: String?)
    }

    private static let previewLength = 48

    private let settings: AppSettings
    private let presenter: HUDPresenter

    init(settings: AppSettings, presenter: HUDPresenter) {
        self.settings = settings
        self.presenter = presenter
    }

    func show(_ outcome: Outcome) {
        let view: ScreenCaptureHUDView
        switch outcome {
        case .text(let preview):
            view = ScreenCaptureHUDView(
                title: String(localized: "Copied text"),
                detail: ScreenCaptureReading.preview(of: preview, limit: Self.previewLength),
                thumbnail: nil)
        case .code(let payload):
            view = ScreenCaptureHUDView(
                title: String(localized: "Copied code"),
                detail: ScreenCaptureReading.preview(of: payload, limit: Self.previewLength),
                thumbnail: nil)
        case .screenshot(let thumbnail, let folder):
            view = ScreenCaptureHUDView(
                title: String(localized: "Copied screenshot"),
                detail: folder.map { String(localized: "Saved to \($0)") },
                thumbnail: thumbnail)
        }
        presenter.show(view.environment(\.metrics, settings.interfaceSize.metrics))
    }
}
