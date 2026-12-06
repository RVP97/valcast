import Foundation

/// The MCCS VCP features the Displays page drives over DDC/CI.
enum NotchDDCFeature: UInt8, CaseIterable, Sendable {
    case brightness = 0x10
    case contrast = 0x12
    case inputSource = 0x60
}

/// A VCP feature's current and maximum value as the display reported them.
struct NotchDDCReading: Equatable, Sendable {
    let current: UInt16
    let maximum: UInt16

    var fraction: Double {
        guard maximum > 0 else { return 0 }
        return min(1, Double(current) / Double(maximum))
    }

    static func value(for fraction: Double, maximum: UInt16) -> UInt16 {
        let clamped = fraction.isFinite ? min(1, max(0, fraction)) : 0
        return UInt16((clamped * Double(maximum)).rounded())
    }
}

/// DDC/CI framing (VESA DDC/CI 1.1): the host at 0x51 talks to the display at 0x6E over I2C.
enum NotchDDCPacket {
    static let chipAddress: UInt8 = 0x37
    static let hostAddress: UInt8 = 0x51
    static let displayAddress: UInt8 = 0x6E
    static let replyLength = 11
    static let replySeed: UInt8 = 0x50

    /// The bytes written after the 0x51 register: length, Set VCP opcode, code, value, checksum.
    static func setFeature(_ code: UInt8, value: UInt16) -> [UInt8] {
        let body: [UInt8] = [0x84, 0x03, code, UInt8(value >> 8), UInt8(value & 0xFF)]
        return body + [checksum(seed: displayAddress ^ hostAddress, body)]
    }

    /// Monitors validate a Get VCP request against 0x6E alone, as MonitorControl and m1ddc send it.
    static func getFeature(_ code: UInt8) -> [UInt8] {
        let body: [UInt8] = [0x82, 0x01, code]
        return body + [checksum(seed: displayAddress, body)]
    }

    /// A VCP Feature Reply: source, length, 0x02, result, code, type, max (2), current (2), checksum.
    static func decodeReply(_ bytes: [UInt8], expecting code: UInt8) -> NotchDDCReading? {
        guard bytes.count == replyLength,
            checksum(seed: replySeed, bytes.dropLast()) == bytes[replyLength - 1],
            bytes[2] == 0x02, bytes[3] == 0x00, bytes[4] == code
        else { return nil }
        let maximum = UInt16(bytes[6]) << 8 | UInt16(bytes[7])
        let current = UInt16(bytes[8]) << 8 | UInt16(bytes[9])
        return NotchDDCReading(current: current, maximum: maximum)
    }

    static func checksum(seed: UInt8, _ bytes: some Sequence<UInt8>) -> UInt8 {
        bytes.reduce(seed, ^)
    }

    /// Waits before each retry; a busy display answers a later attempt, never a tight loop.
    static let retryDelays: [Duration] = [.milliseconds(20), .milliseconds(40), .milliseconds(80)]
    /// Displays drop requests that arrive faster than this, so writes while dragging are paced.
    static let minimumWriteInterval: Duration = .milliseconds(50)
    static let replyDelay: Duration = .milliseconds(50)
}

/// The common MCCS input source values, in the order the Displays page offers them.
enum NotchDDCInputSource: UInt16, CaseIterable, Identifiable, Sendable {
    case displayPort1 = 0x0F
    case displayPort2 = 0x10
    case hdmi1 = 0x11
    case hdmi2 = 0x12
    case usbC = 0x1B

    var id: UInt16 { rawValue }

    var name: String {
        switch self {
        case .displayPort1: "DisplayPort 1"
        case .displayPort2: "DisplayPort 2"
        case .hdmi1: "HDMI 1"
        case .hdmi2: "HDMI 2"
        case .usbC: "USB-C"
        }
    }

    /// Many displays report vendor bits in the high byte, so only the low byte names the input.
    static func reported(_ value: UInt16) -> UInt16 { value & 0xFF }
}

/// Pending DDC writes: one latest value per feature, so a drag sends only where the slider is.
struct NotchDDCWriteQueue: Equatable, Sendable {
    private(set) var pending: [NotchDDCWrite] = []

    mutating func enqueue(_ feature: NotchDDCFeature, value: UInt16) {
        if let index = pending.firstIndex(where: { $0.feature == feature }) {
            pending[index].value = value
        } else {
            pending.append(NotchDDCWrite(feature: feature, value: value))
        }
    }

    mutating func popFirst() -> NotchDDCWrite? {
        pending.isEmpty ? nil : pending.removeFirst()
    }
}

struct NotchDDCWrite: Equatable, Sendable {
    let feature: NotchDDCFeature
    var value: UInt16
}
