import AppKit
import SwiftUI

struct NotchDropTrayView: View {
    let target: any NotchDropTarget
    let isDropTargeted: Bool
    let isShelfEnabled: Bool
    let onSendToShelf: () -> Void
    let onSendItemToShelf: (NotchDropItem) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let items = target.items
        ZStack(alignment: .topLeading) {
            if items.isEmpty {
                emptyDropZone
                    .transition(.opacity)
            } else {
                populatedTray(items)
                    .transition(.opacity)
            }
        }
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.pop), value: items.map(\.id))
    }

    private func populatedTray(_ items: [NotchDropItem]) -> some View {
        VStack(spacing: 8) {
            HStack(spacing: 6) {
                Text("\(items.count) items staged")
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.62))
                    .contentTransition(.numericText(value: Double(items.count)))
                Spacer()
                if isShelfEnabled {
                    Button(action: onSendToShelf) {
                        HStack(spacing: 4) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 10, weight: .semibold))
                            Text("Move to \(String(localized: "Shelf"))")
                                .font(.caption2.weight(.semibold))
                        }
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 9)
                        .padding(.vertical, 4)
                        .background(Color.accentColor.opacity(0.26), in: Capsule())
                        .overlay(
                            Capsule()
                                .stroke(Color.accentColor.opacity(0.45), lineWidth: 0.5))
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                }
                Button("Clear") {
                    target.clear()
                }
                .buttonStyle(NotchTactileButtonStyle())
                .font(.caption2.weight(.medium))
                .foregroundStyle(.white.opacity(0.74))
                .padding(.horizontal, 9)
                .padding(.vertical, 4)
                .background(.white.opacity(0.08), in: Capsule())
            }
            .padding(.horizontal, 2)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 10) {
                    ForEach(items) { item in
                        NotchDropThumbnailTile(
                            item: item,
                            compact: false,
                            isShelfEnabled: isShelfEnabled,
                            onOpen: { target.open(item) },
                            onReveal: { target.revealInFinder(item) },
                            onRemove: { target.remove(id: item.id) },
                            onSendToShelf: { onSendItemToShelf(item) })
                        .transition(NotchDropThumbnailTile.insertion(reduceMotion: reduceMotion))
                    }
                }
                .padding(.horizontal, 2)
                .padding(.vertical, 2)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(Color.accentColor.opacity(isDropTargeted ? 0.12 : 0))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(Color.accentColor.opacity(isDropTargeted ? 0.8 : 0), lineWidth: 1))
                .padding(-5)
        }
        .scaleEffect(isDropTargeted && !reduceMotion ? 1.015 : 1)
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.pop), value: isDropTargeted)
    }

    private var emptyDropZone: some View {
        VStack(spacing: 7) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.title2)
                .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.55))
                .scaleEffect(isDropTargeted ? 1.12 : 1.0)
            Text(isDropTargeted ? "Release to Stage Files" : "Drop Files Here")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
            Text("Drag files into the notch to hold and move them between apps.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.52))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 8)
        .background {
            RoundedRectangle(cornerRadius: 15, style: .continuous)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.14) : Color.white.opacity(0.04))
                .overlay(
                    RoundedRectangle(cornerRadius: 15, style: .continuous)
                        .strokeBorder(
                            isDropTargeted ? Color.accentColor.opacity(0.85) : .white.opacity(0.14),
                            style: StrokeStyle(lineWidth: 1, dash: [5, 4])))
        }
        .scaleEffect(isDropTargeted && !reduceMotion ? 1.02 : 1)
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.pop), value: isDropTargeted)
    }
}

/// Compact live Drop Tray card shown in the right column of the Home dashboard.
struct NotchCompactDropTrayCard: View {
    let target: any NotchDropTarget
    let isDropTargeted: Bool
    let isShelfEnabled: Bool
    let onOpenFullTray: () -> Void
    let onSendToShelf: () -> Void
    let onSendItemToShelf: (NotchDropItem) -> Void

    @Environment(\.accessibilityReduceMotion) private var reduceMotion

