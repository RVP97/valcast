import Foundation

struct MountedVolume: Equatable, Identifiable, Sendable {
    let id: String
    let name: String
    let path: String
    let capacityBytes: Int64?
    let availableBytes: Int64?
    let isEjectable: Bool
    let isRemovable: Bool
    let isInternal: Bool

    var isExternalOrImage: Bool {
        isEjectable || isRemovable || !isInternal
    }

    func formattedSpace(locale: Locale = .current) -> String? {
        guard let capacity = capacityBytes, capacity > 0 else { return nil }
        let total = capacity.formatted(.byteCount(style: .file).locale(locale))
        if let free = availableBytes, free >= 0 {
            let freeText = free.formatted(.byteCount(style: .file).locale(locale))
            return String(localized: "\(freeText) free of \(total)")
        }
        return total
    }
}

enum MountedVolumeFilter {
    static func ejectable(_ volumes: [MountedVolume], query: String) -> [MountedVolume] {
        let candidates = volumes.filter(\.isExternalOrImage)
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let matching =
            trimmed.isEmpty
            ? candidates
            : candidates.filter {
                $0.name.localizedStandardContains(trimmed) || $0.path.localizedStandardContains(trimmed)
            }
        return matching.sorted {
            $0.name.localizedStandardCompare($1.name) == .orderedAscending
        }
    }
}
