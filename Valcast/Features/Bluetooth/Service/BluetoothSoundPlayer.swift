import AppKit

@MainActor
enum BluetoothSoundPlayer {
    enum Event {
        case connected
        case disconnected
        case lowBattery

        var soundName: NSSound.Name {
            switch self {
            case .connected: NSSound.Name("Tink")
            case .disconnected: NSSound.Name("Pop")
            case .lowBattery: NSSound.Name("Basso")
            }
        }
    }

    static func play(_ event: Event, mode: BluetoothSoundMode) {
        guard mode == .subtle else { return }
        NSSound(named: event.soundName)?.play()
    }
}