    var body: some View {
        let items = target.items
        ZStack {
            if items.isEmpty {
                emptyCompactZone
                    .transition(.opacity)
            } else {
                populatedCompactZone(items)
                    .transition(.opacity)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .scaleEffect(isDropTargeted && !reduceMotion ? 1.03 : 1)
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.pop), value: isDropTargeted)
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.pop), value: items.map(\.id))
    }

    private var emptyCompactZone: some View {
        Button(action: onOpenFullTray) {
            VStack(spacing: 5) {
                Image(systemName: "tray.and.arrow.down.fill")
                    .font(.system(size: 16, weight: .semibold))
                    .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.52))
                    .scaleEffect(isDropTargeted ? 1.12 : 1.0)
                Text(isDropTargeted ? "Release to Stage Files" : "Drop Files Here")
                    .font(.caption.weight(.semibold))
                    .foregroundStyle(.white.opacity(isDropTargeted ? 0.96 : 0.78))
                    .lineLimit(1)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .padding(.horizontal, 10)
            .background {
                RoundedRectangle(cornerRadius: 14, style: .continuous)
                    .fill(isDropTargeted ? Color.accentColor.opacity(0.16) : Color.white.opacity(0.04))
                    .overlay(
                        RoundedRectangle(cornerRadius: 14, style: .continuous)
                            .strokeBorder(
                                isDropTargeted ? Color.accentColor.opacity(0.9) : .white.opacity(0.14),
                                style: StrokeStyle(lineWidth: 1, dash: [4, 4])))
            }
        }
        .buttonStyle(NotchTactileButtonStyle())
    }

    private func populatedCompactZone(_ items: [NotchDropItem]) -> some View {
        VStack(spacing: 5) {
            HStack(spacing: 5) {
                Button(action: onOpenFullTray) {
                    HStack(spacing: 4) {
                        Image(systemName: "tray.fill")
                            .font(.system(size: 9, weight: .semibold))
                            .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.55))
                        Text(verbatim: "\(items.count)")
                            .font(.system(size: 10, weight: .semibold).monospacedDigit())
                            .foregroundStyle(.white.opacity(0.75))
                            .contentTransition(.numericText(value: Double(items.count)))
                    }
                }
                .buttonStyle(NotchTactileButtonStyle())
                .accessibilityLabel(String(localized: "Tray"))
                Spacer(minLength: 2)
                if isShelfEnabled {
                    Button(action: onSendToShelf) {
                        HStack(spacing: 3) {
                            Image(systemName: "square.stack.3d.up.fill")
                                .font(.system(size: 8.5, weight: .semibold))
                            Text("Shelf")
                                .font(.system(size: 9.5, weight: .semibold))
                        }
                        .foregroundStyle(.white.opacity(0.92))
                        .padding(.horizontal, 6)
                        .padding(.vertical, 2.5)
                        .background(Color.accentColor.opacity(0.28), in: Capsule())
                        .overlay(Capsule().stroke(Color.accentColor.opacity(0.45), lineWidth: 0.5))
                    }
                    .buttonStyle(NotchTactileButtonStyle())
                    .accessibilityLabel(String(localized: "Move to \(String(localized: "Shelf"))"))
                }
                Button {
                    target.clear()
                } label: {
                    Image(systemName: "trash")
                        .font(.system(size: 9, weight: .semibold))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 18, height: 18)
                        .background(.white.opacity(0.08), in: Circle())
                }
                .buttonStyle(NotchTactileButtonStyle())
                .accessibilityLabel(String(localized: "Clear"))
            }
            .padding(.horizontal, 8)
            .padding(.top, 6)

            ScrollView(.horizontal, showsIndicators: false) {
                HStack(spacing: 6) {
                    ForEach(items) { item in
                        NotchDropThumbnailTile(
                            item: item,
                            compact: true,
                            isShelfEnabled: isShelfEnabled,
                            onOpen: { target.open(item) },
                            onReveal: { target.revealInFinder(item) },
                            onRemove: { target.remove(id: item.id) },
                            onSendToShelf: { onSendItemToShelf(item) })
                        .transition(NotchDropThumbnailTile.insertion(reduceMotion: reduceMotion))
                    }
                }
                .padding(.horizontal, 8)
                .padding(.bottom, 6)
            }
        }
        .background {
            RoundedRectangle(cornerRadius: 14, style: .continuous)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.14) : Color.white.opacity(0.055))
                .overlay(
                    RoundedRectangle(cornerRadius: 14, style: .continuous)
                        .stroke(
                            isDropTargeted ? Color.accentColor.opacity(0.8) : .white.opacity(0.1),
                            lineWidth: isDropTargeted ? 1 : 0.5))
        }
    }
}

