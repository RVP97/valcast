import AppKit
import SwiftUI

/// Reports a finished capture with what it copied, on the message pill's presenter.
@MainActor
final class ScreenCaptureHUDController {
    enum Outcome {
        case text(preview: String, url: URL? = nil)
        case code(payload: String, url: URL? = nil)
        case screenshot(thumbnail: CGImage?, savedIn: String?)
    }

    private static let previewLength = 48
    /// Shorter beside the Open button so localized labels never crowd `hudMaxWidth`.
    private static let linkPreviewLength = 28

    private let settings: AppSettings
    private let presenter: HUDPresenter

    init(settings: AppSettings, presenter: HUDPresenter) {
        self.settings = settings
        self.presenter = presenter
    }

    func show(_ outcome: Outcome) {
        let view: ScreenCaptureHUDView
        switch outcome {
        case .text(let preview, let url):
            let detail =
                url.map { ScreenCaptureReading.linkPreview(for: $0, limit: Self.linkPreviewLength) }
                ?? ScreenCaptureReading.preview(of: preview, limit: Self.previewLength)
            view = ScreenCaptureHUDView(
                title: String(localized: "Copied text"),
                detail: detail,
                thumbnail: nil,
                action: url.map(openAction(for:)))
        case .code(let payload, let url):
            let detail =
                url.map { ScreenCaptureReading.linkPreview(for: $0, limit: Self.linkPreviewLength) }
                ?? ScreenCaptureReading.preview(of: payload, limit: Self.previewLength)
            view = ScreenCaptureHUDView(
                title: String(localized: "Copied code"),
                detail: detail,
                thumbnail: nil,
                action: url.map(openAction(for:)))
        case .screenshot(let thumbnail, let folder):
            view = ScreenCaptureHUDView(
                title: String(localized: "Copied screenshot"),
                detail: folder.map { String(localized: "Saved to \($0)") },
                thumbnail: thumbnail)
        }
        let hasAction = view.action != nil
        presenter.show(
            view.environment(\.metrics, settings.interfaceSize.metrics),
            dwell: hasAction ? Theme.Duration.actionableHUD : nil,
            interactive: hasAction)
    }

    private func openAction(for url: URL) -> ScreenCaptureHUDView.Action {
        ScreenCaptureHUDView.Action(
            title: String(localized: "Open"), symbol: "arrow.up.right",
            perform: { [weak presenter] in
                presenter?.dismiss()
                NSWorkspace.shared.open(url)
            })
    }
}
