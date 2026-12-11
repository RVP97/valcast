import Foundation

@main
@MainActor
struct AudioTests {
    static var failures = 0

    static func main() {
        testTransportMappingAndIcons()
        testMuteStateMachineHardwareAndFallback()
        testMuteStateMachinePushModesAndQuitRestore()
        testPriorityPolicyOutputAndInput()
        testPriorityPolicyPreventsBluetoothMicHijack()
        testPriorityPolicySystemAlertPinning()
        testFavoriteCycler()
        testDeviceSearchAndFiltering()

        print(failures == 0 ? "\nALL PASSED" : "\n\(failures) FAILED")
        exit(failures == 0 ? 0 : 1)
    }

    private static func check(_ label: String, _ condition: Bool) {
        if condition {
            print("  ok   \(label)")
        } else {
            print("  FAIL \(label)")
            failures += 1
        }
    }

    private static func makeDevice(
        uid: String,
        name: String,
        manufacturer: String = "Apple Inc.",
        transport: AudioTransportType = .builtIn,
        hasOutput: Bool = true,
        hasInput: Bool = false,
        outputVolume: Double? = 0.6,
        isOutputMuted: Bool = false,
        hasOutputMuteControl: Bool = true,
        inputVolume: Double? = nil,
        isInputMuted: Bool = false,
        hasInputMuteControl: Bool = false
    ) -> AudioDevice {
        AudioDevice(
            id: uid,
            hardwareID: UInt32(abs(uid.hashValue) % 1000 + 1),
            name: name,
            manufacturer: manufacturer,
            transport: transport,
            hasOutput: hasOutput,
            hasInput: hasInput,
            outputVolume: outputVolume,
            isOutputMuted: isOutputMuted,
            hasOutputMuteControl: hasOutputMuteControl,
            inputVolume: inputVolume,
            isInputMuted: isInputMuted,
            hasInputMuteControl: hasInputMuteControl,
            sampleRate: 48_000)
    }

    // MARK: - Transport & Icons

    private static func testTransportMappingAndIcons() {
        check("maps 'bltn' to builtIn", AudioTransportType.fromCoreAudioRaw(0x626C_746E) == .builtIn)
        check("maps 'blue' to bluetooth", AudioTransportType.fromCoreAudioRaw(0x626C_7565) == .bluetooth)
        check("maps 'blea' to bluetoothLE", AudioTransportType.fromCoreAudioRaw(0x626C_6561) == .bluetoothLE)
        check("maps 'usb ' to usb", AudioTransportType.fromCoreAudioRaw(0x7573_6220) == .usb)
        check("maps 'airp' to airPlay", AudioTransportType.fromCoreAudioRaw(0x6169_7270) == .airPlay)
        check("maps 'hdmi' to hdmi", AudioTransportType.fromCoreAudioRaw(0x6864_6D69) == .hdmi)
        check("maps 'dprt' to displayPort", AudioTransportType.fromCoreAudioRaw(0x6470_7274) == .displayPort)
        check("maps 'virt' to virtual", AudioTransportType.fromCoreAudioRaw(0x7669_7274) == .virtual)
        check("maps 'grup' to aggregate", AudioTransportType.fromCoreAudioRaw(0x6772_7570) == .aggregate)
        check("maps unknown FourCC safely", AudioTransportType.fromCoreAudioRaw(0x1234_5678) == .unknown)

        check(
            "AirPods Pro gets airpodspro symbol",
            AudioTransportType.bluetooth.sfSymbol(isInput: false, deviceName: "Rodrigo's AirPods Pro")
                == "airpodspro")
        check(
            "AirPods Max gets airpodsmax symbol",
            AudioTransportType.bluetooth.sfSymbol(isInput: false, deviceName: "AirPods Max") == "airpodsmax")
        check(
            "Sony headphones get headphones symbol",
            AudioTransportType.bluetooth.sfSymbol(isInput: false, deviceName: "Sony WH-1000XM5")
                == "headphones")
        check(
            "USB mic gets signal meter symbol",
            AudioTransportType.usb.sfSymbol(isInput: true, deviceName: "Shure MV7")
                == "mic.and.signal.meter.fill")
        check(
            "HDMI output gets display symbol",
            AudioTransportType.hdmi.sfSymbol(isInput: false, deviceName: "LG UltraFine") == "display")
        check(
            "AirPlay HomePod gets homepod symbol",
            AudioTransportType.airPlay.sfSymbol(isInput: false, deviceName: "Office HomePod")
                == "homepod.fill")
    }

