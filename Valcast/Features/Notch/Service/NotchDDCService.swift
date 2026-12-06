import Foundation
import IOKit
import Synchronization

/// IOKit's IOAVService I2C calls, absent from every public header; nil means DDC is unsupported.
private struct IOAVFunctions {
    typealias Create = @convention(c) (CFAllocator?, io_service_t) -> Unmanaged<CFTypeRef>?
    typealias Transfer =
        @convention(c) (CFTypeRef, UInt32, UInt32, UnsafeMutableRawPointer, UInt32) -> IOReturn

    let create: Create
    let read: Transfer
    let write: Transfer

    init?() {
        guard let handle = dlopen("/System/Library/Frameworks/IOKit.framework/IOKit", RTLD_LAZY)
        else { return nil }
        func symbol<Function>(_ name: String) -> Function? {
            dlsym(handle, name).map { unsafeBitCast($0, to: Function.self) }
        }
        guard let create: Create = symbol("IOAVServiceCreateWithService"),
            let read: Transfer = symbol("IOAVServiceReadI2C"),
            let write: Transfer = symbol("IOAVServiceWriteI2C")
        else { return nil }
        self.create = create
        self.read = read
        self.write = write
    }
}

/// One external display's DDC/CI line; every I2C transfer runs on its own serial queue.
final class NotchDDCChannel: @unchecked Sendable {
    // Unchecked: `service` is a CFTypeRef that only `queue` ever touches after init.
    private let service: CFTypeRef
    private let functions: IOAVFunctions
    private let queue: DispatchQueue
    private let state = Mutex(WriteState())

    private struct WriteState {
        var writes = NotchDDCWriteQueue()
        var isDraining = false
    }

    fileprivate init(service: CFTypeRef, functions: IOAVFunctions, displayID: UInt32) {
        self.service = service
        self.functions = functions
        queue = DispatchQueue(label: "com.rovapin.valcast.notch-ddc.\(displayID)", qos: .userInitiated)
    }

    func read(_ feature: NotchDDCFeature) async -> NotchDDCReading? {
        await withCheckedContinuation { continuation in
            queue.async { continuation.resume(returning: self.readNow(feature)) }
        }
    }

    /// Keeps only the newest value per feature, so a slider drag never builds a backlog.
    func write(_ feature: NotchDDCFeature, value: UInt16) {
        let startsDrain = state.withLock { state in
            state.writes.enqueue(feature, value: value)
            guard !state.isDraining else { return false }
            state.isDraining = true
            return true
        }
        if startsDrain { queue.async { self.drain() } }
    }

    private func drain() {
        while let next = state.withLock({ state -> NotchDDCWrite? in
            if let next = state.writes.popFirst() { return next }
            state.isDraining = false
            return nil
        }) {
            _ = writeNow(next)
            Self.pause(NotchDDCPacket.minimumWriteInterval)
        }
    }

    private func readNow(_ feature: NotchDDCFeature) -> NotchDDCReading? {
        for delay in [Duration.zero] + NotchDDCPacket.retryDelays {
            Self.pause(delay)
            var request = NotchDDCPacket.getFeature(feature.rawValue)
            guard transfer(functions.write, &request) else { continue }
            Self.pause(NotchDDCPacket.replyDelay)
            var reply = [UInt8](repeating: 0, count: NotchDDCPacket.replyLength)
            guard transfer(functions.read, &reply) else { continue }
            if let reading = NotchDDCPacket.decodeReply(reply, expecting: feature.rawValue) {
                return reading
            }
        }
        return nil
    }

    private func writeNow(_ write: NotchDDCWrite) -> Bool {
        var packet = NotchDDCPacket.setFeature(write.feature.rawValue, value: write.value)
        for delay in [Duration.zero] + NotchDDCPacket.retryDelays {
            Self.pause(delay)
            if transfer(functions.write, &packet) { return true }
        }
        return false
    }

