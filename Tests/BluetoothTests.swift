import Foundation

@main
@MainActor
struct BluetoothTests {
    static var failures = 0
    static var passes = 0

    static func expect(_ condition: @autoclosure () -> Bool, _ message: String) {
        if condition() {
            passes += 1
        } else {
            failures += 1
            print("FAIL: \(message)")
        }
    }

    static func main() {
        testDeviceClassification()
        testBatteryParsingAndFormatting()
        testAddressNormalization()
        testMacBatteryStatus()
        testRSSIAndSignalQuality()
        testPinnedDevicesSerialization()
        testDeviceSortingAndFuzzySearch()
        testLowBatteryAlertHysteresis()
        print("BluetoothTests: \(passes) passed, \(failures) failed")
        if failures > 0 { exit(1) }
    }

    static func testDeviceClassification() {
        expect(
            BluetoothDeviceCategory.classify(name: "Rodrigo’s AirPods Pro", majorClass: 0x04, minorClass: 0x06)
                == .airPodsPro,
            "AirPods Pro name classifies as airPodsPro")
        expect(
            BluetoothDeviceCategory.classify(name: "AirPods Max", majorClass: 0x04, minorClass: 0x06)
                == .airPodsMax,
            "AirPods Max name classifies as airPodsMax")
        expect(
            BluetoothDeviceCategory.classify(name: "AirPods (3rd Gen)", majorClass: 0x04, minorClass: 0x06)
                == .airPods,
            "AirPods name classifies as airPods")
        expect(
            BluetoothDeviceCategory.classify(name: "Beats Fit Pro", majorClass: 0x04, minorClass: 0x06)
                == .beats,
            "Beats name classifies as beats")
        expect(
            BluetoothDeviceCategory.classify(name: "WH-1000XM5", majorClass: 0x04, minorClass: 0x06)
                == .headphones,
            "Sony WH-1000XM5 classifies as headphones")
        expect(
            BluetoothDeviceCategory.classify(name: "JBL Charge 5", majorClass: 0x04, minorClass: 0x05)
                == .speaker,
            "JBL speaker classifies as speaker")
        expect(
            BluetoothDeviceCategory.classify(name: "Keychron Q1 Pro", majorClass: 0x05, minorClass: 0x40)
                == .keyboard,
            "Keychron classifies as keyboard")
        expect(
            BluetoothDeviceCategory.classify(name: "MX Master 3S", majorClass: 0x05, minorClass: 0x80)
                == .mouse,
            "MX Master classifies as mouse")
        expect(
            BluetoothDeviceCategory.classify(name: "Magic Trackpad", majorClass: 0x05, minorClass: 0x80)
                == .trackpad,
            "Magic Trackpad classifies as trackpad")
        expect(
            BluetoothDeviceCategory.classify(name: "DualSense Wireless Controller", majorClass: 0x05, minorClass: 0x02)
                == .gamepad,
            "DualSense classifies as gamepad")
        expect(
            BluetoothDeviceCategory.classify(name: "Unknown HID", majorClass: 0x05, minorClass: 0x02)
                == .gamepad,
            "Gamepad CoD minor class classifies as gamepad")
        expect(
            BluetoothDeviceCategory.classify(name: "Unnamed Audio", majorClass: 0x04, minorClass: 0x05)
                == .speaker,
            "Loudspeaker CoD classifies as speaker")
        expect(
            BluetoothDeviceCategory.classify(name: "Unnamed Audio", majorClass: 0x04, minorClass: 0x06)
                == .headphones,
            "Headphones CoD classifies as headphones")
        expect(
            BluetoothDeviceCategory.classify(
                name: "Headphones", majorClass: 0x04, minorClass: 0x06, vendorID: 0x004C, productID: 0x2014)
                == .airPodsPro,
            "Apple AirPods Pro 2 product ID takes precedence over generic name")
        expect(
            BluetoothDeviceCategory.classify(
                name: "Generic Device", majorClass: 0x00, minorClass: 0x00)
                == .other,
            "Unknown class and name falls back to other")
        expect(BluetoothDeviceCategory.keyboard.hasDistinctOutlineSymbol, "keyboard has distinct outline symbol")
        expect(!BluetoothDeviceCategory.airPodsPro.hasDistinctOutlineSymbol, "airPodsPro uses dimming")
    }

