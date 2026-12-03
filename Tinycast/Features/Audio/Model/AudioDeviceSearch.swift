import Foundation

struct AudioDeviceRowItem: Identifiable, Equatable, Sendable {
    let device: AudioDevice
    let direction: AudioDirection
    let isDefaultOutput: Bool
    let isDefaultInput: Bool
    let isSystemAlert: Bool
    let isFavoriteOutput: Bool
    let isHidden: Bool

    var id: String { "\(direction.rawValue):\(device.id)" }
}

/// Filters, scores and orders audio devices for `AudioDevicesScreen`.
enum AudioDeviceSearch {
    static func rows(
        snapshot: AudioSnapshot,
        filter: AudioDeviceFilter,
        query: String,
        hiddenUIDs: Set<String>,
        favoriteOutputUIDs: Set<String>,
        includeHidden: Bool
    ) -> [AudioDeviceRowItem] {
        var candidates: [AudioDeviceRowItem] = []

        if filter == .all || filter == .outputs {
            for device in snapshot.outputDevices {
                let isHidden = hiddenUIDs.contains(device.id)
                if isHidden && !includeHidden { continue }
                candidates.append(
                    AudioDeviceRowItem(
                        device: device,
                        direction: .output,
                        isDefaultOutput: device.id == snapshot.defaultOutputUID,
                        isDefaultInput: device.id == snapshot.defaultInputUID,
                        isSystemAlert: device.id == snapshot.defaultSystemAlertUID,
                        isFavoriteOutput: favoriteOutputUIDs.contains(device.id),
                        isHidden: isHidden))
            }
        }

        if filter == .all || filter == .inputs {
            for device in snapshot.inputDevices {
                let isHidden = hiddenUIDs.contains(device.id)
                if isHidden && !includeHidden { continue }
                candidates.append(
                    AudioDeviceRowItem(
                        device: device,
                        direction: .input,
                        isDefaultOutput: device.id == snapshot.defaultOutputUID,
                        isDefaultInput: device.id == snapshot.defaultInputUID,
                        isSystemAlert: device.id == snapshot.defaultSystemAlertUID,
                        isFavoriteOutput: favoriteOutputUIDs.contains(device.id),
                        isHidden: isHidden))
            }
        }

        let trimmed = query.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else {
            return candidates.sorted(by: defaultOrder)
        }

        let folded = FuzzyMatch.Query(trimmed)
        let scored: [(item: AudioDeviceRowItem, score: Int)] = candidates.compactMap { item in
            let nameScore = FuzzyMatch.match(folded, candidate: item.device.name)?.score
            let transportScore = FuzzyMatch.match(folded, candidate: item.device.transport.displayName)
                .map { $0.score - 200 }
            let roleKeyword = item.direction == .output ? "output speaker" : "input microphone mic"
            let roleScore = FuzzyMatch.match(folded, candidate: roleKeyword).map { $0.score - 400 }
            let manufacturerScore = FuzzyMatch.match(folded, candidate: item.device.manufacturer)
                .map { $0.score - 300 }
            let best = [nameScore, transportScore, roleScore, manufacturerScore].compactMap(\.self).max()
            guard let best else { return nil }
            let activeBonus = (item.isActiveForDirection ? 40 : 0) + (item.isFavoriteOutput ? 20 : 0)
            return (item, best + activeBonus)
        }

        return scored.sorted { lhs, rhs in
            if lhs.score != rhs.score { return lhs.score > rhs.score }
            return defaultOrder(lhs.item, rhs.item)
        }.map(\.item)
    }

    private static func defaultOrder(_ lhs: AudioDeviceRowItem, _ rhs: AudioDeviceRowItem) -> Bool {
        if lhs.direction != rhs.direction {
            return lhs.direction == .output
        }
        if lhs.isActiveForDirection != rhs.isActiveForDirection {
            return lhs.isActiveForDirection
        }
        if lhs.isFavoriteOutput != rhs.isFavoriteOutput {
            return lhs.isFavoriteOutput
        }
        if lhs.isHidden != rhs.isHidden {
            return !lhs.isHidden
        }
        return lhs.device.name.localizedStandardCompare(rhs.device.name) == .orderedAscending
    }
}

extension AudioDeviceRowItem {
    var isActiveForDirection: Bool {
        switch direction {
        case .output: isDefaultOutput
        case .input: isDefaultInput
        case .systemAlert: isSystemAlert
        }
    }
}