    // MARK: - Mute State Machine

    private static func testMuteStateMachineHardwareAndFallback() {
        var machine = AudioMuteStateMachine()

        let hwMic = makeDevice(
            uid: "builtin-mic", name: "MacBook Pro Microphone", transport: .builtIn,
            hasOutput: false, hasInput: true, inputVolume: 0.8, isInputMuted: false,
            hasInputMuteControl: true)
        let muteHW = machine.planToggle(for: hwMic)
        check(
            "hardware mute device uses kAudioDevicePropertyMute",
            muteHW == .setHardwareMute(deviceUID: "builtin-mic", muted: true))
        check("tracks app ownership when muting hardware mic", machine.mutedByAppUIDs.contains("builtin-mic"))

        let hwMicMuted = makeDevice(
            uid: "builtin-mic", name: "MacBook Pro Microphone", transport: .builtIn,
            hasOutput: false, hasInput: true, inputVolume: 0.8, isInputMuted: true,
            hasInputMuteControl: true)
        let unmuteHW = machine.planToggle(for: hwMicMuted)
        check(
            "unmutes hardware mute device",
            unmuteHW == .setHardwareMute(deviceUID: "builtin-mic", muted: false))
        check(
            "clears app ownership when unmuting",
            !machine.mutedByAppUIDs.contains("builtin-mic"))

        // USB/Bluetooth mic without hardware mute falls back to dropping gain to 0 and restoring it.
        let usbMic = makeDevice(
            uid: "usb-mic", name: "Blue Yeti", transport: .usb,
            hasOutput: false, hasInput: true, inputVolume: 0.64, isInputMuted: false,
            hasInputMuteControl: false)
        check("fallback mic starts unmuted", !machine.effectiveInputMuted(for: usbMic))

        let muteFallback = machine.planToggle(for: usbMic)
        check(
            "fallback mute sets gain to 0",
            muteFallback == .setFallbackGain(deviceUID: "usb-mic", gain: 0, isMuted: true))
        check("saves pre-mute gain", machine.savedInputGains["usb-mic"] == 0.64)

        let usbMicAtZero = makeDevice(
            uid: "usb-mic", name: "Blue Yeti", transport: .usb,
            hasOutput: false, hasInput: true, inputVolume: 0.0, isInputMuted: false,
            hasInputMuteControl: false)
        check("fallback mic reads muted when gain is 0", machine.effectiveInputMuted(for: usbMicAtZero))

        let unmuteFallback = machine.planToggle(for: usbMicAtZero)
        check(
            "fallback unmute restores exact saved gain",
            unmuteFallback == .setFallbackGain(deviceUID: "usb-mic", gain: 0.64, isMuted: false))

        // Unmuting a device that was already at 0 before we saw it restores a sensible default gain.
        var fresh = AudioMuteStateMachine()
        let unmuteUnknownZero = fresh.planToggle(for: usbMicAtZero)
        check(
            "fallback unmute from unknown zero restores default gain",
            unmuteUnknownZero
                == .setFallbackGain(
                    deviceUID: "usb-mic", gain: AudioMuteStateMachine.defaultRestoreGain, isMuted: false))

        // Device with neither mute nor gain control reports unsupported cleanly.
        let lockedMic = makeDevice(
            uid: "virtual-mic", name: "BlackHole 2ch", transport: .virtual,
            hasOutput: false, hasInput: true, inputVolume: nil, isInputMuted: false,
            hasInputMuteControl: false)
        check("device without mute or gain is unsupported", machine.planToggle(for: lockedMic) == .unsupported)
    }

