import PDFKit
import SwiftUI

struct PDFPreviewView: View {
    let url: URL
    let pageCount: Int
    @Binding var showFindBar: Bool
    @Binding var findQuery: String

    @State private var currentPage = 1
    @State private var totalPages: Int
    @State private var matchCount = 0
    @State private var activeMatchIndex = 0
    @State private var commandToken = UUID()
    @State private var pendingCommand: PDFCommand?
    @FocusState private var findFieldFocused: Bool

    enum PDFCommand: Equatable {
        case previousPage
        case nextPage
        case zoomIn
        case zoomOut
        case zoomFit
        case search(query: String, index: Int)
    }

    init(url: URL, pageCount: Int, showFindBar: Binding<Bool>, findQuery: Binding<String>) {
        self.url = url
        self.pageCount = pageCount
        self._showFindBar = showFindBar
        self._findQuery = findQuery
        self._totalPages = State(initialValue: max(1, pageCount))
    }

    var body: some View {
        VStack(spacing: 0) {
            if showFindBar {
                findBar
                Divider()
            }

            NativePDFSurface(
                url: url,
                command: pendingCommand,
                commandToken: commandToken,
                onPageChange: { page, total in
                    currentPage = page
                    totalPages = max(1, total)
                },
                onSearchResults: { count in
                    matchCount = count
                }
            )
            .frame(maxWidth: .infinity, maxHeight: .infinity)

            Divider()
            footerBar
        }
        .onChange(of: showFindBar) { _, visible in
            if visible {
                findFieldFocused = true
            } else {
                matchCount = 0
                activeMatchIndex = 0
                issue(.search(query: "", index: 0))
            }
        }
        .onChange(of: findQuery) { _, query in
            activeMatchIndex = 0
            issue(.search(query: query, index: 0))
        }
    }

    private var findBar: some View {
        HStack(spacing: Theme.Spacing.sm) {
            Image(systemName: "magnifyingglass")
                .foregroundStyle(.secondary)
            TextField(String(localized: "Search PDF…"), text: $findQuery)
                .textFieldStyle(.plain)
                .focused($findFieldFocused)
                .onSubmit { stepMatch(1) }

            if !findQuery.isEmpty {
                let matchLabel = matchCount == 0
                    ? String(localized: "0 matches")
                    : "\(activeMatchIndex + 1) / \(matchCount)"
                Text(verbatim: matchLabel)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
            }

            Button { stepMatch(-1) } label: { Image(systemName: "chevron.up") }
                .buttonStyle(.borderless)
                .disabled(matchCount == 0)

            Button { stepMatch(1) } label: { Image(systemName: "chevron.down") }
                .buttonStyle(.borderless)
                .disabled(matchCount == 0)

            Button { showFindBar = false } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(.secondary)
            }
            .buttonStyle(.borderless)
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private var footerBar: some View {
        HStack(spacing: Theme.Spacing.md) {
            Button { issue(.previousPage) } label: { Image(systemName: "chevron.left") }
                .buttonStyle(.borderless)
                .disabled(currentPage <= 1)

            Text("Page \(currentPage) of \(totalPages)")
                .font(.caption.monospacedDigit())
                .foregroundStyle(.secondary)

            Button { issue(.nextPage) } label: { Image(systemName: "chevron.right") }
                .buttonStyle(.borderless)
                .disabled(currentPage >= totalPages)

            Spacer()

            Button { showFindBar.toggle() } label: {
                Label("Find", systemImage: "magnifyingglass")
                    .font(.caption)
            }
            .buttonStyle(.borderless)

            HStack(spacing: Theme.Spacing.xs) {
                Button { issue(.zoomOut) } label: { Image(systemName: "minus.magnifyingglass") }
                    .buttonStyle(.borderless)
                Button { issue(.zoomFit) } label: {
                    Text("Fit")
                        .font(.caption)
                }
                .buttonStyle(.borderless)
                Button { issue(.zoomIn) } label: { Image(systemName: "plus.magnifyingglass") }
                    .buttonStyle(.borderless)
            }
        }
        .padding(.horizontal, Theme.Spacing.xl)
        .padding(.vertical, Theme.Spacing.sm)
        .background(.bar)
    }

    private func issue(_ command: PDFCommand) {
        pendingCommand = command
        commandToken = UUID()
    }

    private func stepMatch(_ delta: Int) {
        guard matchCount > 0 else { return }
        activeMatchIndex = (activeMatchIndex + delta + matchCount) % matchCount
        issue(.search(query: findQuery, index: activeMatchIndex))
    }
}

private struct NativePDFSurface: NSViewRepresentable {
    let url: URL
    let command: PDFPreviewView.PDFCommand?
    let commandToken: UUID
    let onPageChange: (Int, Int) -> Void
    let onSearchResults: (Int) -> Void

