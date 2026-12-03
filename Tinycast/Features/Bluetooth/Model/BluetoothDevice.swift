import Foundation

struct BluetoothDevice: Identifiable, Equatable, Hashable, Codable, Sendable {
    enum SignalQuality: Equatable, Hashable, Codable, Sendable {
        case excellent
        case good
        case fair
        case weak

        var localizedTitle: String {
            switch self {
            case .excellent: String(localized: "Strong")
            case .good: String(localized: "Good")
            case .fair: String(localized: "Fair")
            case .weak: String(localized: "Weak")
            }
        }
    }

    let address: String
    let name: String
    let category: BluetoothDeviceCategory
    let isConnected: Bool
    let isPaired: Bool
    let battery: BluetoothBattery?
    let rssi: Int?

    var id: String { address }

    init(
        address: String,
        name: String,
        category: BluetoothDeviceCategory,
        isConnected: Bool,
        isPaired: Bool = true,
        battery: BluetoothBattery? = nil,
        rssi: Int? = nil
    ) {
        self.address = BluetoothBattery.normalizeAddress(address)
        self.name = name
        self.category = category
        self.isConnected = isConnected
        self.isPaired = isPaired
        self.battery = battery
        // IOBluetooth returns 127 when RSSI is unavailable and 0 when unmeasured.
        if let rssi, (-127...(-1)).contains(rssi) {
            self.rssi = rssi
        } else {
            self.rssi = nil
        }
    }

    var signalQuality: SignalQuality? {
        guard let rssi else { return nil }
        switch rssi {
        case (-55)...: return .excellent
        case (-70)..<(-55): return .good
        case (-85)..<(-70): return .fair
        default: return .weak
        }
    }

    var symbolName: String {
        isConnected ? category.connectedSymbol : category.disconnectedSymbol
    }
}