    private static func testMuteStateMachinePushModesAndQuitRestore() {
        var machine = AudioMuteStateMachine()
        let mic = makeDevice(
            uid: "mic-1", name: "Studio Mic", transport: .usb,
            hasOutput: false, hasInput: true, inputVolume: 0.7, isInputMuted: true,
            hasInputMuteControl: true)

        // Push-to-Talk: press unmutes, duplicate press ignored, release mutes again.
        let pttPress = machine.planPushPress(for: mic, mode: .pushToTalk)
        check("PTT press unmutes", pttPress == .setHardwareMute(deviceUID: "mic-1", muted: false))
        check("PTT ignores repeat press while held", machine.planPushPress(for: mic, mode: .pushToTalk) == nil)
        let pttRelease = machine.planPushRelease(for: mic, mode: .pushToTalk)
        check("PTT release mutes", pttRelease == .setHardwareMute(deviceUID: "mic-1", muted: true))

        // Push-to-Mute: press mutes, release unmutes.
        let ptmPress = machine.planPushPress(for: mic, mode: .pushToMute)
        check("PTM press mutes", ptmPress == .setHardwareMute(deviceUID: "mic-1", muted: true))
        let ptmRelease = machine.planPushRelease(for: mic, mode: .pushToMute)
        check("PTM release unmutes", ptmRelease == .setHardwareMute(deviceUID: "mic-1", muted: false))

        // Quit safety: restores only when app muted the mic and option is enabled.
        _ = machine.planTransition(for: mic, targetMuted: true, byApp: true)
        check(
            "quit restore returns nil when disabled",
            machine.planQuitRestore(for: mic, unmuteOnQuit: false) == nil)
        let quitRestore = machine.planQuitRestore(for: mic, unmuteOnQuit: true)
        check(
            "quit restore unmutes app-muted mic",
            quitRestore == .setHardwareMute(deviceUID: "mic-1", muted: false))

        // External mute should NOT be touched on quit.
        var externalMachine = AudioMuteStateMachine()
        check(
            "quit restore ignores externally muted mic",
            externalMachine.planQuitRestore(for: mic, unmuteOnQuit: true) == nil)

        // Persisted mute state survives relaunch (both app ownership and saved fallback gain).
        let usbMic = makeDevice(
            uid: "usb-mic-persist", name: "USB Mic", transport: .usb,
            hasOutput: false, hasInput: true, inputVolume: 0.62, isInputMuted: false,
            hasInputMuteControl: false)
        var beforeRelaunch = AudioMuteStateMachine()
        _ = beforeRelaunch.planTransition(for: usbMic, targetMuted: true, byApp: true)
        let encoded = try? JSONEncoder().encode(beforeRelaunch.persistedState)
        let decoded = encoded.flatMap {
            try? JSONDecoder().decode(AudioMuteStateMachine.PersistedState.self, from: $0)
        }
        check("persisted mute state round-trips through JSON", decoded == beforeRelaunch.persistedState)
        var afterRelaunch = AudioMuteStateMachine()
        if let decoded { afterRelaunch.restore(decoded) }
        let mutedUSB = makeDevice(
            uid: "usb-mic-persist", name: "USB Mic", transport: .usb,
            hasOutput: false, hasInput: true, inputVolume: 0, isInputMuted: false,
            hasInputMuteControl: false)
        let unmuteAfterRelaunch = afterRelaunch.planToggle(for: mutedUSB, byApp: true)
        check(
            "restored fallback mute restores saved input gain",
            unmuteAfterRelaunch == .setFallbackGain(deviceUID: "usb-mic-persist", gain: 0.62, isMuted: false))
        var quitAfterRelaunch = AudioMuteStateMachine()
        if let decoded { quitAfterRelaunch.restore(decoded) }
        check(
            "restored ownership still unmutes on a later quit",
            quitAfterRelaunch.planQuitRestore(for: mutedUSB, unmuteOnQuit: true)
                == .setFallbackGain(deviceUID: "usb-mic-persist", gain: 0.62, isMuted: false))
    }

    // MARK: - Priority & Auto-Switch Policy

