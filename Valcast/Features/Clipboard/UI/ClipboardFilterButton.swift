import SwiftUI

struct ClipboardFilterButton: View {
    let filter: ClipboardFilter
    var sourceAppName: String?
    let isOpen: Bool
    let action: () -> Void

    private var label: String {
        guard let sourceAppName else { return filter.title }
        return filter == .all ? sourceAppName : "\(filter.title) · \(sourceAppName)"
    }

    var body: some View {
        HeaderMenuButton(
            title: label,
            systemImage: filter.systemImage,
            isOpen: isOpen,
            help: String(localized: "Filter by type or source app  ⌘P"),
            action: action)
    }
}