    func makeNSView(context: Context) -> PDFView {
        let view = PDFView()
        view.autoScales = true
        view.displayMode = .singlePageContinuous
        view.displaysPageBreaks = true
        context.coordinator.observe(view: view, onPageChange: onPageChange)
        return view
    }

    func updateNSView(_ view: PDFView, context: Context) {
        if view.document?.documentURL != url {
            let doc = PDFDocument(url: url)
            view.document = doc
            view.autoScales = true
            context.coordinator.lastMatches = []
            context.coordinator.lastQuery = ""
            onPageChange(1, doc?.pageCount ?? 1)
        }

        guard let command, context.coordinator.lastToken != commandToken else { return }
        context.coordinator.lastToken = commandToken
        switch command {
        case .previousPage:
            view.goToPreviousPage(nil)
        case .nextPage:
            view.goToNextPage(nil)
        case .zoomIn:
            view.autoScales = false
            view.scaleFactor = min(6.0, view.scaleFactor * 1.25)
        case .zoomOut:
            view.autoScales = false
            view.scaleFactor = max(0.25, view.scaleFactor / 1.25)
        case .zoomFit:
            view.autoScales = true
        case .search(let query, let index):
            guard let doc = view.document else { return }
            if query.isEmpty {
                view.highlightedSelections = nil
                context.coordinator.lastMatches = []
                context.coordinator.lastQuery = ""
                onSearchResults(0)
                return
            }
            if context.coordinator.lastQuery != query {
                context.coordinator.lastQuery = query
                context.coordinator.lastMatches = doc.findString(query, withOptions: [.caseInsensitive])
                view.highlightedSelections = context.coordinator.lastMatches
                onSearchResults(context.coordinator.lastMatches.count)
            }
            if index >= 0, index < context.coordinator.lastMatches.count {
                let selection = context.coordinator.lastMatches[index]
                view.setCurrentSelection(selection, animate: true)
                view.go(to: selection)
            }
        }
    }

    static func dismantleNSView(_ view: PDFView, coordinator: Coordinator) {
        coordinator.stopObserving()
        view.highlightedSelections = nil
        view.document = nil
    }

    func makeCoordinator() -> Coordinator { Coordinator() }

    @MainActor
    final class Coordinator {
        var lastToken: UUID?
        var lastQuery = ""
        var lastMatches: [PDFSelection] = []
        private var observer: NotificationToken?
        private var pageChangeHandler: ((Int, Int) -> Void)?

        func observe(view: PDFView, onPageChange: @escaping (Int, Int) -> Void) {
            pageChangeHandler = onPageChange
            let center = NotificationCenter.default
            let token = center.addObserver(
                forName: .PDFViewPageChanged,
                object: view,
                queue: .main
            ) { [weak self, weak view] _ in
                Task { @MainActor in
                    guard let self, let view, let doc = view.document, let page = view.currentPage else {
                        return
                    }
                    let idx = doc.index(for: page)
                    self.pageChangeHandler?(idx + 1, doc.pageCount)
                }
            }
            observer = NotificationToken(token, center: center)
        }

        func stopObserving() {
            observer = nil
            pageChangeHandler = nil
            lastMatches = []
        }
    }
}
