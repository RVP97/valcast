import Foundation

enum BluetoothOverviewStyle: String, CaseIterable, Codable, Sendable, Identifiable {
    case iconOnly
    case iconAndLowestBattery
    case iconAndConnectedCount

    var id: String { rawValue }

    var title: String {
        switch self {
        case .iconOnly: String(localized: "Icon Only")
        case .iconAndLowestBattery: String(localized: "Icon & Lowest Battery")
        case .iconAndConnectedCount: String(localized: "Icon & Connected Count")
        }
    }
}