    static func testBatteryParsingAndFormatting() {
        let split = BluetoothBattery.parse(properties: [
            "BatteryPercentLeft": 82,
            "BatteryPercentRight": 74,
            "BatteryPercentCase": 95
        ])
        expect(split != nil, "split AirPods battery parses")
        expect(split?.primaryLevel == 74, "split battery primaryLevel is minimum of active earbuds")
        expect(split?.isSplit == true, "split battery reports isSplit")
        expect(split?.menuBarBadge == "74%", "split battery menuBarBadge uses limiting earbud")
        expect(split?.compactLabel == "L 82% · R 74% · Case 95%", "compactLabel formats L/R/Case")
        expect(split?.detailLabel == "Left 82% · Right 74% · Case 95%", "detailLabel formats Left/Right/Case")

        let single = BluetoothBattery.parse(properties: ["BatteryPercent": 61])
        expect(single?.primaryLevel == 61, "single HID BatteryPercent parses")
        expect(single?.isSplit == false, "single battery is not split")
        expect(single?.compactLabel == "61%", "single compactLabel is percent")

        let sentinel = BluetoothBattery.parse(properties: ["BatteryPercent": -1, "BatteryPercentLeft": 255])
        expect(sentinel == nil, "sentinel battery values (-1, 255) are ignored")

        let caseOnly = BluetoothBattery.parse(properties: ["BatteryPercentCase": 48])
        expect(caseOnly?.primaryLevel == 48, "case-only battery falls back to caseLevel")
        expect(caseOnly?.compactLabel == "Case 48%", "case-only label names Case")

        let merged = BluetoothBattery(single: 80).merged(with: BluetoothBattery(left: 78, right: 82, caseLevel: 90))
        expect(merged.single == 80 && merged.left == 78 && merged.caseLevel == 90, "merged combines disjoint keys")

        expect(BluetoothBattery(single: 8).tier(lowThreshold: 20) == .critical, "8% is critical")
        expect(BluetoothBattery(single: 18).tier(lowThreshold: 20) == .low, "18% is low at 20% threshold")
        expect(BluetoothBattery(single: 45).tier(lowThreshold: 20) == .normal, "45% is normal")
    }

    static func testAddressNormalization() {
        expect(
            BluetoothBattery.normalizeAddress("aa:bb:cc:dd:ee:ff") == "AA-BB-CC-DD-EE-FF",
            "colon lowercase normalizes to hyphenated uppercase")
        expect(
            BluetoothBattery.normalizeAddress("aabbccddeeff") == "AA-BB-CC-DD-EE-FF",
            "plain 12-hex normalizes to hyphenated uppercase")
        expect(
            BluetoothBattery.normalizeAddress("01-23-45-67-89-ab") == "01-23-45-67-89-AB",
            "already hyphenated address normalizes cleanly")
    }

    static func testMacBatteryStatus() {
        let discharging = MacBatteryStatus(
            percentage: 72, isCharging: false, isPluggedIn: false, timeRemainingMinutes: 195,
            deviceName: "MacBook Pro")
        expect(discharging.symbolName == "battery.75percent", "72% maps to battery.75percent")
        expect(discharging.statusDescription == "3h 15m remaining", "formats hours and minutes remaining")

        let charging = MacBatteryStatus(
            percentage: 50, isCharging: true, isPluggedIn: true, timeRemainingMinutes: 45,
            deviceName: "MacBook Pro")
        expect(charging.symbolName == "battery.100percent.bolt", "charging uses bolt symbol")
        expect(charging.statusDescription == "Charging · 45m until full", "charging formats remaining minutes")

        let full = MacBatteryStatus(
            percentage: 100, isCharging: false, isPluggedIn: true, timeRemainingMinutes: nil,
            deviceName: "MacBook Pro")
        expect(full.statusDescription == "Fully Charged", "100% plugged in reports Fully Charged")
    }

    static func testRSSIAndSignalQuality() {
        let strong = BluetoothDevice(
            address: "11-22-33-44-55-66", name: "AirPods", category: .airPodsPro, isConnected: true, rssi: -48)
        expect(strong.signalQuality == .excellent, "-48 dBm is excellent")

        let weak = BluetoothDevice(
            address: "11-22-33-44-55-67", name: "Mouse", category: .mouse, isConnected: true, rssi: -92)
        expect(weak.signalQuality == .weak, "-92 dBm is weak")

        let invalid = BluetoothDevice(
            address: "11-22-33-44-55-68", name: "Speaker", category: .speaker, isConnected: true, rssi: 127)
        expect(invalid.rssi == nil && invalid.signalQuality == nil, "sentinel 127 RSSI is discarded")
    }

