import Foundation

/// What CoreGraphics knows about a connected display, gathered by the caller.
struct NotchDisplayIdentity: Equatable, Sendable {
    let displayID: UInt32
    let vendor: UInt32
    let model: UInt32
    let serial: UInt32
    let name: String?
    let widthMillimeters: Double
    let heightMillimeters: Double
}

/// What the IORegistry framebuffer paired with one external AV service says about its display.
struct NotchAVServiceIdentity: Equatable, Sendable {
    let index: Int
    var vendor: UInt32?
    var product: UInt32?
    var serial: UInt32?
    var name: String?
    var edidUUID: String?
}

/// Pairs displays with AV services by identity, never by enumeration order.
enum NotchDisplayMatcher {
    /// Vendor and product together; anything less could be a different display.
    static let minimumScore = 4

    /// Nil when any known fact contradicts the display.
    static func score(_ display: NotchDisplayIdentity, _ service: NotchAVServiceIdentity) -> Int? {
        let edid = service.edidUUID.map(EDIDUUID.init)
        var score = 0

        guard let vendor = service.vendor ?? edid?.vendor, vendor == display.vendor else { return nil }
        score += 2
        guard let product = service.product ?? edid?.product, product == display.model else { return nil }
        score += 2

        if let serial = service.serial, serial != 0, display.serial != 0 {
            guard serial == display.serial else { return nil }
            score += 4
        }
        if let name = service.name, let displayName = display.name,
            name.caseInsensitiveCompare(displayName) == .orderedSame
        {
            score += 1
        }
        if let size = edid?.sizeCentimeters, display.widthMillimeters > 0,
            abs(Double(size.width) * 10 - display.widthMillimeters) <= 10,
            abs(Double(size.height) * 10 - display.heightMillimeters) <= 10
        {
            score += 1
        }
        return score >= minimumScore ? score : nil
    }

    /// Display ID to service index. Two displays a service cannot tell apart get neither.
    static func match(
        displays: [NotchDisplayIdentity], services: [NotchAVServiceIdentity]
    ) -> [UInt32: Int] {
        var candidates: [(display: UInt32, service: Int, score: Int)] = []
        for display in displays {
            for service in services {
                if let score = score(display, service) {
                    candidates.append((display.displayID, service.index, score))
                }
            }
        }
        var result: [UInt32: Int] = [:]
        var usedDisplays = Set<UInt32>()
        var usedServices = Set<Int>()
        while true {
            let open = candidates.filter {
                !usedDisplays.contains($0.display) && !usedServices.contains($0.service)
            }
            guard let best = open.map(\.score).max() else { break }
            let tier = open.filter { $0.score == best }
            for pair in tier {
                let displayTies = tier.count { $0.display == pair.display }
                let serviceTies = tier.count { $0.service == pair.service }
                if displayTies == 1, serviceTies == 1 {
                    result[pair.display] = pair.service
                }
                usedDisplays.insert(pair.display)
                usedServices.insert(pair.service)
            }
        }
        return result
    }

    /// `VVVVPPPP-…-…-WWYY-…SSSS…`: vendor, little-endian product and image size in centimetres.
    struct EDIDUUID: Equatable, Sendable {
        let vendor: UInt32?
        let product: UInt32?
        let sizeCentimeters: (width: UInt8, height: UInt8)?

        init(_ raw: String) {
            let hex = Array(raw.uppercased())
            func field(_ start: Int) -> UInt32? {
                guard hex.count >= start + 4 else { return nil }
                let value = UInt32(String(hex[start..<start + 4]), radix: 16)
                return value == 0 ? nil : value
            }
            vendor = field(0)
            product = field(4).map { ($0 & 0xFF) << 8 | $0 >> 8 }
            if let size = field(30) {
                sizeCentimeters = (UInt8(size >> 8), UInt8(size & 0xFF))
            } else {
                sizeCentimeters = nil
            }
        }

        static func == (lhs: Self, rhs: Self) -> Bool {
            lhs.vendor == rhs.vendor && lhs.product == rhs.product
                && lhs.sizeCentimeters?.width == rhs.sizeCentimeters?.width
                && lhs.sizeCentimeters?.height == rhs.sizeCentimeters?.height
        }
    }
}
