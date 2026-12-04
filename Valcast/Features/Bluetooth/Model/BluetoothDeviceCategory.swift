import Foundation

enum BluetoothDeviceCategory: String, CaseIterable, Codable, Sendable, Identifiable {
    case airPods
    case airPodsPro
    case airPodsMax
    case beats
    case headphones
    case speaker
    case keyboard
    case mouse
    case trackpad
    case gamepad
    case phone
    case watch
    case tablet
    case computer
    case other

    var id: String { rawValue }

    var connectedSymbol: String {
        switch self {
        case .airPods: "airpods"
        case .airPodsPro: "airpodspro"
        case .airPodsMax: "airpodsmax"
        case .beats: "beats.headphones"
        case .headphones: "headphones"
        case .speaker: "hifispeaker.fill"
        case .keyboard: "keyboard.fill"
        case .mouse: "computermouse.fill"
        case .trackpad: "trackpad.fill"
        case .gamepad: "gamecontroller.fill"
        case .phone: "iphone"
        case .watch: "applewatch"
        case .tablet: "ipad"
        case .computer: "laptopcomputer"
        case .other: "dot.radiowaves.left.and.right"
        }
    }

    var disconnectedSymbol: String {
        switch self {
        case .airPods: "airpods"
        case .airPodsPro: "airpodspro"
        case .airPodsMax: "airpodsmax"
        case .beats: "beats.headphones"
        case .headphones: "headphones"
        case .speaker: "hifispeaker"
        case .keyboard: "keyboard"
        case .mouse: "computermouse"
        case .trackpad: "trackpad"
        case .gamepad: "gamecontroller"
        case .phone: "iphone"
        case .watch: "applewatch"
        case .tablet: "ipad"
        case .computer: "laptopcomputer"
        case .other: "dot.radiowaves.left.and.right"
        }
    }

    /// Symbols without a separate outline variant dim when disconnected so state stays unmistakable.
    var hasDistinctOutlineSymbol: Bool {
        connectedSymbol != disconnectedSymbol
    }

    var isAudioDevice: Bool {
        switch self {
        case .airPods, .airPodsPro, .airPodsMax, .beats, .headphones, .speaker: true
        default: false
        }
    }

    var supportsSplitBattery: Bool {
        switch self {
        case .airPods, .airPodsPro, .beats: true
        default: false
        }
    }

    var localizedTitle: String {
        switch self {
        case .airPods: String(localized: "AirPods")
        case .airPodsPro: String(localized: "AirPods Pro")
        case .airPodsMax: String(localized: "AirPods Max")
        case .beats: String(localized: "Beats")
        case .headphones: String(localized: "Headphones")
        case .speaker: String(localized: "Speaker")
        case .keyboard: String(localized: "Keyboard")
        case .mouse: String(localized: "Mouse")
        case .trackpad: String(localized: "Trackpad")
        case .gamepad: String(localized: "Game Controller")
        case .phone: String(localized: "Phone")
        case .watch: String(localized: "Watch")
        case .tablet: String(localized: "Tablet")
        case .computer: String(localized: "Computer")
        case .other: String(localized: "Bluetooth Device")
        }
    }

    /// Classifies a Bluetooth device using Apple product IDs, name keywords, and Bluetooth CoD.
    static func classify(
        name: String,
        majorClass: UInt32,
        minorClass: UInt32,
        vendorID: Int? = nil,
        productID: Int? = nil
    ) -> BluetoothDeviceCategory {
        if let vendorID, let productID, let known = classifyByHardwareID(vendorID: vendorID, productID: productID) {
            return known
        }
        if let named = classifyByName(name) {
            return named
        }
        return classifyByDeviceClass(major: majorClass, minor: minorClass)
    }

    private static let appleVendorIDs: Set<Int> = [0x004C, 0x05AC]