    private static func testPriorityPolicyOutputAndInput() {
        let speakers = makeDevice(uid: "speakers", name: "MacBook Pro Speakers", transport: .builtIn)
        let dac = makeDevice(uid: "usb-dac", name: "Schiit Modi", transport: .usb)
        let studioMic = makeDevice(
            uid: "studio-mic", name: "Shure MV7", transport: .usb, hasOutput: false, hasInput: true)
        let builtinMic = makeDevice(
            uid: "builtin-mic", name: "MacBook Pro Microphone", transport: .builtIn,
            hasOutput: false, hasInput: true)

        let before = AudioSnapshot(
            devices: [speakers, builtinMic],
            defaultOutputUID: "speakers",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "builtin-mic")
        let afterConnect = AudioSnapshot(
            devices: [speakers, dac, builtinMic, studioMic],
            defaultOutputUID: "speakers",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "builtin-mic")

        let rules = AudioPriorityRules(
            outputPriorityUIDs: ["usb-dac", "speakers"],
            inputPriorityUIDs: ["studio-mic", "builtin-mic"],
            autoSwitchOutput: true,
            autoSwitchInput: true,
            preventBluetoothMicHijack: true,
            pinSystemAlertsToBuiltIn: false,
            pinnedSystemAlertUID: nil,
            hiddenDeviceUIDs: [])

        let connectDecision = AudioPriorityPolicy.evaluate(
            previous: before, current: afterConnect, rules: rules)
        check("switches to preferred output on connect", connectDecision.newDefaultOutputUID == "usb-dac")
        check("switches to preferred input on connect", connectDecision.newDefaultInputUID == "studio-mic")

        // Manual switch when topology did NOT change must NOT fight the user.
        let manualOverride = AudioSnapshot(
            devices: [speakers, dac, builtinMic, studioMic],
            defaultOutputUID: "speakers",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "builtin-mic")
        let afterPreferred = AudioSnapshot(
            devices: [speakers, dac, builtinMic, studioMic],
            defaultOutputUID: "usb-dac",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "studio-mic")
        let manualDecision = AudioPriorityPolicy.evaluate(
            previous: afterPreferred, current: manualOverride, rules: rules)
        check("manual switch is respected when device list is unchanged", manualDecision.isEmpty)
    }

    private static func testPriorityPolicyPreventsBluetoothMicHijack() {
        let speakers = makeDevice(uid: "speakers", name: "MacBook Pro Speakers", transport: .builtIn)
        let studioMic = makeDevice(
            uid: "studio-mic", name: "Shure MV7", transport: .usb, hasOutput: false, hasInput: true)
        let airpods = makeDevice(
            uid: "airpods", name: "AirPods Pro", transport: .bluetooth, hasOutput: true, hasInput: true)

        let before = AudioSnapshot(
            devices: [speakers, studioMic],
            defaultOutputUID: "speakers",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "studio-mic")
        // AirPods connect and macOS hijacks defaultInput to AirPods (SCO hands-free mode!).
        let afterHijack = AudioSnapshot(
            devices: [speakers, studioMic, airpods],
            defaultOutputUID: "airpods",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "airpods")

        let rules = AudioPriorityRules(
            outputPriorityUIDs: [],
            inputPriorityUIDs: [],
            autoSwitchOutput: false,
            autoSwitchInput: false,
            preventBluetoothMicHijack: true,
            pinSystemAlertsToBuiltIn: false,
            pinnedSystemAlertUID: nil,
            hiddenDeviceUIDs: [])

        let decision = AudioPriorityPolicy.evaluate(previous: before, current: afterHijack, rules: rules)
        check(
            "prevents Bluetooth SCO mic hijack by restoring Studio Mic",
            decision.newDefaultInputUID == "studio-mic")
        check(
            "leaves AirPods output untouched so A2DP stereo stays active",
            decision.newDefaultOutputUID == nil)
        check(
            "reports hijack prevention reason",
            decision.reasons.contains(
                .preventedBluetoothMicHijack(restoredName: "Shure MV7", blockedName: "AirPods Pro")))

        // If the user explicitly picks AirPods mic later (no topology change), respect it.
        let manualBT = AudioSnapshot(
            devices: [speakers, studioMic, airpods],
            defaultOutputUID: "airpods",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "airpods")
        let settledBefore = AudioSnapshot(
            devices: [speakers, studioMic, airpods],
            defaultOutputUID: "airpods",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "studio-mic")
        let manualBTDecision = AudioPriorityPolicy.evaluate(
            previous: settledBefore, current: manualBT, rules: rules)
        check("manual selection of AirPods mic is not fought", manualBTDecision.isEmpty)

        // If user explicitly ranked AirPods #1 in input priority, allow it even on connect.
        var explicitBTRules = rules
        explicitBTRules.inputPriorityUIDs = ["airpods", "studio-mic"]
        let rankedBTDecision = AudioPriorityPolicy.evaluate(
            previous: before, current: afterHijack, rules: explicitBTRules)
        check("explicitly top-ranked BT mic is allowed", rankedBTDecision.newDefaultInputUID == nil)
    }

