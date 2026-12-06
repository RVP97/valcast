import AppKit
import SwiftUI

/// Owns the Displays page: finds DDC/CI displays when it first shows and paces every write.
@MainActor
@Observable
final class NotchDisplayControlCoordinator {
    struct Monitor: Identifiable, Equatable {
        let id: CGDirectDisplayID
        let name: String
        var brightness: NotchDDCReading?
        var contrast: NotchDDCReading?
        var input: UInt16?
        var isLoaded = false

        var answers: Bool { brightness != nil || contrast != nil || input != nil }
    }

    enum Phase: Equatable {
        case idle, scanning, ready
    }

    private(set) var monitors: [Monitor] = []
    private(set) var phase: Phase = .idle

    @ObservationIgnored private var channels: [CGDirectDisplayID: NotchDDCChannel] = [:]
    @ObservationIgnored private var scanTask: Task<Void, Never>?
    @ObservationIgnored private var generation = 0

    func pageBecameVisible() {
        guard phase == .idle else { return }
        scan()
    }

    /// A display came or went: drop every channel, and look again only when the page shows.
    func invalidate() {
        stop()
    }

    func rescan() {
        stop()
        scan()
    }

    func stop() {
        generation += 1
        scanTask?.cancel()
        scanTask = nil
        channels = [:]
        monitors = []
        phase = .idle
    }

    func setFraction(_ fraction: Double, for feature: NotchDDCFeature, on id: CGDirectDisplayID) {
        guard let index = monitors.firstIndex(where: { $0.id == id }), let channel = channels[id]
        else { return }
        let keyPath: WritableKeyPath<Monitor, NotchDDCReading?> =
            feature == .contrast ? \.contrast : \.brightness
        guard let reading = monitors[index][keyPath: keyPath] else { return }
        let value = NotchDDCReading.value(for: fraction, maximum: reading.maximum)
        guard value != reading.current else { return }
        monitors[index][keyPath: keyPath] = NotchDDCReading(current: value, maximum: reading.maximum)
        channel.write(feature, value: value)
    }

    func selectInput(_ source: NotchDDCInputSource, on id: CGDirectDisplayID) {
        guard let index = monitors.firstIndex(where: { $0.id == id }), let channel = channels[id]
        else { return }
        monitors[index].input = source.rawValue
        channel.write(.inputSource, value: source.rawValue)
    }

    private func scan() {
        generation += 1
        let expected = generation
        phase = .scanning
        let screens = NSScreen.screens.compactMap { screen in
            Self.identity(of: screen).map { (identity: $0, name: screen.localizedName) }
        }
        let identities = screens.map(\.identity)
        scanTask = Task { [weak self] in
            let links = await NotchDDCDiscovery.links(for: identities)
            guard !Task.isCancelled, let self, self.generation == expected else { return }
            self.channels = Dictionary(
                links.map { ($0.displayID, $0.channel) }, uniquingKeysWith: { first, _ in first })
            self.monitors = links.map { link in
                let name = screens.first { $0.identity.displayID == link.displayID }?.name
                return Monitor(id: link.displayID, name: name ?? String(localized: "Display"))
            }
            self.phase = .ready
            for link in links {
                let brightness = await link.channel.read(.brightness)
                let contrast = await link.channel.read(.contrast)
                let input = await link.channel.read(.inputSource)
                guard !Task.isCancelled, self.generation == expected,
                    let index = self.monitors.firstIndex(where: { $0.id == link.displayID })
                else { return }
                self.monitors[index].brightness = brightness
                self.monitors[index].contrast = contrast
                self.monitors[index].input = input.map { NotchDDCInputSource.reported($0.current) }
                self.monitors[index].isLoaded = true
            }
            self.scanTask = nil
        }
    }

    private static func identity(of screen: NSScreen) -> NotchDisplayIdentity? {
        let key = NSDeviceDescriptionKey("NSScreenNumber")
        guard let number = screen.deviceDescription[key] as? NSNumber else { return nil }
        let id = CGDirectDisplayID(number.uint32Value)
        guard CGDisplayIsBuiltin(id) == 0 else { return nil }
        let size = CGDisplayScreenSize(id)
        return NotchDisplayIdentity(
            displayID: id,
            vendor: CGDisplayVendorNumber(id),
            model: CGDisplayModelNumber(id),
            serial: CGDisplaySerialNumber(id),
            name: screen.localizedName,
            widthMillimeters: size.width,
            heightMillimeters: size.height)
    }
}
