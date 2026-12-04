import Foundation

/// Picks the next output device for `Cycle Audio Output`, preferring user favorites.
enum AudioFavoriteCycler {
    static func nextOutput(
        devices: [AudioDevice], favoriteUIDs: [String], hiddenUIDs: Set<String>, currentUID: String?
    ) -> AudioDevice? {
        let outputs = devices.filter { $0.hasOutput && !hiddenUIDs.contains($0.id) }
        guard !outputs.isEmpty else { return nil }

        let byUID = Dictionary(uniqueKeysWithValues: outputs.map { ($0.id, $0) })
        let connectedFavorites = favoriteUIDs.compactMap { byUID[$0] }
        let pool = connectedFavorites.isEmpty ? outputs : connectedFavorites

        if pool.count == 1 {
            return pool[0].id == currentUID ? nil : pool[0]
        }
        if let currentUID, let index = pool.firstIndex(where: { $0.id == currentUID }) {
            return pool[(index + 1) % pool.count]
        }
        return pool[0]
    }
}
