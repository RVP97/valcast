import Foundation

struct BluetoothBatteryAlertPolicy: Sendable {
    struct Alert: Equatable, Sendable {
        let address: String
        let deviceName: String
        let category: BluetoothDeviceCategory
        let level: Int
        let componentLabel: String?
    }

    /// Requires a +5% rebound above the threshold before re-alerting to avoid oscillation spam.
    static let hysteresisMargin = 5
    static let thresholdChoices = [10, 15, 20, 25, 30]

    private var alertedAddresses: Set<String> = []

    init() {}

    mutating func reset() {
        alertedAddresses.removeAll()
    }

    mutating func evaluate(
        devices: [BluetoothDevice],
        threshold: Int,
        alertsEnabled: Bool
    ) -> [Alert] {
        let clampedThreshold = max(5, min(50, threshold))
        let clearLevel = min(100, clampedThreshold + Self.hysteresisMargin)
        var alerts: [Alert] = []
        let connectedAddresses = Set(devices.filter(\.isConnected).map(\.address))
        alertedAddresses.formIntersection(connectedAddresses)

        for device in devices where device.isConnected {
            guard let battery = device.battery, let level = battery.primaryLevel else { continue }
            if level >= clearLevel {
                alertedAddresses.remove(device.address)
                continue
            }
            guard alertsEnabled, !battery.isCharging, level <= clampedThreshold else { continue }
            guard alertedAddresses.insert(device.address).inserted else { continue }
            alerts.append(
                Alert(
                    address: device.address,
                    deviceName: device.name,
                    category: device.category,
                    level: level,
                    componentLabel: lowComponentLabel(battery: battery, threshold: clampedThreshold)
                )
            )
        }
        return alerts
    }

    private func lowComponentLabel(battery: BluetoothBattery, threshold: Int) -> String? {
        guard battery.isSplit else { return nil }
        let leftLow = battery.left.map { $0 <= threshold } ?? false
        let rightLow = battery.right.map { $0 <= threshold } ?? false
        if leftLow, rightLow { return nil }
        if leftLow, let left = battery.left { return String(localized: "Left \(left)%") }
        if rightLow, let right = battery.right { return String(localized: "Right \(right)%") }
        return nil
    }
}