    private func transfer(_ function: IOAVFunctions.Transfer, _ bytes: inout [UInt8]) -> Bool {
        let service = service
        return bytes.withUnsafeMutableBytes { buffer in
            guard let base = buffer.baseAddress else { return false }
            return function(
                service, UInt32(NotchDDCPacket.chipAddress), UInt32(NotchDDCPacket.hostAddress),
                base, UInt32(buffer.count)) == kIOReturnSuccess
        }
    }

    private static func pause(_ duration: Duration) {
        let (seconds, attoseconds) = duration.components
        let micro = seconds * 1_000_000 + attoseconds / 1_000_000_000_000
        if micro > 0 { usleep(useconds_t(micro)) }
    }
}

/// Finds external displays' AV services in the IORegistry and pairs each with its display.
enum NotchDDCDiscovery {
    struct Link: Sendable {
        let displayID: UInt32
        let channel: NotchDDCChannel
    }

    private static let framebufferClasses = ["AppleCLCD2", "IOMobileFramebufferShim"]
    private static let avServiceClass = "DCPAVServiceProxy"

    /// IOKit walks and IOAVService creation block, so discovery never runs on the main actor.
    @concurrent
    static func links(for displays: [NotchDisplayIdentity]) async -> [Link] {
        guard !displays.isEmpty, let functions = IOAVFunctions() else { return [] }
        let services = externalServices(functions)
        let matches = NotchDisplayMatcher.match(
            displays: displays, services: services.map(\.identity))
        return displays.compactMap { display in
            guard let index = matches[display.displayID] else { return nil }
            return Link(
                displayID: display.displayID,
                channel: NotchDDCChannel(
                    service: services[index].service, functions: functions,
                    displayID: display.displayID))
        }
    }

    /// Each proxy follows its own framebuffer in the registry walk, as on every Apple silicon Mac.
    private static func externalServices(
        _ functions: IOAVFunctions
    ) -> [(identity: NotchAVServiceIdentity, service: CFTypeRef)] {
        let root = IORegistryGetRootEntry(kIOMainPortDefault)
        defer { IOObjectRelease(root) }
        var iterator: io_iterator_t = 0
        guard
            IORegistryEntryCreateIterator(
                root, kIOServicePlane, IOOptionBits(kIORegistryIterateRecursively), &iterator)
                == KERN_SUCCESS
        else { return [] }
        defer { IOObjectRelease(iterator) }

        var found: [(identity: NotchAVServiceIdentity, service: CFTypeRef)] = []
        var framebuffer: NotchAVServiceIdentity?
        var entry = IOIteratorNext(iterator)
        while entry != 0 {
            if framebufferClasses.contains(where: { IOObjectConformsTo(entry, $0) != 0 }) {
                framebuffer = identity(of: entry, index: found.count)
            } else if IOObjectConformsTo(entry, avServiceClass) != 0, let paired = framebuffer {
                framebuffer = nil
                if property(entry, "Location") as? String == "External",
                    let service = functions.create(kCFAllocatorDefault, entry)?.takeRetainedValue()
                {
                    found.append((paired, service))
                }
            }
            IOObjectRelease(entry)
            entry = IOIteratorNext(iterator)
        }
        return found
    }

    private static func identity(of entry: io_registry_entry_t, index: Int) -> NotchAVServiceIdentity {
        var identity = NotchAVServiceIdentity(index: index)
        identity.edidUUID = property(entry, "EDID UUID") as? String
        guard let attributes = property(entry, "DisplayAttributes") as? [String: Any],
            let product = attributes["ProductAttributes"] as? [String: Any]
        else { return identity }
        identity.vendor = number(product["LegacyManufacturerID"])
        identity.product = number(product["ProductID"])
        identity.serial = number(product["SerialNumber"])
        identity.name = product["ProductName"] as? String
        return identity
    }

    private static func number(_ value: Any?) -> UInt32? {
        guard let value = (value as? NSNumber)?.int64Value, value >= 0, value <= Int64(UInt32.max)
        else { return nil }
        return UInt32(value)
    }

    private static func property(_ entry: io_registry_entry_t, _ key: String) -> Any? {
        IORegistryEntryCreateCFProperty(entry, key as CFString, kCFAllocatorDefault, 0)?
            .takeRetainedValue()
    }
}
