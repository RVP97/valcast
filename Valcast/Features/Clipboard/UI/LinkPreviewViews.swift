import AppKit
import SwiftUI

extension ClipboardItem {
    /// The page a link entry may preview, or nil: previews off, not a link, or an excluded app's.
    @MainActor
    func linkPreviewTarget(store: LinkPreviewStore, disabledApps: [String]) -> URL? {
        guard store.isEnabled, kind == .text, textForm == .link, let text else { return nil }
        if let sourceBundleID, disabledApps.contains(sourceBundleID) { return nil }
        return LinkPreviewTarget.url(for: text)
    }
}

private enum LinkPreviewMotion {
    static let reveal = Animation.easeOut(duration: 0.15)
    /// A row has to stay put this long before its link is fetched, so a fast scroll asks nothing.
    static let settle = Duration.milliseconds(150)
}

/// The site's icon once decoded, crossfading over the link glyph; a cached one draws at once.
struct LinkFavicon<Fallback: View>: View {
    let file: URL?
    let maxPixel: CGFloat
    @ViewBuilder let fallback: () -> Fallback

    @State private var loaded: (url: URL, image: NSImage?)?

    private var image: NSImage? {
        guard let file else { return nil }
        if let loaded, loaded.url == file { return loaded.image }
        return ImageThumbnail.cached(file, maxPixel: maxPixel)
    }

    var body: some View {
        ZStack {
            if let image {
                Image(nsImage: image)
                    .resizable()
                    .interpolation(.high)
                    .scaledToFit()
                    .transition(.opacity)
            } else {
                fallback()
                    .transition(.opacity)
            }
        }
        .task(id: file) {
            guard let file, ImageThumbnail.cached(file, maxPixel: maxPixel) == nil else { return }
            let decoded = await ImageThumbnail.loadAsync(file, maxPixel: maxPixel)
            guard !Task.isCancelled else { return }
            withAnimation(LinkPreviewMotion.reveal) { loaded = (file, decoded) }
        }
    }
}

/// Asks the store for a link once its row has settled on screen.
struct LinkPreviewRequest: ViewModifier {
    let target: URL?
    @Environment(LinkPreviewStore.self) private var store

    func body(content: Content) -> some View {
        content.task(id: target) {
            guard let target else { return }
            try? await Task.sleep(for: LinkPreviewMotion.settle)
            guard !Task.isCancelled else { return }
            store.request(target)
        }
    }
}

/// A link row's text: the page title, then its host, once known; the link itself until then.
struct LinkRowTitle: View {
    @Environment(\.metrics) private var metrics
    @Environment(LinkPreviewStore.self) private var store
    let target: URL
    let fallback: String

    var body: some View {
        let title = store.entry(for: target).record?.metadata?.title
        HStack(spacing: metrics.spacing.sm) {
            Text(title ?? fallback)
                .lineLimit(1)
                .truncationMode(.tail)
                .layoutPriority(1)
            if title != nil, let host = target.host(percentEncoded: false) {
                Text(host)
                    .foregroundStyle(Theme.Colors.textTertiary)
                    .lineLimit(1)
                    .truncationMode(.middle)
                    .transition(.opacity)
            }
        }
        .font(metrics.typography.menuRow)
        .contentTransition(.opacity)
        .animation(LinkPreviewMotion.reveal, value: title)
    }
}

/// The preview pane's card: the page's image when it has one, then icon, title and site.
struct LinkPreviewCard: View {
    @Environment(\.metrics) private var metrics
    @Environment(LinkPreviewStore.self) private var store
    let target: URL

    private static let iconSize: CGFloat = 32
    private static let imageMaxHeight: CGFloat = 128

    var body: some View {
        let entry = store.entry(for: target)
        let record = entry.record
        let host = target.host(percentEncoded: false) ?? target.absoluteString
        let cardShape = RoundedRectangle(cornerRadius: metrics.radius.card, style: .continuous)
        VStack(alignment: .leading, spacing: metrics.spacing.md) {
            if let imageFile = entry.imageFile {
                AsyncThumbnail(url: imageFile, maxPixel: metrics.size.clipboardPreviewPixel) { image in
                    image
                        .resizable()
                        .scaledToFit()
                        .frame(maxHeight: Self.imageMaxHeight)
                        .clipShape(cardShape)
                        .overlay(cardShape.strokeBorder(Theme.Colors.cardStroke, lineWidth: 1))
                } placeholder: {
                    EmptyView()
                }
                .transition(.opacity)
            }
            HStack(alignment: .center, spacing: metrics.spacing.md) {
                LinkFavicon(file: entry.iconFile, maxPixel: Self.iconSize * 2) {
                    Image(nsImage: IconCache.symbolIcon(named: ClipboardFilter.link.systemImage))
                        .resizable()
                }
                .frame(width: Self.iconSize, height: Self.iconSize)
                .clipShape(RoundedRectangle(cornerRadius: metrics.radius.thumbnail, style: .continuous))
                VStack(alignment: .leading, spacing: metrics.spacing.xs) {
                    Text(record?.metadata?.title ?? host)
                        .font(.headline)
                        .lineLimit(2)
                        .contentTransition(.opacity)
                    Text(record?.metadata?.siteName ?? host)
                        .font(.subheadline)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .contentTransition(.opacity)
                }
            }
        }
        .animation(LinkPreviewMotion.reveal, value: record)
        .task(id: target) { store.request(target) }
        .task(id: record?.fetchedAt) { store.requestImage(target) }
    }
}
