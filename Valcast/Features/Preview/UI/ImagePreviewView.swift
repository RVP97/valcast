import AppKit
import SwiftUI
import WebKit

struct ImagePreviewView: View {
    let url: URL
    let metadata: ImagePreviewMetadata
    let isSVG: Bool
    let svgSource: String?
    @Binding var backdrop: FilePreviewBackdropStyle

    @State private var zoomMode: ZoomMode = .fit
    @State private var scale: CGFloat = 1.0
    @State private var loadedImage: NSImage?

    private enum ZoomMode: Equatable {
        case fit
        case custom
    }

    var body: some View {
        VStack(spacing: 0) {
            ZStack {
                backdropSurface
                if isSVG, let svgSource {
                    OfflineSVGSurface(
                        svgSource: svgSource,
                        scale: zoomMode == .fit ? 1.0 : scale,
                        backdrop: backdrop)
                        .padding(Theme.Spacing.xl)
                } else if metadata.frameCount > 1 {
                    AnimatedImageSurface(url: url)
                        .scaleEffect(zoomMode == .fit ? 1.0 : scale)
                        .padding(Theme.Spacing.xl)
                } else if let image = loadedImage {
                    if zoomMode == .fit {
                        Image(nsImage: image)
                            .resizable()
                            .scaledToFit()
                            .padding(Theme.Spacing.xl)
                    } else {
                        ScrollView([.horizontal, .vertical]) {
                            Image(nsImage: image)
                                .resizable()
                                .frame(
                                    width: max(1, image.size.width * scale),
                                    height: max(1, image.size.height * scale)
                                )
                                .padding(Theme.Spacing.xxl)
                        }
                    }
                } else {
                    ProgressView()
                }
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .gesture(
                MagnifyGesture()
                    .onChanged { value in
                        zoomMode = .custom
                        scale = max(0.1, min(8.0, value.magnification))
                    }
            )

            Divider()
            controlsBar
        }
        .task(id: url) {
            loadedImage = nil
            zoomMode = .fit
            scale = 1.0
            guard !isSVG, metadata.frameCount <= 1 else { return }
            let targetURL = url
            let decoded = await Task.detached(priority: .userInitiated) {
                NSImage(contentsOf: targetURL)
            }.value
            guard !Task.isCancelled else { return }
            loadedImage = decoded
        }
        .onDisappear {
            loadedImage = nil
        }
    }

    @ViewBuilder
    private var backdropSurface: some View {
        switch backdrop {
        case .checkerboard:
            CheckerboardBackground()
        case .dark:
            Color(white: 0.10)
        case .light:
            Color(white: 0.96)
        }
    }

    private var controlsBar: some View {
        HStack(spacing: Theme.Spacing.md) {
            if let w = metadata.pixelWidth, let h = metadata.pixelHeight {
                Text(verbatim: "\(w) × \(h) px")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }
            if metadata.frameCount > 1 {
                Text("\(metadata.frameCount) frames")
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Spacer()

            Picker(selection: $backdrop) {
                ForEach(FilePreviewBackdropStyle.allCases) { style in
                    Text(style.title).tag(style)
                }
            } label: {
                EmptyView()
            }
            .pickerStyle(.segmented)
            .labelsHidden()
            .frame(width: 240)

            HStack(spacing: Theme.Spacing.xs) {
                Button {
                    zoomMode = .custom
                    scale = max(0.15, scale / 1.25)
                } label: {
                    Image(systemName: "minus.magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Zoom Out")

                Button {
                    zoomMode = .fit
                    scale = 1.0
                } label: {
                    let zoomLabel = zoomMode == .fit
                        ? String(localized: "Fit")
                        : "\(Int((scale * 100).rounded()))%"
                    Text(verbatim: zoomLabel)
                        .font(.caption.monospacedDigit())
                        .frame(minWidth: 42)
                }
                .buttonStyle(.borderless)
                .help("Fit to Window")

                Button {
                    zoomMode = .custom
                    scale = 1.0
                } label: {
                    Text(verbatim: "100%")
                        .font(.caption.monospacedDigit())
                }
                .buttonStyle(.borderless)
                .help("Actual Size")

                Button {
                    zoomMode = .custom
                    scale = min(8.0, scale * 1.25)
                } label: {
                    Image(systemName: "plus.magnifyingglass")
                }
                .buttonStyle(.borderless)
                .help("Zoom In")
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }
}

private struct CheckerboardBackground: View {
    @Environment(\.colorScheme) private var colorScheme

    var body: some View {
        Canvas { context, size in
            let tile: CGFloat = 14
            let a = colorScheme == .dark ? Color(white: 0.16) : Color(white: 0.90)
            let b = colorScheme == .dark ? Color(white: 0.21) : Color(white: 0.96)
            context.fill(Path(CGRect(origin: .zero, size: size)), with: .color(a))
            let cols = Int(ceil(size.width / tile))
            let rows = Int(ceil(size.height / tile))
            for row in 0..<rows {
                for col in 0..<cols where (row + col).isMultiple(of: 2) {
                    let rect = CGRect(x: CGFloat(col) * tile, y: CGFloat(row) * tile, width: tile, height: tile)
                    context.fill(Path(rect), with: .color(b))
                }
            }
        }
    }
}

private struct AnimatedImageSurface: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSImageView {
        let view = NSImageView()
        view.imageScaling = .scaleProportionallyDown
        view.animates = true
        return view
    }

    func updateNSView(_ view: NSImageView, context: Context) {
        if context.coordinator.lastURL != url {
            context.coordinator.lastURL = url
            view.image = NSImage(contentsOf: url)
            view.animates = true
        }
    }

    static func dismantleNSView(_ view: NSImageView, coordinator: Coordinator) {
        view.animates = false
        view.image = nil
        coordinator.lastURL = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator {
        var lastURL: URL?
    }
}

/// Renders SVG offline inside an isolated WebKit surface with scripts and external loads disabled.
private struct OfflineSVGSurface: NSViewRepresentable {
    let svgSource: String
    let scale: CGFloat
    let backdrop: FilePreviewBackdropStyle

    func makeNSView(context: Context) -> WKWebView {
        let config = WKWebViewConfiguration()
        config.websiteDataStore = .nonPersistent()
        config.defaultWebpagePreferences.allowsContentJavaScript = false
        let view = WKWebView(frame: .zero, configuration: config)
        view.navigationDelegate = context.coordinator
        return view
    }

    func updateNSView(_ view: WKWebView, context: Context) {
        guard context.coordinator.lastSource != svgSource
            || context.coordinator.lastScale != scale
            || context.coordinator.lastBackdrop != backdrop
        else {
            return
        }
        context.coordinator.lastSource = svgSource
        context.coordinator.lastScale = scale
        context.coordinator.lastBackdrop = backdrop
        let cssBackground: String
        switch backdrop {
        case .dark:
            cssBackground = "#1a1a1a"
        case .light:
            cssBackground = "#f5f5f5"
        case .checkerboard:
            cssBackground =
                "repeating-conic-gradient(#2c2c2e 0% 25%, #1e1e20 0% 50%) 50% / 20px 20px"
        }
        let html = """
            <!doctype html>
            <html>
            <head>
            <meta http-equiv="Content-Security-Policy" content="default-src 'none'; style-src 'unsafe-inline'; img-src data:;">
            <style>
              html, body {
                margin: 0; padding: 0; width: 100%; height: 100%;
                background: \(cssBackground); display: flex; align-items: center; justify-content: center;
                overflow: auto;
              }
              svg {
                max-width: \(Int(scale * 100))%; max-height: \(Int(scale * 100))%;
                width: auto; height: auto;
              }
            </style>
            </head>
            <body>\(svgSource)</body>
            </html>
            """
        view.loadHTMLString(html, baseURL: nil)
    }

    static func dismantleNSView(_ view: WKWebView, coordinator: Coordinator) {
        view.stopLoading()
        view.navigationDelegate = nil
        view.loadHTMLString("", baseURL: nil)
        coordinator.lastSource = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    final class Coordinator: NSObject, WKNavigationDelegate {
        var lastSource: String?
        var lastScale: CGFloat = 1.0
        var lastBackdrop: FilePreviewBackdropStyle?

        func webView(
            _ webView: WKWebView,
            decidePolicyFor navigationAction: WKNavigationAction,
            decisionHandler: @escaping @MainActor @Sendable (WKNavigationActionPolicy) -> Void
        ) {
            let scheme = navigationAction.request.url?.scheme?.lowercased()
            decisionHandler(scheme == nil || scheme == "about" ? .allow : .cancel)
        }
    }
}
