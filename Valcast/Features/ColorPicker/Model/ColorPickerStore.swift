import Foundation
import Observation

enum ColorPickerFormat: String, CaseIterable, Identifiable, Sendable {
    case hex
    case rgba
    case hsl
    case oklch
    case swiftUI

    var id: String { rawValue }

    var title: String {
        switch self {
        case .hex: return String(localized: "Hex")
        case .rgba: return "RGBA"
        case .hsl: return "HSL"
        case .oklch: return "Oklch"
        case .swiftUI: return "SwiftUI"
        }
    }

    func formatted(_ color: ColorValue) -> String {
        switch self {
        case .hex:
            return ColorFormat.primary(for: color).string(for: color)
        case .rgba:
            return ColorFormat.rgba.string(for: color)
        case .hsl:
            return (color.hasAlpha ? ColorFormat.hslWithAlpha : ColorFormat.hsl).string(for: color)
        case .oklch:
            return ColorFormat.oklch.string(for: color)
        case .swiftUI:
            let r = String(format: "%.3f", color.red)
            let g = String(format: "%.3f", color.green)
            let b = String(format: "%.3f", color.blue)
            if color.hasAlpha {
                let a = String(format: "%.3f", color.alpha)
                return "Color(red: \(r), green: \(g), blue: \(b), opacity: \(a))"
            }
            return "Color(red: \(r), green: \(g), blue: \(b))"
        }
    }
}

struct PickedColor: Identifiable, Equatable, Codable, Sendable {
    let id: UUID
    let red: Double
    let green: Double
    let blue: Double
    let alpha: Double
    let createdAt: Date

    var value: ColorValue {
        ColorValue(red: red, green: green, blue: blue, alpha: alpha)
    }

    var hexString: String {
        ColorFormat.primary(for: value).string(for: value)
    }

    init(color: ColorValue, id: UUID = UUID(), createdAt: Date = Date()) {
        self.id = id
        self.red = color.red
        self.green = color.green
        self.blue = color.blue
        self.alpha = color.alpha
        self.createdAt = createdAt
    }
}

@MainActor
@Observable
final class ColorPickerStore {
    private(set) var items: [PickedColor] = []
    private let fileURL: URL
    private static let maxItems = 100

    init(directory: URL = AppPaths.applicationSupport()) {
        self.fileURL = directory.appendingPathComponent("color-history.json")
        load()
    }

    func search(_ rawQuery: String) -> [PickedColor] {
        let query = rawQuery.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !query.isEmpty else { return items }
        return items.filter { item in
            let color = item.value
            return ColorPickerFormat.allCases.contains {
                $0.formatted(color).localizedCaseInsensitiveContains(query)
            }
        }
    }

    func record(_ color: ColorValue) -> PickedColor {
        let entry = PickedColor(color: color)
        let hex = entry.hexString
        items.removeAll { $0.hexString.caseInsensitiveCompare(hex) == .orderedSame }
        items.insert(entry, at: 0)
        if items.count > Self.maxItems {
            items.removeSubrange(Self.maxItems...)
        }
        save()
        return entry
    }

    func remove(_ item: PickedColor) {
        items.removeAll { $0.id == item.id }
        save()
    }

    func clear() {
        items.removeAll()
        save()
    }

    private func load() {
        guard let data = try? Data(contentsOf: fileURL),
              let decoded = try? JSONDecoder().decode([PickedColor].self, from: data)
        else { return }
        items = decoded
    }

    private func save() {
        let snapshot = items
        let url = fileURL
        Task.detached(priority: .utility) {
            try? FileManager.default.createDirectory(
                at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
            guard let data = try? JSONEncoder().encode(snapshot) else { return }
            try? data.write(to: url, options: .atomic)
        }
    }
}
