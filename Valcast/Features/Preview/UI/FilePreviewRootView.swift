import AppKit
import SwiftUI

struct FilePreviewRootView: View {
    let coordinator: FilePreviewCoordinator

    private var session: FilePreviewSession { coordinator.session }

    var body: some View {
        @Bindable var session = session

        VStack(spacing: 0) {
            headerToolbar(session: $session)
            Divider()

            if let doc = session.document, doc.isTruncated {
                truncationBanner(document: doc)
                Divider()
            }

            HStack(spacing: 0) {
                mainStage(session: $session)
                    .frame(maxWidth: .infinity, maxHeight: .infinity)

                if session.showInspector, let doc = session.document {
                    HStack(spacing: 0) {
                        Divider()
                        FilePreviewInspectorView(
                            document: doc,
                            sha256: session.computedSHA256,
                            isComputingSHA256: session.isComputingSHA256,
                            onComputeSHA256: { coordinator.computeSHA256() },
                            onCopyText: { text, message in
                                coordinator.copyText(text, hudMessage: message)
                            }
                        )
                        .frame(width: 268)
                    }
                    .transition(.move(edge: .trailing).combined(with: .opacity))
                }
            }
            .animation(.spring(duration: 0.24, bounce: 0), value: session.showInspector)
        }
        .background(.background)
    }

