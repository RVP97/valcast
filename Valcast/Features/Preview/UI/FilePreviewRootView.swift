import AppKit
import SwiftUI

struct FilePreviewRootView: View {
    let coordinator: FilePreviewCoordinator

    private var session: FilePreviewSession { coordinator.session }

    var body: some View {
        @Bindable var session = session

        VStack(spacing: 0) {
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
        .navigationTitle(session.currentURL?.lastPathComponent ?? String(localized: "Preview"))
        .navigationSubtitle(windowSubtitle)
        .toolbar { windowToolbar(session: $session) }
    }

    @ToolbarContentBuilder
    private func windowToolbar(session: Bindable<FilePreviewSession>) -> some ToolbarContent {
        if coordinator.session.urls.count > 1 {
            ToolbarItemGroup(placement: .navigation) {
                Button {
                    coordinator.stepFile(by: -1)
                } label: {
                    Label("Previous File", systemImage: "chevron.left")
                }
                .disabled(!coordinator.session.canStepPrevious)
                .help("Previous File")

                Button {
                    coordinator.stepFile(by: 1)
                } label: {
                    Label("Next File", systemImage: "chevron.right")
                }
                .disabled(!coordinator.session.canStepNext)
                .help("Next File")
            }
        }

        let modes = coordinator.session.availableViewModes.filter { $0 != .hex }
        if modes.count > 1 {
            ToolbarItem(placement: .principal) {
                Picker("View", selection: visibleModeSelection(session.viewMode)) {
                    ForEach(modes, id: \.self) { mode in
                        Text(mode.title).tag(Optional(mode))
                    }
                }
                .pickerStyle(.segmented)
                .labelsHidden()
            }
        }

        ToolbarItemGroup(placement: .primaryAction) {
            Button {
                coordinator.openCurrentInDefaultApp()
            } label: {
                Label("Open in Default App", systemImage: "arrow.up.forward.app")
            }
            .help("Open in Default App")

            if let url = coordinator.session.currentURL {
                ShareLink(item: url) {
                    Label("Share", systemImage: "square.and.arrow.up")
                }
                .help("Share")
            }

            moreMenu(session: session)
        }

        ToolbarItem(placement: .primaryAction) {
            Toggle(isOn: session.showInspector) {
                Label("Inspector", systemImage: "info.circle")
            }
            .help("Toggle Inspector (⌘I)")
        }
    }

    private func moreMenu(session: Bindable<FilePreviewSession>) -> some View {
        Menu {
            Button("Reveal in Finder", systemImage: "folder") {
                coordinator.revealCurrentInFinder()
            }
            Button("Copy Path", systemImage: "link") {
                coordinator.copyCurrentPath()
            }
            if coordinator.session.availableViewModes.contains(.hex) {
                Divider()
                Toggle("Show Raw Bytes", systemImage: "memorychip", isOn: rawBytesToggle(session.viewMode))
            }
        } label: {
            Label("More", systemImage: "ellipsis")
        }
        .menuIndicator(.hidden)
        .help("More")
    }

    /// Hex is reached from the More menu, so the segmented control shows nothing selected while it is.
    private func visibleModeSelection(
        _ mode: Binding<FilePreviewViewMode>
    ) -> Binding<FilePreviewViewMode?> {
        Binding(
            get: { mode.wrappedValue == .hex ? nil : mode.wrappedValue },
            set: { if let newValue = $0 { mode.wrappedValue = newValue } })
    }

    private func rawBytesToggle(_ mode: Binding<FilePreviewViewMode>) -> Binding<Bool> {
        Binding(
            get: { mode.wrappedValue == .hex },
            set: { isOn in
                mode.wrappedValue = isOn ? .hex : .rendered
                if isOn { coordinator.ensureHexPageLoaded(pageIndex: coordinator.session.hexPage) }
            })
    }

    private var windowSubtitle: String {
        guard let doc = coordinator.session.document else { return "" }
        if doc.metadata.isDirectory && doc.payload != .quickLook { return String(localized: "Folder") }
        return "\(doc.kind.formatBadge) · \(doc.metadata.formattedSize)"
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
