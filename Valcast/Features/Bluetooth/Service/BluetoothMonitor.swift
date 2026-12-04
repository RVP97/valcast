import AppKit
import IOBluetooth

/// Event-driven IOBluetooth connect/disconnect and wake observer; holds nothing when stopped.
@MainActor
final class BluetoothMonitor: NSObject {
    private var connectNotification: IOBluetoothUserNotification?
    private var disconnectNotifications: [String: IOBluetoothUserNotification] = [:]
    private var wakeToken: NotificationToken?
    private var powerToken: NotificationToken?

    private var onConnect: ((String) -> Void)?
    private var onDisconnect: ((String) -> Void)?
    private var onSystemChange: (() -> Void)?

    func start(
        onConnect: @escaping (String) -> Void,
        onDisconnect: @escaping (String) -> Void,
        onSystemChange: @escaping () -> Void
    ) {
        stop()
        self.onConnect = onConnect
        self.onDisconnect = onDisconnect
        self.onSystemChange = onSystemChange

        connectNotification = IOBluetoothDevice.register(
            forConnectNotifications: self,
            selector: #selector(deviceConnected(_:device:))
        )

        if let paired = IOBluetoothDevice.pairedDevices() as? [IOBluetoothDevice] {
            for device in paired where device.isConnected() {
                registerDisconnect(for: device)
            }
        }

        let workspaceCenter = NSWorkspace.shared.notificationCenter
        wakeToken = NotificationToken(
            workspaceCenter.addObserver(
                forName: NSWorkspace.didWakeNotification,
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.onSystemChange?() }
            },
            center: workspaceCenter
        )

        let distributedCenter = DistributedNotificationCenter.default()
        powerToken = NotificationToken(
            distributedCenter.addObserver(
                forName: Notification.Name("com.apple.bluetooth.status"),
                object: nil,
                queue: .main
            ) { [weak self] _ in
                Task { @MainActor in self?.onSystemChange?() }
            },
            center: distributedCenter
        )
    }

    func stop() {
        connectNotification?.unregister()
        connectNotification = nil
        for notification in disconnectNotifications.values {
            notification.unregister()
        }
        disconnectNotifications.removeAll()
        wakeToken = nil
        powerToken = nil
        onConnect = nil
        onDisconnect = nil
        onSystemChange = nil
    }

    private func registerDisconnect(for device: IOBluetoothDevice) {
        guard let rawAddress = device.addressString, !rawAddress.isEmpty else { return }
        let address = BluetoothBattery.normalizeAddress(rawAddress)
        disconnectNotifications[address]?.unregister()
        if let token = device.register(
            forDisconnectNotification: self,
            selector: #selector(deviceDisconnected(_:device:))
        ) {
            disconnectNotifications[address] = token
        }
    }

    @objc private func deviceConnected(
        _ notification: IOBluetoothUserNotification, device: IOBluetoothDevice
    ) {
        guard let rawAddress = device.addressString, !rawAddress.isEmpty else { return }
        let address = BluetoothBattery.normalizeAddress(rawAddress)
        registerDisconnect(for: device)
        onConnect?(address)
    }

    @objc private func deviceDisconnected(
        _ notification: IOBluetoothUserNotification, device: IOBluetoothDevice
    ) {
        notification.unregister()
        guard let rawAddress = device.addressString, !rawAddress.isEmpty else { return }
        let address = BluetoothBattery.normalizeAddress(rawAddress)
        disconnectNotifications.removeValue(forKey: address)
        onDisconnect?(address)
    }
}
