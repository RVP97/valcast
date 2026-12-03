import AppKit
import SwiftUI

struct NotchDropTrayView: View {
    let target: any NotchDropTarget
    let isDropTargeted: Bool

    var body: some View {
        let items = target.items
        if items.isEmpty {
            emptyDropZone
        } else {
            VStack(spacing: 6) {
                HStack {
                    Text("\(items.count) items staged")
                        .font(.caption.weight(.medium))
                        .foregroundStyle(.white.opacity(0.6))
                    Spacer()
                    Button("Clear") {
                        target.clear()
                    }
                    .buttonStyle(.plain)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.7))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 3)
                    .background(.white.opacity(0.08), in: Capsule())
                }
                .padding(.horizontal, 4)

                ScrollView(.horizontal, showsIndicators: false) {
                    HStack(spacing: 8) {
                        ForEach(items) { item in
                            itemTile(item)
                        }
                    }
                    .padding(.horizontal, 4)
                }
            }
        }
    }

    private var emptyDropZone: some View {
        VStack(spacing: 6) {
            Image(systemName: "tray.and.arrow.down.fill")
                .font(.title2)
                .foregroundStyle(isDropTargeted ? Color.accentColor : .white.opacity(0.5))
            Text(isDropTargeted ? "Release to Stage Files" : "Drop Files Here")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white)
            Text("Drag files into the notch to hold and move them between apps.")
                .font(.caption2)
                .foregroundStyle(.white.opacity(0.55))
                .lineLimit(1)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .padding(.vertical, 8)
        .background(
            RoundedRectangle(cornerRadius: 12, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : .white.opacity(0.18),
                    style: StrokeStyle(lineWidth: 1, dash: [5, 4]))
                .background(
                    (isDropTargeted ? Color.accentColor.opacity(0.14) : Color.white.opacity(0.03)),
                    in: RoundedRectangle(cornerRadius: 12, style: .continuous)))
    }

    private func itemTile(_ item: NotchDropItem) -> some View {
        ZStack(alignment: .topTrailing) {
            VStack(spacing: 4) {
                Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                    .resizable()
                    .scaledToFit()
                    .frame(width: 34, height: 34)
                Text(verbatim: item.displayName)
                    .font(.caption2.weight(.medium))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let size = item.formattedSize {
                    Text(verbatim: size)
                        .font(.system(size: 9).monospacedDigit())
                        .foregroundStyle(.white.opacity(0.45))
                        .lineLimit(1)
                }
            }
            .frame(width: 78, height: 74)
            .padding(.horizontal, 4)
            .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(RoundedRectangle(cornerRadius: 10, style: .continuous))
            .onTapGesture {
                target.open(item)
            }
            .onDrag {
                NSItemProvider(object: item.url as NSURL)
            }
            .contextMenu {
                Button("Open") { target.open(item) }
                Button("Reveal in Finder") { target.revealInFinder(item) }
                Divider()
                Button("Remove", role: .destructive) { target.remove(id: item.id) }
            }

            Button {
                target.remove(id: item.id)
            } label: {
                Image(systemName: "xmark.circle.fill")
                    .font(.system(size: 13))
                    .foregroundStyle(.white.opacity(0.55))
            }
            .buttonStyle(.plain)
            .padding(4)
            .accessibilityLabel(String(localized: "Remove Item"))
        }
    }
}