/// Async QuickLook thumbnail tile with specular rim and hover-revealed remove badge.
private struct NotchDropThumbnailTile: View {
    let item: NotchDropItem
    let compact: Bool
    let isShelfEnabled: Bool
    let onOpen: () -> Void
    let onReveal: () -> Void
    let onRemove: () -> Void
    let onSendToShelf: () -> Void

    @State private var thumbnail: NotchDropThumbnail?
    @State private var isHovered = false

    private var previewSize: CGFloat { compact ? 44 : 56 }

    static func insertion(reduceMotion: Bool) -> AnyTransition {
        reduceMotion ? .opacity : .scale(scale: 0.6).combined(with: .opacity)
    }
    private var tileWidth: CGFloat { compact ? 58 : 78 }

    var body: some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: compact ? 3 : 4) {
                thumbnailSurface
                Text(verbatim: item.displayName)
                    .font(.system(size: compact ? 9.5 : 10.5, weight: .medium))
                    .foregroundStyle(.white.opacity(0.9))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if !compact, let size = item.formattedSize {
                    Text(verbatim: size)
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.48))
                        .lineLimit(1)
                }
            }
            .frame(width: tileWidth)
            .padding(.vertical, compact ? 2 : 5)
            .padding(.horizontal, compact ? 2 : 4)
            .background(
                Color.white.opacity(isHovered ? 0.08 : 0.0),
                in: RoundedRectangle(cornerRadius: 11, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 11, style: .continuous))
            .onTapGesture(perform: onOpen)
            .onDrag {
                NSItemProvider(object: item.url as NSURL)
            }
            .contextMenu {
                Button("Open", action: onOpen)
                Button("Reveal in Finder", action: onReveal)
                if isShelfEnabled {
                    Button("Move to \(String(localized: "Shelf"))", action: onSendToShelf)
                }
                Divider()
                Button("Remove", role: .destructive, action: onRemove)
            }

            Button(action: onRemove) {
                Image(systemName: "xmark")
                    .font(.system(size: 7.5, weight: .bold))
                    .foregroundStyle(.white)
                    .frame(width: 16, height: 16)
                    .background(.black.opacity(0.82), in: Circle())
                    .overlay(Circle().stroke(.white.opacity(0.28), lineWidth: 0.5))
            }
            .buttonStyle(NotchTactileButtonStyle())
            .offset(x: compact ? 2 : 0, y: compact ? -2 : 1)
            .opacity(isHovered ? 1 : 0)
            .scaleEffect(isHovered ? 1 : 0.72)
            .allowsHitTesting(isHovered)
            .accessibilityLabel(String(localized: "Remove Item"))
        }
        .onHover { hovering in
            withAnimation(NotchMicroMotion.ifEnabled(.spring(response: 0.22, dampingFraction: 0.8))) {
                isHovered = hovering
            }
        }
        .task(id: item.url) {
            if let cached = NotchDropThumbnailCache.cached(for: item.url, pixelSize: previewSize) {
                thumbnail = cached
                return
            }
            thumbnail = await NotchDropThumbnailCache.load(for: item.url, pixelSize: previewSize)
        }
    }

    private var thumbnailSurface: some View {
        let shape = RoundedRectangle(cornerRadius: 10, style: .continuous)
        let resolved = thumbnail ?? NotchDropThumbnailCache.cached(for: item.url, pixelSize: previewSize)
        return ZStack {
            shape.fill(.white.opacity(0.07))
            if let resolved {
                if resolved.isPreview {
                    Image(nsImage: resolved.image)
                        .resizable()
                        .scaledToFill()
                } else {
                    Image(nsImage: resolved.image)
                        .resizable()
                        .scaledToFit()
                        .padding(compact ? 6 : 8)
                }
            } else {
                Image(systemName: item.isDirectory ? "folder.fill" : "doc.fill")
                    .font(.system(size: compact ? 15 : 18, weight: .medium))
                    .foregroundStyle(.white.opacity(0.32))
            }
        }
        .frame(width: previewSize, height: previewSize)
        .clipShape(shape)
        .overlay(
            shape.strokeBorder(
                LinearGradient(
                    colors: [
                        .white.opacity(isHovered ? 0.34 : 0.22),
                        .white.opacity(isHovered ? 0.12 : 0.06)
                    ],
                    startPoint: .topLeading,
                    endPoint: .bottomTrailing),
                lineWidth: 0.5))
        .shadow(color: .black.opacity(0.35), radius: 4, y: 2)
    }
}
