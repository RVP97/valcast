import Foundation

enum AudioDirection: String, CaseIterable, Codable, Sendable {
    case output
    case input
    case systemAlert
}

enum AudioDeviceFilter: String, CaseIterable, Identifiable, Codable, Sendable {
    case all
    case outputs
    case inputs

    var id: Self { self }

    var title: String {
        switch self {
        case .all: String(localized: "All Devices")
        case .outputs: String(localized: "Outputs")
        case .inputs: String(localized: "Inputs")
        }
    }
}

enum AudioTransportType: String, CaseIterable, Codable, Sendable {
    case builtIn
    case bluetooth
    case bluetoothLE
    case usb
    case airPlay
    case hdmi
    case displayPort
    case thunderbolt
    case pci
    case aggregate
    case virtual
    case continuity
    case unknown

    var isBluetooth: Bool {
        self == .bluetooth || self == .bluetoothLE
    }

    var isBuiltIn: Bool {
        self == .builtIn
    }

    var displayName: String {
        switch self {
        case .builtIn: String(localized: "Built-in")
        case .bluetooth: String(localized: "Bluetooth")
        case .bluetoothLE: String(localized: "Bluetooth LE")
        case .usb: String(localized: "USB")
        case .airPlay: String(localized: "AirPlay")
        case .hdmi: String(localized: "HDMI")
        case .displayPort: String(localized: "DisplayPort")
        case .thunderbolt: String(localized: "Thunderbolt")
        case .pci: String(localized: "PCI")
        case .aggregate: String(localized: "Aggregate")
        case .virtual: String(localized: "Virtual")
        case .continuity: String(localized: "Continuity")
        case .unknown: String(localized: "Audio")
        }
    }

    /// Maps a CoreAudio FourCC transport code without importing CoreAudio into `Model/`.
    static func fromCoreAudioRaw(_ raw: UInt32) -> AudioTransportType {
        switch raw {
        case 0x626C_746E: return .builtIn  // 'bltn'
        case 0x626C_7565: return .bluetooth  // 'blue'
        case 0x626C_6561: return .bluetoothLE  // 'blea'
        case 0x7573_6220: return .usb  // 'usb '
        case 0x6169_7270: return .airPlay  // 'airp'
        case 0x6864_6D69: return .hdmi  // 'hdmi'
        case 0x6470_7274: return .displayPort  // 'dprt'
        case 0x7468_756E: return .thunderbolt  // 'thun'
        case 0x7063_6920: return .pci  // 'pci '
        case 0x6772_7570, 0x6167_6772: return .aggregate  // 'grup' / 'aggr'
        case 0x7669_7274: return .virtual  // 'virt'
        case 0x6363_7764, 0x6363_7769, 0x6363_7573: return .continuity  // 'ccwd' / 'ccwi' / 'ccus'
        default: return .unknown
        }
    }

    func sfSymbol(isInput: Bool, deviceName: String) -> String {
        let lower = deviceName.lowercased()
        if isBluetooth {
            if lower.contains("airpods max") { return "airpodsmax" }
            if lower.contains("airpods pro") { return "airpodspro" }
            if lower.contains("airpods") { return "airpods" }
            if lower.contains("beats") || lower.contains("headphone") || lower.contains("wh-")
                || lower.contains("bose") || lower.contains("sony")
            {
                return "headphones"
            }
            return isInput ? "mic.fill" : "hifispeaker.fill"
        }
        if isInput {
            switch self {
            case .continuity: return "iphone"
            case .virtual, .aggregate: return "waveform.path.ecg"
            case .usb, .thunderbolt: return "mic.and.signal.meter.fill"
            default: return "mic.fill"
            }
        }
        switch self {
        case .builtIn:
            if lower.contains("headphone") || lower.contains("external") { return "headphones" }
            return "speaker.wave.2.fill"
        case .usb:
            if lower.contains("headphone") || lower.contains("headset") || lower.contains("dac") {
                return "headphones"
            }
            return "hifispeaker.fill"
        case .airPlay:
            return lower.contains("homepod") ? "homepod.fill" : "airplayaudio"
        case .hdmi, .displayPort, .thunderbolt:
            return "display"
        case .aggregate:
            return "rectangle.stack.fill"
        case .virtual:
            return "waveform.path.ecg"
        case .continuity:
            return "iphone"
        case .pci, .unknown, .bluetooth, .bluetoothLE:
            return "speaker.wave.2.fill"
        }
    }
}

struct AudioDevice: Identifiable, Hashable, Codable, Sendable {
    let id: String
    let hardwareID: UInt32
    let name: String
    let manufacturer: String
    let transport: AudioTransportType
    let hasOutput: Bool
    let hasInput: Bool
    let outputVolume: Double?
    let isOutputMuted: Bool
    let hasOutputMuteControl: Bool
    let inputVolume: Double?
    let isInputMuted: Bool
    let hasInputMuteControl: Bool
    let sampleRate: Double?

    var canFallbackInputMute: Bool {
        hasInput && inputVolume != nil
    }

    var canMuteInput: Bool {
        hasInputMuteControl || canFallbackInputMute
    }

    func sfSymbol(for direction: AudioDirection) -> String {
        switch direction {
        case .input:
            return transport.sfSymbol(isInput: true, deviceName: name)
        case .output, .systemAlert:
            return transport.sfSymbol(isInput: false, deviceName: name)
        }
    }
}

struct AudioSnapshot: Equatable, Sendable {
    let devices: [AudioDevice]
    let defaultOutputUID: String?
    let defaultSystemAlertUID: String?
    let defaultInputUID: String?

    static let empty = AudioSnapshot(
        devices: [], defaultOutputUID: nil, defaultSystemAlertUID: nil, defaultInputUID: nil)

    var outputDevices: [AudioDevice] {
        devices.filter(\.hasOutput)
    }

    var inputDevices: [AudioDevice] {
        devices.filter(\.hasInput)
    }

    var defaultOutput: AudioDevice? {
        defaultOutputUID.flatMap(device(uid:))
    }

    var defaultSystemAlert: AudioDevice? {
        defaultSystemAlertUID.flatMap(device(uid:))
    }

    var defaultInput: AudioDevice? {
        defaultInputUID.flatMap(device(uid:))
    }

    func device(uid: String) -> AudioDevice? {
        devices.first { $0.id == uid }
    }
}