    private static func classifyByHardwareID(vendorID: Int, productID: Int) -> BluetoothDeviceCategory? {
        guard appleVendorIDs.contains(vendorID) else { return nil }
        switch productID {
        case 0x2002, 0x200F, 0x2013, 0x2019, 0x201B: return .airPods
        case 0x200E, 0x2014, 0x2024: return .airPodsPro
        case 0x200A, 0x201F: return .airPodsMax
        case 0x2003, 0x2005, 0x2006, 0x2009, 0x200B, 0x200C, 0x200D, 0x2010, 0x2011, 0x2012,
            0x2016, 0x2017, 0x2026:
            return .beats
        case 0x0267, 0x026C, 0x029A, 0x029C, 0x029F, 0x0320, 0x0321, 0x0322: return .keyboard
        case 0x0269, 0x030D, 0x0323: return .mouse
        case 0x0265, 0x030E, 0x0324: return .trackpad
        default: return nil
        }
    }

    private static func classifyByName(_ rawName: String) -> BluetoothDeviceCategory? {
        let lower = rawName.lowercased()
        guard !lower.isEmpty else { return nil }
        if lower.contains("airpods max") { return .airPodsMax }
        if lower.contains("airpods pro") { return .airPodsPro }
        if lower.contains("airpods") { return .airPods }
        if lower.contains("beats") || lower.contains("powerbeats") { return .beats }
        if lower.contains("trackpad") { return .trackpad }
        if lower.contains("mouse") || lower.contains("mx master") || lower.contains("mx anywhere")
            || lower.contains("mx vertical") || lower.contains("deathadder") || lower.contains("viper")
        {
            return .mouse
        }
        if lower.contains("keyboard") || lower.contains("keychron") || lower.contains("hhkb")
            || lower.contains("mx keys") || lower.contains("mx mechanical") || lower.contains("nuphy")
        {
            return .keyboard
        }
        if lower.contains("dualsense") || lower.contains("dualshock") || lower.contains("xbox")
            || lower.contains("controller") || lower.contains("gamepad") || lower.contains("8bitdo")
            || lower.contains("joy-con") || lower.contains("pro controller")
        {
            return .gamepad
        }
        if lower.contains("speaker") || lower.contains("homepod") || lower.contains("soundbar")
            || lower.contains("sonos") || lower.contains("jbl ") || lower.contains("soundlink")
            || lower.contains("megaboom") || lower.contains("marshall")
        {
            return .speaker
        }
        if lower.contains("headphone") || lower.contains("headset") || lower.contains("earbud")
            || lower.contains("buds") || lower.contains("wh-1000") || lower.contains("wf-1000")
            || lower.contains("quietcomfort") || lower.contains("bose qc") || lower.contains("bose nc")
            || lower.contains("momentum") || lower.contains("sennheiser") || lower.contains("ath-m")
        {
            return .headphones
        }
        if lower.contains("iphone") || lower.contains("pixel") || lower.contains("galaxy s") {
            return .phone
        }
        if lower.contains("watch") { return .watch }
        if lower.contains("ipad") { return .tablet }
        if lower.contains("macbook") || lower.contains("imac") || lower.contains("mac studio")
            || lower.contains("mac mini")
        {
            return .computer
        }
        return nil
    }

    private static func classifyByDeviceClass(major: UInt32, minor: UInt32) -> BluetoothDeviceCategory {
        // Bluetooth Assigned Numbers: Major Device Class (bits 12..8 of CoD).
        switch major {
        case 0x01:
            return minor == 0x04 || minor == 0x07 ? .tablet : .computer
        case 0x02:
            return .phone
        case 0x04:
            // Audio/Video minor classes: 0x05 loudspeaker, 0x0A HiFi, 0x07 portable audio.
            switch minor {
            case 0x05, 0x07, 0x0A: return .speaker
            default: return .headphones
            }
        case 0x05:
            // Peripheral minor bits: 0x10/0x40 keyboard, 0x20/0x80 pointing, lower bits gamepad.
            let subtype = minor & 0x0F
            if subtype == 0x01 || subtype == 0x02 { return .gamepad }
            if (minor & 0x20) != 0 || (minor & 0x80) != 0 { return .mouse }
            if (minor & 0x10) != 0 || (minor & 0x40) != 0 { return .keyboard }
            return .other
        case 0x07:
            return minor == 0x01 ? .watch : .other
        default:
            return .other
        }
    }
}
