import Foundation

enum ShelfLayoutMode: String, CaseIterable, Codable, Equatable, Sendable {
    case list
    case grid

    var title: String {
        switch self {
        case .list: return String(localized: "List")
        case .grid: return String(localized: "Grid")
        }
    }

    var systemImage: String {
        switch self {
        case .list: return "list.bullet"
        case .grid: return "square.grid.2x2"
        }
    }
}

enum ShelfColorTag: String, CaseIterable, Codable, Equatable, Sendable {
    case none
    case blue
    case purple
    case pink
    case red
    case orange
    case yellow
    case green

    var title: String {
        switch self {
        case .none: return String(localized: "None")
        case .blue: return String(localized: "Blue")
        case .purple: return String(localized: "Purple")
        case .pink: return String(localized: "Pink")
        case .red: return String(localized: "Red")
        case .orange: return String(localized: "Orange")
        case .yellow: return String(localized: "Yellow")
        case .green: return String(localized: "Green")
        }
    }
}

struct ShelfPoint: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
}

struct ShelfRect: Codable, Equatable, Sendable {
    var x: Double
    var y: Double
    var width: Double
    var height: Double

    var minX: Double { x }
    var maxX: Double { x + width }
    var minY: Double { y }
    var maxY: Double { y + height }
}

struct ShelfRecord: Identifiable, Codable, Equatable, Sendable {
    let id: UUID
    var title: String?
    var items: [ShelfItem]
    var isPinned: Bool
    var isExpanded: Bool
    var layoutMode: ShelfLayoutMode
    var colorTag: ShelfColorTag
    var origin: ShelfPoint?
    var createdAt: Date
    var updatedAt: Date

    init(
        id: UUID = UUID(),
        title: String? = nil,
        items: [ShelfItem] = [],
        isPinned: Bool = false,
        isExpanded: Bool = false,
        layoutMode: ShelfLayoutMode = .list,
        colorTag: ShelfColorTag = .none,
        origin: ShelfPoint? = nil,
        createdAt: Date = Date(),
        updatedAt: Date = Date()
    ) {
        self.id = id
        self.title = title
        self.items = items
        self.isPinned = isPinned
        self.isExpanded = isExpanded
        self.layoutMode = layoutMode
        self.colorTag = colorTag
        self.origin = origin
        self.createdAt = createdAt
        self.updatedAt = updatedAt
    }

    var isEmpty: Bool { items.isEmpty }

    var hasUndraggedItems: Bool {
        items.contains { !$0.wasDraggedOut }
    }

    var displayTitle: String {
        if let title, !title.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty {
            return title
        }
        if items.count == 1, let first = items.first {
            return first.title
        }
        if !items.isEmpty {
            return String(localized: "\(items.count) items")
        }
        return String(localized: "Shelf")
    }

    var totalFileSize: Int64? {
        let sizes = items.compactMap(\.fileSize)
        guard !sizes.isEmpty else { return nil }
        return sizes.reduce(0, +)
    }
}

struct ShelfStoreSnapshot: Codable, Equatable, Sendable {
    static let currentVersion = 1

    var version: Int
    var pinnedShelves: [ShelfRecord]
    var recentClosed: [ShelfRecord]
    var recentFolders: [String]

    init(
        version: Int = currentVersion,
        pinnedShelves: [ShelfRecord] = [],
        recentClosed: [ShelfRecord] = [],
        recentFolders: [String] = []
    ) {
        self.version = version
        self.pinnedShelves = pinnedShelves
        self.recentClosed = recentClosed
        self.recentFolders = recentFolders
    }
}

enum ShelfClosePolicy {
    static func needsConfirmation(for shelf: ShelfRecord) -> Bool {
        !shelf.isPinned && !shelf.isEmpty && shelf.hasUndraggedItems
    }

    static func shouldAutoCloseAfterDragOut(
        shelf: ShelfRecord, autoCloseEnabled: Bool
    ) -> Bool {
        autoCloseEnabled && !shelf.isPinned && shelf.isEmpty
    }
}