    private static func testPriorityPolicySystemAlertPinning() {
        let speakers = makeDevice(uid: "speakers", name: "MacBook Pro Speakers", transport: .builtIn)
        let headphones = makeDevice(uid: "airpods", name: "AirPods Pro", transport: .bluetooth)

        let before = AudioSnapshot(
            devices: [speakers],
            defaultOutputUID: "speakers",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: nil)
        let after = AudioSnapshot(
            devices: [speakers, headphones],
            defaultOutputUID: "airpods",
            defaultSystemAlertUID: "airpods",
            defaultInputUID: nil)

        let rules = AudioPriorityRules(pinSystemAlertsToBuiltIn: true)
        let decision = AudioPriorityPolicy.evaluate(previous: before, current: after, rules: rules)
        check("pins system alerts back to Built-in Speakers", decision.newSystemAlertUID == "speakers")
    }

    // MARK: - Favorite Cycler

    private static func testFavoriteCycler() {
        let speakers = makeDevice(uid: "speakers", name: "Speakers", transport: .builtIn)
        let dac = makeDevice(uid: "dac", name: "USB DAC", transport: .usb)
        let airpods = makeDevice(uid: "airpods", name: "AirPods", transport: .bluetooth)
        let micOnly = makeDevice(
            uid: "mic", name: "Mic", transport: .usb, hasOutput: false, hasInput: true)
        let all = [speakers, dac, airpods, micOnly]

        let favorites = ["speakers", "offline-device", "airpods"]
        check(
            "cycles from speakers to next connected favorite (skipping offline)",
            AudioFavoriteCycler.nextOutput(
                devices: all, favoriteUIDs: favorites, hiddenUIDs: [], currentUID: "speakers")?.id == "airpods")
        check(
            "wraps around from last favorite back to first",
            AudioFavoriteCycler.nextOutput(
                devices: all, favoriteUIDs: favorites, hiddenUIDs: [], currentUID: "airpods")?.id == "speakers")
        check(
            "jumps to first favorite when current is not a favorite",
            AudioFavoriteCycler.nextOutput(
                devices: all, favoriteUIDs: favorites, hiddenUIDs: [], currentUID: "dac")?.id == "speakers")
        check(
            "falls back to all visible outputs when no favorites are configured",
            AudioFavoriteCycler.nextOutput(
                devices: all, favoriteUIDs: [], hiddenUIDs: ["dac"], currentUID: "speakers")?.id == "airpods")
        check(
            "returns nil when only current output is available",
            AudioFavoriteCycler.nextOutput(
                devices: [speakers], favoriteUIDs: [], hiddenUIDs: [], currentUID: "speakers") == nil)
    }

    // MARK: - Search & Filtering

    private static func testDeviceSearchAndFiltering() {
        let speakers = makeDevice(uid: "speakers", name: "MacBook Pro Speakers", transport: .builtIn)
        let airpods = makeDevice(
            uid: "airpods", name: "AirPods Pro", transport: .bluetooth, hasOutput: true, hasInput: true)
        let hiddenHDMI = makeDevice(uid: "hdmi", name: "DELL U2723QE", transport: .hdmi)
        let studioMic = makeDevice(
            uid: "studio", name: "Shure MV7", transport: .usb, hasOutput: false, hasInput: true)

        let snapshot = AudioSnapshot(
            devices: [speakers, airpods, hiddenHDMI, studioMic],
            defaultOutputUID: "airpods",
            defaultSystemAlertUID: "speakers",
            defaultInputUID: "studio")

        let outputs = AudioDeviceSearch.rows(
            snapshot: snapshot, filter: .outputs, query: "",
            hiddenUIDs: ["hdmi"], favoriteOutputUIDs: ["speakers"], includeHidden: false)
        check("outputs filter excludes input-only and hidden devices", outputs.count == 2)
        check("active default output sorts first", outputs.first?.device.id == "airpods")

        let withHidden = AudioDeviceSearch.rows(
            snapshot: snapshot, filter: .outputs, query: "",
            hiddenUIDs: ["hdmi"], favoriteOutputUIDs: [], includeHidden: true)
        check("includeHidden reveals hidden devices", withHidden.count == 3)

        let fuzzy = AudioDeviceSearch.rows(
            snapshot: snapshot, filter: .all, query: "shure",
            hiddenUIDs: [], favoriteOutputUIDs: [], includeHidden: false)
        check("fuzzy query matches Shure MV7", fuzzy.count == 1 && fuzzy[0].device.id == "studio")

        let transportSearch = AudioDeviceSearch.rows(
            snapshot: snapshot, filter: .outputs, query: "bluetooth",
            hiddenUIDs: [], favoriteOutputUIDs: [], includeHidden: false)
        check(
            "transport query finds Bluetooth devices",
            transportSearch.count == 1 && transportSearch[0].device.id == "airpods")
    }
}
