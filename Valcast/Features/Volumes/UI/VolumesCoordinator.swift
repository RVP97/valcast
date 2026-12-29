import AppKit
import IOKit
import IOKit.pwr_mgt

@MainActor
@Observable
final class VolumesSession {
    private(set) var volumes: [MountedVolume] = []
    private(set) var isLoading = false
    @ObservationIgnored private var generation = 0

    func refresh() async {
        generation += 1
        let expected = generation
        isLoading = true
        let list = await VolumeService.listMountedVolumes()
        guard !Task.isCancelled, generation == expected else { return }
        volumes = list
        isLoading = false
    }
}

@MainActor
final class VolumesCoordinator {
    let session = VolumesSession()
    private let settings: AppSettings
    private let paletteCoordinator: PaletteCoordinator
    private unowned let core: AppCore
    private var sleepGuard: SystemSleepEjectGuard?

    var autoEjectOnSleep: Bool { settings.volumesAutoEjectOnSleep }

    init(settings: AppSettings, paletteCoordinator: PaletteCoordinator, core: AppCore) {
        self.settings = settings
        self.paletteCoordinator = paletteCoordinator
        self.core = core
    }

    isolated deinit {
        sleepGuard?.stop()
    }

    func start() {
        applyAutoEjectOnSleep()
    }

    func applyAutoEjectOnSleep() {
        if settings.volumesAutoEjectOnSleep {
            if sleepGuard == nil {
                let guardObj = SystemSleepEjectGuard()
                guardObj.start()
                sleepGuard = guardObj
            }
        } else {
            sleepGuard?.stop()
            sleepGuard = nil
        }
    }

    func show() {
        paletteCoordinator.togglePalette(mode: .volumes)
    }

    func eject(_ volume: MountedVolume) {
        Task {
            if let errorMessage = await VolumeService.eject(path: volume.path) {
                core.showMessage(
                    String(localized: "Couldn't eject “\(volume.name)”: \(errorMessage)"),
                    tone: .danger)
            } else {
                core.showMessage(String(localized: "Ejected “\(volume.name)”"))
            }
            await session.refresh()
        }
    }

    func ejectAll() {
        Task {
            let list = MountedVolumeFilter.ejectable(await VolumeService.listMountedVolumes(), query: "")
            guard !list.isEmpty else {
                paletteCoordinator.hidePalette(restoreFocus: true)
                core.showMessage(String(localized: "No external volumes to eject"), tone: .neutral)
                return
            }
            guard
                await core.confirm(
                    title: String(localized: "Eject All Volumes?"),
                    message: String(localized: "Eject \(list.count) mounted external volumes now?"),
                    symbol: "eject.circle.fill",
                    confirmTitle: String(localized: "Eject All"),
                    tone: .neutral,
                    confirmRole: .standard)
            else { return }
            var ejected = 0
            for volume in list {
                if await VolumeService.eject(path: volume.path) == nil {
                    ejected += 1
                }
            }
            paletteCoordinator.hidePalette(restoreFocus: true)
            if ejected == list.count {
                core.showMessage(String(localized: "Ejected \(ejected) volumes"))
            } else {
                core.showMessage(
                    String(localized: "Ejected \(ejected) of \(list.count) volumes"), tone: .neutral)
            }
            await session.refresh()
        }
    }

    func reveal(_ volume: MountedVolume) {
        paletteCoordinator.hidePalette(restoreFocus: false)
        NSWorkspace.shared.open(URL(fileURLWithPath: volume.path))
    }

    func toggleAutoEjectOnSleep() {
        settings.volumesAutoEjectOnSleep.toggle()
        applyAutoEjectOnSleep()
        core.showMessage(
            settings.volumesAutoEjectOnSleep
                ? String(localized: "Auto-Eject on Sleep Enabled")
                : String(localized: "Auto-Eject on Sleep Disabled"),
            tone: settings.volumesAutoEjectOnSleep ? .success : .neutral)
    }
}

/// Holds system sleep via `IORegisterForSystemPower` until external volumes unmount (capped at 4 s).
private final class SystemSleepEjectGuard {
    // From IOKit/IOMessage.h (`iokit_common_msg(0x270)` / `0x280`), not exported as a Swift submodule.
    private static let canSystemSleepMessage: UInt32 = 0xE000_0270
    private static let systemWillSleepMessage: UInt32 = 0xE000_0280

    private var rootPort: io_connect_t = 0
    private var notifyPort: IONotificationPortRef?
    private var notifier: io_object_t = 0

    func start() {
        guard rootPort == 0 else { return }
        let context = Unmanaged.passUnretained(self).toOpaque()
        rootPort = IORegisterForSystemPower(
            context,
            &notifyPort,
            { refcon, _, messageType, messageArgument in
                guard let refcon else { return }
                let this = Unmanaged<SystemSleepEjectGuard>.fromOpaque(refcon).takeUnretainedValue()
                this.handle(messageType: messageType, messageArgument: messageArgument)
            },
            &notifier)
        if let notifyPort, rootPort != 0 {
            CFRunLoopAddSource(
                CFRunLoopGetMain(),
                IONotificationPortGetRunLoopSource(notifyPort).takeUnretainedValue(),
                .commonModes)
        }
    }

    func stop() {
        guard rootPort != 0 else { return }
        IODeregisterForSystemPower(&notifier)
        IOServiceClose(rootPort)
        if let notifyPort {
            IONotificationPortDestroy(notifyPort)
            self.notifyPort = nil
        }
        rootPort = 0
    }

    private func handle(messageType: UInt32, messageArgument: UnsafeMutableRawPointer?) {
        let sleepID = Int(bitPattern: messageArgument)
        switch messageType {
        case Self.canSystemSleepMessage:
            IOAllowPowerChange(rootPort, sleepID)
        case Self.systemWillSleepMessage:
            let port = rootPort
            Task.detached(priority: .userInitiated) {
                let volumes = MountedVolumeFilter.ejectable(
                    await VolumeService.listMountedVolumes(), query: "")
                let deadline = ContinuousClock.now + .seconds(4)
                for volume in volumes {
                    guard ContinuousClock.now < deadline else { break }
                    _ = await VolumeService.eject(path: volume.path)
                }
                IOAllowPowerChange(port, sleepID)
            }
        default:
            break
        }
    }
}
