import Foundation

struct BluetoothPinnedDevice: Identifiable, Equatable, Hashable, Codable, Sendable {
    let address: String
    var cachedName: String
    var cachedCategory: BluetoothDeviceCategory
    var customSymbol: String?
    var showBatteryPercent: Bool
    var preventAccidentalDisconnect: Bool

    var id: String { address }

    init(
        address: String,
        cachedName: String,
        cachedCategory: BluetoothDeviceCategory = .other,
        customSymbol: String? = nil,
        showBatteryPercent: Bool = true,
        preventAccidentalDisconnect: Bool = false
    ) {
        self.address = BluetoothBattery.normalizeAddress(address)
        self.cachedName = cachedName
        self.cachedCategory = cachedCategory
        self.customSymbol = customSymbol
        self.showBatteryPercent = showBatteryPercent
        self.preventAccidentalDisconnect = preventAccidentalDisconnect
    }

    func resolvedSymbol(connected: Bool, liveCategory: BluetoothDeviceCategory?) -> String {
        if let customSymbol, !customSymbol.isEmpty { return customSymbol }
        let category = liveCategory ?? cachedCategory
        return connected ? category.connectedSymbol : category.disconnectedSymbol
    }

    static func decodeList(from raw: String) -> [BluetoothPinnedDevice] {
        guard !raw.isEmpty, let data = raw.data(using: .utf8) else { return [] }
        guard let decoded = try? JSONDecoder().decode([BluetoothPinnedDevice].self, from: data) else {
            return []
        }
        var seen: Set<String> = []
        return decoded.compactMap { item in
            let normalized = BluetoothBattery.normalizeAddress(item.address)
            guard !normalized.isEmpty, seen.insert(normalized).inserted else { return nil }
            return BluetoothPinnedDevice(
                address: normalized,
                cachedName: item.cachedName,
                cachedCategory: item.cachedCategory,
                customSymbol: item.customSymbol,
                showBatteryPercent: item.showBatteryPercent,
                preventAccidentalDisconnect: item.preventAccidentalDisconnect
            )
        }
    }

    static func encodeList(_ list: [BluetoothPinnedDevice]) -> String {
        guard !list.isEmpty else { return "[]" }
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.sortedKeys]
        guard let data = try? encoder.encode(list), let json = String(data: data, encoding: .utf8) else {
            return "[]"
        }
        return json
    }
}
