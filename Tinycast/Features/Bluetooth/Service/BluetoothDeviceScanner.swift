import Foundation
import IOBluetooth

enum BluetoothDeviceScanner {
    struct Snapshot: Sendable {
        let isPoweredOn: Bool
        let devices: [BluetoothDevice]
        let macBattery: MacBatteryStatus?
    }

    enum ActionResult: Sendable {
        case succeeded
        case notFound
        case failed(IOReturn)
    }

    nonisolated static func isPoweredOn() -> Bool {
        IOBluetoothHostController.default()?.powerState == kBluetoothHCIPowerStateON
    }

    nonisolated static func captureSnapshot(includeRSSI: Bool = false) async -> Snapshot {
        await Task.detached(priority: .userInitiated) {
            let poweredOn = isPoweredOn()
            let registry = BluetoothBatteryReader.readRegistry()
            let macBattery = BluetoothBatteryReader.readMacBattery()
            let paired = (IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice]) ?? []

            var nameCounts: [String: Int] = [:]
            for device in paired {
                let name = (device.name ?? "").lowercased()
                if !name.isEmpty { nameCounts[name, default: 0] += 1 }
            }

            var seen: Set<String> = []
            var devices: [BluetoothDevice] = []
            devices.reserveCapacity(paired.count)

            for raw in paired {
                guard let rawAddress = raw.addressString, !rawAddress.isEmpty else { continue }
                let address = BluetoothBattery.normalizeAddress(rawAddress)
                guard seen.insert(address).inserted else { continue }

                let name = (raw.name?.isEmpty == false ? raw.name : nil) ?? raw.nameOrAddress ?? address
                let connected = raw.isConnected()
                let hardware = registry.hardwareByAddress[address]
                let category = BluetoothDeviceCategory.classify(
                    name: name,
                    majorClass: UInt32(raw.deviceClassMajor),
                    minorClass: UInt32(raw.deviceClassMinor),
                    vendorID: hardware?.vendorID,
                    productID: hardware?.productID
                )

                var battery = registry.batteryByAddress[address]
                if battery == nil, connected {
                    let key = name.lowercased()
                    if nameCounts[key] == 1 {
                        battery = registry.batteryByName[key]
                    }
                }
                let rssi: Int? = (includeRSSI && connected) ? Int(raw.rawRSSI()) : nil

                devices.append(
                    BluetoothDevice(
                        address: address,
                        name: name,
                        category: category,
                        isConnected: connected,
                        isPaired: true,
                        battery: connected ? battery : nil,
                        rssi: rssi
                    )
                )
            }
            return Snapshot(isPoweredOn: poweredOn, devices: devices, macBattery: macBattery)
        }.value
    }

    /// Runs `openConnection` off-main because baseband paging can block for several seconds.
    nonisolated static func connect(address: String) async -> ActionResult {
        let normalized = BluetoothBattery.normalizeAddress(address)
        return await Task.detached(priority: .userInitiated) {
            guard let device = findPairedDevice(address: normalized) else { return .notFound }
            if device.isConnected() { return .succeeded }
            let status = device.openConnection()
            return status == kIOReturnSuccess ? .succeeded : .failed(status)
        }.value
    }

    nonisolated static func disconnect(address: String) async -> ActionResult {
        let normalized = BluetoothBattery.normalizeAddress(address)
        return await Task.detached(priority: .userInitiated) {
            guard let device = findPairedDevice(address: normalized) else { return .notFound }
            if !device.isConnected() { return .succeeded }
            let status = device.closeConnection()
            return status == kIOReturnSuccess ? .succeeded : .failed(status)
        }.value
    }

    nonisolated private static func findPairedDevice(address: String) -> IOBluetoothDevice? {
        if let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for device in paired {
                if let raw = device.addressString,
                    BluetoothBattery.normalizeAddress(raw) == address
                {
                    return device
                }
            }
        }
        return IOBluetoothDevice(addressString: address)
    }
}
