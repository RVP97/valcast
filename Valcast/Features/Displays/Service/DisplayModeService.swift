import AppKit
import CoreGraphics

@MainActor
enum DisplayModeService {
    static func listModes() -> [DisplayModeOption] {
        var displayCount: UInt32 = 0
        guard CGGetActiveDisplayList(0, nil, &displayCount) == .success, displayCount > 0 else {
            return []
        }
        var displayIDs = [CGDirectDisplayID](repeating: 0, count: Int(displayCount))
        guard CGGetActiveDisplayList(displayCount, &displayIDs, &displayCount) == .success else {
            return []
        }
        let screenNames = Dictionary(
            NSScreen.screens.compactMap { screen -> (CGDirectDisplayID, String)? in
                guard let id = screen.deviceDescription[NSDeviceDescriptionKey("NSScreenNumber")] as? NSNumber
                else { return nil }
                return (CGDirectDisplayID(id.uint32Value), screen.localizedName)
            }, uniquingKeysWith: { first, _ in first })

        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        var collected: [DisplayModeOption] = []
        for displayID in displayIDs {
            let name = screenNames[displayID] ?? String(localized: "Display \(displayID)")
            let currentModeID = CGDisplayCopyDisplayMode(displayID)?.ioDisplayModeID

            guard let modes = CGDisplayCopyAllDisplayModes(displayID, options) as? [CGDisplayMode]
            else { continue }
            for mode in modes where mode.isUsableForDesktopGUI() {
                let refresh = Int(mode.refreshRate.rounded())
                collected.append(
                    DisplayModeOption(
                        displayID: displayID,
                        modeID: mode.ioDisplayModeID,
                        displayName: name,
                        width: mode.width,
                        height: mode.height,
                        pixelWidth: mode.pixelWidth,
                        pixelHeight: mode.pixelHeight,
                        refreshRate: refresh,
                        isCurrent: mode.ioDisplayModeID == currentModeID))
            }
        }
        return DisplayModeCatalog.deduplicated(collected)
    }

    static func currentMode(for displayID: UInt32) -> CGDisplayMode? {
        CGDisplayCopyDisplayMode(displayID)
    }

    static func apply(_ option: DisplayModeOption, permanent: Bool) -> Bool {
        let options = [kCGDisplayShowDuplicateLowResolutionModes: kCFBooleanTrue] as CFDictionary
        guard let modes = CGDisplayCopyAllDisplayModes(option.displayID, options) as? [CGDisplayMode],
            let match = modes.first(where: { $0.ioDisplayModeID == option.modeID })
        else { return false }
        return apply(match, to: option.displayID, permanent: permanent)
    }

    static func apply(_ mode: CGDisplayMode, to displayID: UInt32, permanent: Bool) -> Bool {
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return false }
        guard CGConfigureDisplayWithDisplayMode(config, displayID, mode, nil) == .success else {
            CGCancelDisplayConfiguration(config)
            return false
        }
        return CGCompleteDisplayConfiguration(config, permanent ? .permanently : .forSession)
            == .success
    }

    static func canToggleMirroring() -> Bool {
        var count: UInt32 = 0
        CGGetOnlineDisplayList(0, nil, &count)
        return count >= 2
    }

    static func isMirrored() -> Bool {
        CGDisplayIsInMirrorSet(CGMainDisplayID()) != 0
    }

    static func toggleMirroring(permanent: Bool = false) -> Bool? {
        var count: UInt32 = 0
        guard CGGetOnlineDisplayList(0, nil, &count) == .success, count >= 2 else { return nil }
        var ids = [CGDirectDisplayID](repeating: 0, count: Int(count))
        guard CGGetOnlineDisplayList(count, &ids, &count) == .success else { return nil }
        let main = CGMainDisplayID()
        let currentlyMirrored = isMirrored()
        var config: CGDisplayConfigRef?
        guard CGBeginDisplayConfiguration(&config) == .success, let config else { return nil }
        for display in ids where display != main {
            let target: CGDirectDisplayID = currentlyMirrored ? kCGNullDirectDisplay : main
            CGConfigureDisplayMirrorOfDisplay(config, display, target)
        }
        let status = CGCompleteDisplayConfiguration(config, permanent ? .permanently : .forSession)
        return status == .success ? !currentlyMirrored : nil
    }
}
