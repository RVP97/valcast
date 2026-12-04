import Foundation

enum BluetoothSoundMode: String, CaseIterable, Codable, Sendable, Identifiable {
    case none
    case subtle

    var id: String { rawValue }

    var title: String {
        switch self {
        case .none: String(localized: "None")
        case .subtle: String(localized: "Subtle")
        }
    }
}
