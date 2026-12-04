import Foundation

@MainActor
@Observable
final class ScratchpadCalcStore {
    private(set) var sheets: [ScratchpadSheet] = []
    private(set) var activeSheetID: UUID?
    private(set) var editorEpoch = 0
    private(set) var isLoaded = false

    @ObservationIgnored private let fileURL: URL
    @ObservationIgnored private var saveTask: Task<Void, Never>?
    @ObservationIgnored private var isDirty = false

    init(fileURL: URL? = nil) {
        self.fileURL =
            fileURL
            ?? AppPaths.applicationSupport().appending(
                path: "scratchpad-calc.json", directoryHint: .notDirectory)
    }

    var activeSheet: ScratchpadSheet? {
        guard let activeSheetID else { return sheets.first }
        return sheets.first(where: { $0.id == activeSheetID }) ?? sheets.first
    }

    var activeContent: String {
        activeSheet?.content ?? ""
    }

    var activeTitle: String {
        activeSheet?.title ?? String(localized: "Untitled Sheet")
    }

    func ensureLoaded() {
        guard !isLoaded else { return }
        if let data = try? Data(contentsOf: fileURL),
            let decoded = try? makeDecoder().decode(ScratchpadSheetCollection.self, from: data),
            !decoded.sheets.isEmpty
        {
            sheets = decoded.sheets
            activeSheetID = decoded.activeSheetID ?? decoded.sheets.first?.id
        } else {
            let starter = ScratchpadSheetCollection.starter()
            sheets = starter.sheets
            activeSheetID = starter.activeSheetID
            isDirty = true
            writeToDiskNow()
        }
        isLoaded = true
        editorEpoch &+= 1
    }

    func updateActiveContent(_ content: String) {
        guard isLoaded, let index = activeIndex else { return }
        guard sheets[index].content != content else { return }
        sheets[index].content = content
        sheets[index].updatedAt = Date()
        scheduleSave()
    }

    @discardableResult
    func createSheet(title: String? = nil, content: String = "") -> ScratchpadSheet {
        ensureLoaded()
        let nextTitle = title ?? defaultNewSheetTitle()
        let sheet = ScratchpadSheet(title: nextTitle, content: content)
        sheets.insert(sheet, at: 0)
        activeSheetID = sheet.id
        editorEpoch &+= 1
        scheduleSave()
        return sheet
    }

    func selectSheet(id: UUID) {
        guard isLoaded, sheets.contains(where: { $0.id == id }), activeSheetID != id else { return }
        activeSheetID = id
        editorEpoch &+= 1
        scheduleSave()
    }

    func selectSheet(at index: Int) {
        guard isLoaded, sheets.indices.contains(index) else { return }
        selectSheet(id: sheets[index].id)
    }

    func renameSheet(id: UUID, to rawTitle: String) {
        guard let index = sheets.firstIndex(where: { $0.id == id }) else { return }
        let trimmed = rawTitle.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty, sheets[index].title != trimmed else { return }
        sheets[index].title = trimmed
        sheets[index].updatedAt = Date()
        scheduleSave()
    }

    @discardableResult
    func duplicateSheet(id: UUID) -> ScratchpadSheet? {
        guard let source = sheets.first(where: { $0.id == id }) else { return nil }
        let copyTitle = String(localized: "\(source.title) Copy")
        let duplicate = ScratchpadSheet(title: copyTitle, content: source.content)
        if let idx = sheets.firstIndex(where: { $0.id == id }) {
            sheets.insert(duplicate, at: idx + 1)
        } else {
            sheets.insert(duplicate, at: 0)
        }
        activeSheetID = duplicate.id
        editorEpoch &+= 1
        scheduleSave()
        return duplicate
    }

    func deleteSheet(id: UUID) {
        guard let index = sheets.firstIndex(where: { $0.id == id }) else { return }
        sheets.remove(at: index)
        if sheets.isEmpty {
            let fresh = ScratchpadSheet(title: String(localized: "Sheet 1"))
            sheets = [fresh]
            activeSheetID = fresh.id
        } else if activeSheetID == id {
            let nextIndex = min(index, sheets.count - 1)
            activeSheetID = sheets[nextIndex].id
        }
        editorEpoch &+= 1
        scheduleSave()
    }

    func upsertSynced(_ sheet: ScratchpadSheet) {
        ensureLoaded()
        if let index = sheets.firstIndex(where: { $0.id == sheet.id }) {
            guard sheets[index] != sheet else { return }
            sheets[index] = sheet
        } else {
            sheets.insert(sheet, at: 0)
        }
        editorEpoch &+= 1
        writeToDiskNow()
    }

    func removeSynced(id: UUID) {
        ensureLoaded()
        guard let index = sheets.firstIndex(where: { $0.id == id }) else { return }
        sheets.remove(at: index)
        if sheets.isEmpty {
            let fresh = ScratchpadSheet(title: String(localized: "Sheet 1"))
            sheets = [fresh]
            activeSheetID = fresh.id
        } else if activeSheetID == id {
            activeSheetID = sheets[min(index, sheets.count - 1)].id
        }
        editorEpoch &+= 1
        writeToDiskNow()
    }

    func filteredSheets(matching query: String) -> [ScratchpadSheet] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return sheets }
        return sheets.filter {
            $0.title.localizedCaseInsensitiveContains(trimmed)
                || $0.content.localizedCaseInsensitiveContains(trimmed)
        }
    }

    /// Flushes any debounced edits synchronously so closing or quitting never drops changes.
    func flush() {
        saveTask?.cancel()
        saveTask = nil
        guard isDirty, isLoaded else { return }
        writeToDiskNow()
    }

    /// Releases all in-memory sheet state after flushing so disabled mode holds zero memory.
    func stop() {
        flush()
        sheets = []
        activeSheetID = nil
        isLoaded = false
        editorEpoch &+= 1
    }

    private var activeIndex: Int? {
        if let activeSheetID, let idx = sheets.firstIndex(where: { $0.id == activeSheetID }) {
            return idx
        }
        return sheets.isEmpty ? nil : 0
    }

    private func defaultNewSheetTitle() -> String {
        let existing = Set(sheets.map(\.title))
        for number in 1...999 {
            let candidate = String(localized: "Sheet \(number)")
            if !existing.contains(candidate) { return candidate }
        }
        return String(localized: "New Sheet")
    }

    private func scheduleSave() {
        isDirty = true
        saveTask?.cancel()
        saveTask = Task { [weak self] in
            try? await Task.sleep(for: .milliseconds(300))
            guard !Task.isCancelled, let self else { return }
            self.writeToDiskNow()
        }
    }

    private func writeToDiskNow() {
        isDirty = false
        let collection = ScratchpadSheetCollection(
            version: ScratchpadSheetCollection.currentVersion,
            activeSheetID: activeSheetID,
            sheets: sheets
        )
        guard let data = try? makeEncoder().encode(collection) else { return }
        try? data.write(to: fileURL, options: .atomic)
    }

    private func makeEncoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    private func makeDecoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }
}