    private func headerToolbar(session: Bindable<FilePreviewSession>) -> some View {
        HStack(spacing: Theme.Spacing.md) {
            // Reserve space for the macOS traffic lights inside the transparent titlebar.
            Color.clear.frame(width: 64, height: 1)

            if let url = coordinator.session.currentURL {
                Image(nsImage: NSWorkspace.shared.icon(forFile: url.path))
                    .resizable()
                    .frame(width: 20, height: 20)
            }

            VStack(alignment: .leading, spacing: 1) {
                Text(verbatim: coordinator.session.currentURL?.lastPathComponent ?? String(localized: "Preview"))
                    .font(.callout.weight(.semibold))
                    .lineLimit(1)
                    .truncationMode(.middle)
                if let doc = coordinator.session.document {
                    let isFolder = doc.metadata.isDirectory && doc.payload != .quickLook
                    HStack(spacing: Theme.Spacing.xs) {
                        Text(verbatim: isFolder ? String(localized: "Folder") : doc.kind.formatBadge)
                            .font(.caption2.weight(.semibold))
                            .foregroundStyle(Color.accentColor)
                            .padding(.horizontal, 5)
                            .padding(.vertical, 1)
                            .background(Capsule().fill(Color.accentColor.opacity(0.14)))
                        if !isFolder {
                            Text(verbatim: doc.metadata.formattedSize)
                                .font(.caption2.monospacedDigit())
                                .foregroundStyle(.secondary)
                        }
                    }
                }
            }

            Spacer(minLength: Theme.Spacing.sm)

            if coordinator.session.urls.count > 1 {
                HStack(spacing: Theme.Spacing.xs) {
                    Button {
                        coordinator.stepFile(by: -1)
                    } label: {
                        Image(systemName: "chevron.left")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!coordinator.session.canStepPrevious)
                    .help("Previous File")

                    Text(verbatim: "\(coordinator.session.currentIndex + 1) / \(coordinator.session.urls.count)")
                        .font(.caption.monospacedDigit())
                        .foregroundStyle(.secondary)

                    Button {
                        coordinator.stepFile(by: 1)
                    } label: {
                        Image(systemName: "chevron.right")
                    }
                    .buttonStyle(.borderless)
                    .disabled(!coordinator.session.canStepNext)
                    .help("Next File")
                }
            }

            let modes = coordinator.session.availableViewModes
            if modes.count > 1 {
                Picker(selection: session.viewMode) {
                    ForEach(modes, id: \.self) { mode in
                        Text(mode.title).tag(mode)
                    }
                } label: {
                    EmptyView()
                }
                .pickerStyle(.segmented)
                .labelsHidden()
                .frame(width: CGFloat(modes.count) * 68)
                .onChange(of: coordinator.session.viewMode) { _, newMode in
                    if newMode == .hex {
                        coordinator.ensureHexPageLoaded(pageIndex: coordinator.session.hexPage)
                    }
                }
            }

            HStack(spacing: Theme.Spacing.sm) {
                Button {
                    coordinator.openCurrentInDefaultApp()
                } label: {
                    Image(systemName: "arrow.up.forward.app")
                }
                .buttonStyle(.borderless)
                .help("Open in Default App")

                Button {
                    coordinator.revealCurrentInFinder()
                } label: {
                    Image(systemName: "folder")
                }
                .buttonStyle(.borderless)
                .help("Reveal in Finder")

                Button {
                    coordinator.copyCurrentPath()
                } label: {
                    Image(systemName: "link")
                }
                .buttonStyle(.borderless)
                .help("Copy Path")

                if let url = coordinator.session.currentURL {
                    ShareButton(url: url)
                        .frame(width: 22, height: 22)
                }

                Button {
                    coordinator.session.showInspector.toggle()
                } label: {
                    Image(systemName: "sidebar.right")
                        .foregroundStyle(coordinator.session.showInspector ? Color.accentColor : Color.secondary)
                }
                .buttonStyle(.borderless)
                .help("Toggle Inspector (⌘I)")
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.md)
        .fixedSize(horizontal: false, vertical: true)
        .background(.bar)
    }

    private func truncationBanner(document: FilePreviewDocument) -> some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "bolt.shield")
                .foregroundStyle(.orange)
            Text("Large file preview capped for speed (total size \(document.metadata.formattedSize)).")
                .font(.caption)
                .foregroundStyle(.secondary)
            Spacer()
            Button("Open Full File") {
                coordinator.openCurrentInDefaultApp()
            }
            .buttonStyle(.borderless)
            .font(.caption.weight(.medium))
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.xs)
        .background(Color.orange.opacity(0.10))
    }

    @ViewBuilder
    private func mainStage(session: Bindable<FilePreviewSession>) -> some View {
        if coordinator.session.isLoading {
            VStack(spacing: Theme.Spacing.md) {
                ProgressView()
                Text("Loading preview…")
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
        } else if let error = coordinator.session.errorMessage {
            ContentUnavailableView(
                String(localized: "Unable to Preview File"),
                systemImage: "exclamationmark.triangle",
                description: Text(verbatim: error)
            )
        } else if let doc = coordinator.session.document {
            switch coordinator.session.viewMode {
            case .hex:
                let slice = coordinator.session.hexSlice
                    ?? HexDumpModel.formatSlice(Data(), totalBytes: doc.metadata.byteCount)
                HexPreviewView(
                    slice: slice,
                    isLoading: coordinator.session.isLoadingHex,
                    magicDescription: doc.metadata.magicDescription,
                    fontSize: coordinator.session.codeFontSize,
                    onSelectPage: { page in
                        coordinator.loadHexPage(pageIndex: page)
                    },
                    onCopyText: { text, msg in
                        coordinator.copyText(text, hudMessage: msg)
                    }
                )

            case .source:
                let sourceText = doc.rawSourceText ?? ""
                let lang = sourceLanguage(for: doc.kind)
                let highlighted = CodeSyntaxHighlighter.highlight(
                    sourceText, language: lang, isTruncated: doc.isTruncated,
                    totalByteCount: doc.metadata.byteCount)
                CodePreviewView(
                    document: highlighted,
                    wordWrap: session.wordWrap,
                    showFindBar: session.showFindBar,
                    findQuery: session.findQuery,
                    fontSize: coordinator.session.codeFontSize,
                    onCopyAll: {
                        coordinator.copyText(sourceText, hudMessage: String(localized: "Copied source"))
                    }
                )

            case .rendered:
                renderedView(for: doc, session: session)
            }
        } else {
            ContentUnavailableView(
                String(localized: "No File Selected"),
                systemImage: "doc.text.magnifyingglass"
            )
        }
    }

    @ViewBuilder
    private func renderedView(
        for doc: FilePreviewDocument,
        session: Bindable<FilePreviewSession>
    ) -> some View {
        switch doc.payload {
        case .code(let codeDoc):
            CodePreviewView(
                document: codeDoc,
                wordWrap: session.wordWrap,
                showFindBar: session.showFindBar,
                findQuery: session.findQuery,
                fontSize: coordinator.session.codeFontSize,
                onCopyAll: {
                    coordinator.copyText(doc.rawSourceText ?? "", hudMessage: String(localized: "Copied code"))
                }
            )

        case .markdown(let mdDoc):
            MarkdownPreviewView(document: mdDoc) { snippet in
                coordinator.copyText(snippet, hudMessage: String(localized: "Copied code"))
            }

        case .structuredData(let treeDoc):
            StructuredDataPreviewView(document: treeDoc) { text, msg in
                coordinator.copyText(text, hudMessage: msg)
            }

        case .delimitedTable(let tableDoc):
            DelimitedTablePreviewView(document: tableDoc) { text, msg in
                coordinator.copyText(text, hudMessage: msg)
            }

        case .archive(let archiveDoc):
            ArchivePreviewView(document: archiveDoc)

        case .jupyterNotebook(let notebookDoc):
            JupyterNotebookPreviewView(document: notebookDoc) { snippet in
                coordinator.copyText(snippet, hudMessage: String(localized: "Copied cell"))
            }

        case .image(let imageMeta, let isSVG, let svgSource):
            ImagePreviewView(
                url: doc.url,
                metadata: imageMeta,
                isSVG: isSVG,
                svgSource: svgSource,
                backdrop: session.imageBackdrop
            )

        case .pdf(let pageCount):
            PDFPreviewView(
                url: doc.url,
                pageCount: pageCount,
                showFindBar: session.showFindBar,
                findQuery: session.findQuery
            )

        case .media(let mediaMeta, let isVideo):
            MediaPreviewView(url: doc.url, metadata: mediaMeta, isVideo: isVideo)

        case .font(let fontMeta):
            FontPreviewView(url: doc.url, metadata: fontMeta) { glyph in
                coordinator.copyText(glyph, hudMessage: String(localized: "Copied glyph"))
            }

        case .sqlite(let dbDoc):
            SQLitePreviewView(
                document: dbDoc,
                selectedTableName: coordinator.session.selectedSQLiteTable,
                currentPage: coordinator.session.sqliteTablePage ?? dbDoc.initialPage,
                isLoadingPage: coordinator.session.isLoadingSQLitePage,
                onSelectTable: { summary in
                    coordinator.selectSQLiteTable(summary)
                },
                onStepPage: { delta in
                    coordinator.stepSQLitePage(delta: delta)
                },
                onCopyText: { text, msg in
                    coordinator.copyText(text, hudMessage: msg)
                }
            )

        case .hexBinary(let slice):
            HexPreviewView(
                slice: coordinator.session.hexSlice ?? slice,
                isLoading: coordinator.session.isLoadingHex,
                magicDescription: doc.metadata.magicDescription,
                fontSize: coordinator.session.codeFontSize,
                onSelectPage: { page in
                    coordinator.loadHexPage(pageIndex: page)
                },
                onCopyText: { text, msg in
                    coordinator.copyText(text, hudMessage: msg)
                }
            )

        case .quickLook:
            QuickLookSurface(url: doc.url)
                .frame(maxWidth: .infinity, maxHeight: .infinity)

        case .directory(let items):
            directoryBrowserView(items: items)
        }
    }

    private func directoryBrowserView(items: [PreviewDirectoryItem]) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 2) {
                ForEach(items) { item in
                    Button {
                        let urls = items.map(\.url)
                        let idx = urls.firstIndex(of: item.url) ?? 0
                        coordinator.preview(urls: urls, initialIndex: idx)
                    } label: {
                        HStack(spacing: Theme.Spacing.md) {
                            Image(nsImage: NSWorkspace.shared.icon(forFile: item.url.path))
                                .resizable()
                                .frame(width: 20, height: 20)
                            Text(verbatim: item.name)
                                .lineLimit(1)
                                .truncationMode(.middle)
                            Spacer()
                            if !item.isDirectory {
                                Text(verbatim: HexDumpModel.formatByteCount(item.byteCount))
                                    .font(.caption.monospacedDigit())
                                    .foregroundStyle(.secondary)
                            }
                            Image(systemName: "chevron.right")
                                .font(.caption2)
                                .foregroundStyle(.tertiary)
                        }
                        .padding(.horizontal, Theme.Spacing.md)
                        .padding(.vertical, Theme.Spacing.sm)
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                }
            }
            .padding(Theme.Spacing.xl)
        }
    }

    private func sourceLanguage(for kind: PreviewFileKind) -> CodeLanguage {
        switch kind {
        case .code(let lang): lang
        case .markdown: .markdown
        case .structuredData(let format): format.codeLanguage
        case .delimitedTable: .plainText
        case .jupyterNotebook: .json
        case .image(let isSVG, _): isSVG ? .xml : .plainText
        default: .plainText
        }
    }
}

private struct ShareButton: NSViewRepresentable {
    let url: URL

    func makeNSView(context: Context) -> NSButton {
        let button = NSButton(
            image: NSImage(systemSymbolName: "square.and.arrow.up", accessibilityDescription: "Share")
                ?? NSImage(),
            target: context.coordinator,
            action: #selector(Coordinator.share(_:))
        )
        button.isBordered = false
        button.toolTip = String(localized: "Share")
        return button
    }

    func sizeThatFits(_ proposal: ProposedViewSize, nsView: NSButton, context: Context) -> CGSize? {
        CGSize(width: 22, height: 22)
    }

    func updateNSView(_ nsView: NSButton, context: Context) {
        context.coordinator.url = url
    }

    func makeCoordinator() -> Coordinator { Coordinator(url: url) }

    @MainActor
    final class Coordinator: NSObject {
        var url: URL

        init(url: URL) { self.url = url }

        @objc func share(_ sender: NSButton) {
            let picker = NSSharingServicePicker(items: [url])
            picker.show(relativeTo: sender.bounds, of: sender, preferredEdge: .minY)
        }
    }
}
