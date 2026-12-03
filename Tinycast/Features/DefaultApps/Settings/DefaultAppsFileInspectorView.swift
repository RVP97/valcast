import SwiftUI
import UniformTypeIdentifiers

/// Drop zone and file picker that inspects any file's exact UTType, supertypes, and handlers.
struct DefaultAppsFileInspectorView: View {
    let session: DefaultAppsSession
    let enabled: Bool

    @State private var isDropTargeted = false

    var body: some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.lg) {
            dropZone
            if let inspected = session.inspectedFile {
                inspectedDetails(inspected)
            }
        }
    }

    private var dropZone: some View {
        HStack(spacing: Theme.Spacing.xl) {
            Image(systemName: isDropTargeted ? "arrow.down.doc.fill" : "doc.viewfinder")
                .font(.title2)
                .foregroundStyle(isDropTargeted ? Color.accentColor : Color.secondary)
                .frame(width: 28)

            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text("Drop or pick any file to inspect")
                    .font(.headline)
                Text("Reveals its exact UTType, extension, current default handler, and all registered apps.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Spacer(minLength: Theme.Spacing.md)

            Button("Choose File…") {
                guard let url = DefaultAppsService.chooseFileToInspect() else { return }
                Task { await session.inspectFile(at: url) }
            }
            .disabled(!enabled || session.isApplying)
        }
        .padding(Theme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(isDropTargeted ? Color.accentColor.opacity(0.10) : Color.secondary.opacity(0.06))
        )
        .overlay(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .strokeBorder(
                    isDropTargeted ? Color.accentColor : Color.secondary.opacity(0.22),
                    style: StrokeStyle(lineWidth: isDropTargeted ? 1.5 : 1, dash: [5, 4]))
        )
        .onDrop(of: [.fileURL], isTargeted: $isDropTargeted) { providers in
            guard enabled, let provider = providers.first else { return false }
            provider.loadItem(forTypeIdentifier: UTType.fileURL.identifier, options: nil) { item, _ in
                let url: URL? = {
                    if let data = item as? Data {
                        return URL(dataRepresentation: data, relativeTo: nil)
                    }
                    return item as? URL
                }()
                guard let url else { return }
                Task { @MainActor in
                    await session.inspectFile(at: url)
                }
            }
            return true
        }
    }

    @ViewBuilder
    private func inspectedDetails(_ inspected: InspectedFileAssociation) -> some View {
        VStack(alignment: .leading, spacing: Theme.Spacing.md) {
            HStack(spacing: Theme.Spacing.md) {
                EntryIconView(
                    source: .file(stamp: FileIconStamp.value(for: inspected.fileURL)),
                    fileURL: inspected.fileURL)
                    .frame(width: 28, height: 28)

                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text(verbatim: inspected.fileName)
                        .font(.headline)
                        .lineLimit(1)
                    Text(verbatim: inspected.filePath)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .lineLimit(1)
                        .truncationMode(.middle)
                }

                Spacer()

                Button {
                    session.clearInspectedFile()
                } label: {
                    Image(systemName: "xmark.circle.fill")
                        .foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help("Clear inspected file")
                .accessibilityLabel("Clear inspected file")
            }

            Divider()

            Grid(alignment: .leading, horizontalSpacing: Theme.Spacing.xl, verticalSpacing: Theme.Spacing.sm) {
                if let uti = inspected.utTypeIdentifier {
                    GridRow {
                        Text("UTType")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        HStack(spacing: Theme.Spacing.sm) {
                            Text(verbatim: uti)
                                .font(.caption.monospaced())
                                .textSelection(.enabled)
                            if let desc = inspected.utTypeDescription, !desc.isEmpty {
                                Text(verbatim: "(\(desc))")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                            }
                        }
                    }
                }
                if let ext = inspected.fileExtension {
                    GridRow {
                        Text("Extension")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(verbatim: ".\(ext)")
                            .font(.caption.monospaced())
                    }
                }
                if !inspected.supertypeIdentifiers.isEmpty {
                    GridRow {
                        Text("Conforms to")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(verbatim: inspected.supertypeIdentifiers.prefix(4).joined(separator: ", "))
                            .font(.caption.monospaced())
                            .foregroundStyle(.secondary)
                            .lineLimit(2)
                    }
                }
            }

            Divider()

            HStack {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("All files of this type")
                        .font(.subheadline)
                    if inspected.hasPerFileOverride {
                        Text("This file currently has a per-file override")
                            .font(.caption)
                            .foregroundStyle(.orange)
                    }
                }
                Spacer()
                DefaultAppPickerMenu(
                    currentApp: inspected.contentTypeDefaultApp,
                    candidates: inspected.candidates,
                    disabled: !enabled || session.isApplying,
                    onSelect: { app in
                        Task { _ = await session.applyContentTypeOfInspectedFile(app, inspected: inspected) }
                    },
                    onChooseOther: {
                        guard let app = DefaultAppsService.chooseApplication() else { return }
                        Task { _ = await session.applyContentTypeOfInspectedFile(app, inspected: inspected) }
                    })
            }

            HStack {
                VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                    Text("Only this file")
                        .font(.subheadline)
                    Text("Overrides the default handler for this single file on disk.")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Spacer()
                DefaultAppPickerMenu(
                    currentApp: inspected.fileSpecificApp,
                    candidates: inspected.candidates,
                    disabled: !enabled || session.isApplying,
                    onSelect: { app in
                        Task { _ = await session.applySingleFileOverride(app, fileURL: inspected.fileURL) }
                    },
                    onChooseOther: {
                        guard let app = DefaultAppsService.chooseApplication() else { return }
                        Task { _ = await session.applySingleFileOverride(app, fileURL: inspected.fileURL) }
                    })
            }
        }
        .padding(Theme.Spacing.xl)
        .background(
            RoundedRectangle(cornerRadius: Theme.Radius.card, style: .continuous)
                .fill(Color.secondary.opacity(0.05))
        )
    }
}
