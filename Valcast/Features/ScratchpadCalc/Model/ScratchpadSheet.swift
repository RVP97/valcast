import Foundation

struct ScratchpadSheet: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String
    var content: String
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String,
        content: String = "",
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.content = content
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var previewLine: String {
        for raw in ScratchpadSheetEngine.splitLines(content) {
            let trimmed = raw.trimmingCharacters(in: .whitespaces)
            if !trimmed.isEmpty {
                return trimmed.hasPrefix("#")
                    ? trimmed.drop(while: { $0 == "#" || $0 == " " }).description
                    : trimmed
            }
        }
        return ""
    }
}

struct ScratchpadSheetCollection: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var activeSheetID: UUID?
    var sheets: [ScratchpadSheet]

    init(version: Int = Self.currentVersion, activeSheetID: UUID? = nil, sheets: [ScratchpadSheet] = []) {
        self.version = version
        self.activeSheetID = activeSheetID
        self.sheets = sheets
    }

    static func starter(now: Date = Date()) -> ScratchpadSheetCollection {
        let sheet = ScratchpadSheet(
            title: String(localized: "Quick Calculations"),
            content: """
                # Budget & Tax
                price = $250
                tax = 16%
                total = price + tax
                3 coffees at $4.50 + 15% tip

                # Monthly Expenses
                Rent: $1800 / 2
                Utilities: $120
                Internet: $65
                sum
                avg

                # Units & CSS
                5 m + 30 cm
                100 km / 2 hours
                24 px in em
                20 C in F

                # Dates & Colors
                today + 3 weeks
                3:30pm EST in CDMX
                #ff5733 in rgb
                """,
            createdAt: now,
            updatedAt: now
        )
        return ScratchpadSheetCollection(activeSheetID: sheet.id, sheets: [sheet])
    }
}