    static func testPinnedDevicesSerialization() {
        let original = [
            BluetoothPinnedDevice(
                address: "aa:bb:cc:dd:ee:01",
                cachedName: "AirPods Pro",
                cachedCategory: .airPodsPro,
                showBatteryPercent: true,
                preventAccidentalDisconnect: true),
            BluetoothPinnedDevice(
                address: "AA-BB-CC-DD-EE-02",
                cachedName: "MX Master 3S",
                cachedCategory: .mouse,
                showBatteryPercent: false,
                preventAccidentalDisconnect: false)
        ]
        let encoded = BluetoothPinnedDevice.encodeList(original)
        let decoded = BluetoothPinnedDevice.decodeList(from: encoded)
        expect(decoded.count == 2, "pinned list round-trips count")
        expect(decoded[0].address == "AA-BB-CC-DD-EE-01", "pinned address normalized on round-trip")
        expect(decoded[0].preventAccidentalDisconnect, "preventAccidentalDisconnect preserved")
        expect(!decoded[1].showBatteryPercent, "showBatteryPercent preserved")
        expect(BluetoothPinnedDevice.decodeList(from: "not json").isEmpty, "invalid JSON returns empty list")
    }

    static func testDeviceSortingAndFuzzySearch() {
        let airpods = BluetoothDevice(
            address: "00-00-00-00-00-01", name: "AirPods Pro", category: .airPodsPro, isConnected: false)
        let mouse = BluetoothDevice(
            address: "00-00-00-00-00-02", name: "MX Master 3S", category: .mouse, isConnected: true)
        let sony = BluetoothDevice(
            address: "00-00-00-00-00-03", name: "Sony WH-1000XM5", category: .headphones, isConnected: true)
        let keyboard = BluetoothDevice(
            address: "00-00-00-00-00-04", name: "Keychron Q1", category: .keyboard, isConnected: false)

        let sorted = BluetoothDeviceQuery.sort(
            [keyboard, airpods, mouse, sony],
            pinnedAddresses: [airpods.address],
            favoriteAddresses: [])
        expect(sorted.map(\.name) == ["Sony WH-1000XM5", "MX Master 3S", "AirPods Pro", "Keychron Q1"],
            "connected audio first, then connected peripheral, then pinned disconnected, then other")

        let fuzzy = BluetoothDeviceQuery.filter([keyboard, airpods, mouse, sony], query: "xm5")
        expect(fuzzy.first?.name == "Sony WH-1000XM5", "fuzzy search matches substring xm5")

        let byCategory = BluetoothDeviceQuery.filter([keyboard, airpods, mouse, sony], query: "keyboard")
        expect(byCategory.first?.name == "Keychron Q1", "fuzzy search matches device category")

        let byStatus = BluetoothDeviceQuery.filter([keyboard, airpods, mouse, sony], query: "connected")
        expect(byStatus.count == 4 && byStatus[0].isConnected && byStatus[1].isConnected,
            "connected devices stay ahead when searching status")
    }

    static func testLowBatteryAlertHysteresis() {
        var policy = BluetoothBatteryAlertPolicy()
        let lowAirPods = BluetoothDevice(
            address: "AA-00-00-00-00-01",
            name: "AirPods Pro",
            category: .airPodsPro,
            isConnected: true,
            battery: BluetoothBattery(left: 15, right: 42, caseLevel: 80))

        let first = policy.evaluate(devices: [lowAirPods], threshold: 20, alertsEnabled: true)
        expect(first.count == 1, "fires once when crossing below threshold")
        expect(first.first?.componentLabel == "Left 15%", "identifies which earbud is low")

        let repeatAlert = policy.evaluate(devices: [lowAirPods], threshold: 20, alertsEnabled: true)
        expect(repeatAlert.isEmpty, "does not repeat alert while still low")

        let slightBump = BluetoothDevice(
            address: "AA-00-00-00-00-01",
            name: "AirPods Pro",
            category: .airPodsPro,
            isConnected: true,
            battery: BluetoothBattery(left: 22, right: 42, caseLevel: 80))
        _ = policy.evaluate(devices: [slightBump], threshold: 20, alertsEnabled: true)
        let stillSuppressed = policy.evaluate(devices: [lowAirPods], threshold: 20, alertsEnabled: true)
        expect(stillSuppressed.isEmpty, "does not re-alert after minor +2% bounce within hysteresis margin")

        let recharged = BluetoothDevice(
            address: "AA-00-00-00-00-01",
            name: "AirPods Pro",
            category: .airPodsPro,
            isConnected: true,
            battery: BluetoothBattery(left: 30, right: 50, caseLevel: 80))
        _ = policy.evaluate(devices: [recharged], threshold: 20, alertsEnabled: true)
        let nextCycle = policy.evaluate(devices: [lowAirPods], threshold: 20, alertsEnabled: true)
        expect(nextCycle.count == 1, "re-arms and alerts again on next discharge cycle after recharging")

        policy.reset()
        let disabled = policy.evaluate(devices: [lowAirPods], threshold: 20, alertsEnabled: false)
        expect(disabled.isEmpty, "alertsEnabled=false suppresses all alerts")
    }
}
