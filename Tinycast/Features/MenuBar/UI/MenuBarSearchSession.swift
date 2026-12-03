import Foundation
import Observation

/// Transient list of discovered menu bar items held only while Search Menu Bar Icons is open.
@MainActor
@Observable
final class MenuBarSearchSession {
    private(set) var items: [MenuBarItem] = []
    private(set) var isLoaded = false

    func update(_ scanned: [MenuBarItem]) {
        items = scanned
        isLoaded = true
    }

    func reset() {
        items = []
        isLoaded = false
    }
}
