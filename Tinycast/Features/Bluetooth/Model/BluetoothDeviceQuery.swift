import Foundation

enum BluetoothDeviceQuery {
    /// Connected first, then pinned/favorite, then audio devices, then alphabetical by name.
    static func sort(
        _ devices: [BluetoothDevice],
        pinnedAddresses: Set<String> = [],
        favoriteAddresses: [String] = []
    ) -> [BluetoothDevice] {
        let favorites = Set(favoriteAddresses.map(BluetoothBattery.normalizeAddress))
        let pinned = Set(pinnedAddresses.map(BluetoothBattery.normalizeAddress))
        return devices.sorted { lhs, rhs in
            if lhs.isConnected != rhs.isConnected { return lhs.isConnected }
            let lhsFeatured = pinned.contains(lhs.address) || favorites.contains(lhs.address)
            let rhsFeatured = pinned.contains(rhs.address) || favorites.contains(rhs.address)
            if lhsFeatured != rhsFeatured { return lhsFeatured }
            if lhs.category.isAudioDevice != rhs.category.isAudioDevice {
                return lhs.category.isAudioDevice
            }
            let order = lhs.name.localizedCaseInsensitiveCompare(rhs.name)
            if order != .orderedSame { return order == .orderedAscending }
            return lhs.address < rhs.address
        }
    }

    static func filter(
        _ devices: [BluetoothDevice],
        query: String,
        pinnedAddresses: Set<String> = [],
        favoriteAddresses: [String] = []
    ) -> [BluetoothDevice] {
        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        let sorted = sort(devices, pinnedAddresses: pinnedAddresses, favoriteAddresses: favoriteAddresses)
        guard !trimmed.isEmpty else { return sorted }

        let parsed = FuzzyMatch.Query(trimmed)
        let scored: [(device: BluetoothDevice, score: Int, order: Int)] =
            sorted.enumerated().compactMap { index, device in
                guard let score = matchScore(parsed, device: device) else { return nil }
                return (device, score, index)
            }
        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return lhs.order < rhs.order
        }.map(\.device)
    }

    private static func matchScore(_ query: FuzzyMatch.Query, device: BluetoothDevice) -> Int? {
        var best: Int?
        if let nameScore = FuzzyMatch.match(query, candidate: device.name)?.score {
            // Boost name hits above category/status/address matches so exact names stay on top.
            best = nameScore + 1000
        }
        let secondaryFields = [
            device.category.localizedTitle,
            device.category.rawValue,
            device.isConnected ? "connected" : "disconnected",
            device.address
        ]
        for field in secondaryFields {
            if let score = FuzzyMatch.match(query, candidate: field)?.score {
                best = max(best ?? Int.min, score)
            }
        }
        return best
    }
}
