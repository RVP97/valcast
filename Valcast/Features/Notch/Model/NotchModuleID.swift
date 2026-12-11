import Foundation

enum NotchModuleID: String, CaseIterable, Identifiable, Hashable, Sendable {
    case home
    case nowPlaying
    case volume
    case calendar
    case timers
    case keepAwake
    case battery
    case microphone
    case displays
    case dropTray
    case agents

    var id: String { rawValue }
}

struct NotchDropItem: Identifiable, Codable, Equatable, Hashable, Sendable {
    let id: UUID
    let url: URL
    let displayName: String
    let fileSize: Int64?
    let isDirectory: Bool
    let addedAt: Date

    init(
        id: UUID = UUID(),
        url: URL,
        displayName: String? = nil,
        fileSize: Int64? = nil,
        isDirectory: Bool = false,
        addedAt: Date = .now
    ) {
        self.id = id
        self.url = url
        self.displayName = displayName ?? url.lastPathComponent
        self.fileSize = fileSize
        self.isDirectory = isDirectory
        self.addedAt = addedAt
    }

    var formattedSize: String? {
        guard let fileSize, !isDirectory else { return nil }
        return ByteCountFormatter.string(fromByteCount: fileSize, countStyle: .file)
    }
}
