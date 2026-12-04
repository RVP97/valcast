import SwiftUI

struct CameraButton: View {
    /// A toggle is `on` or `secondary`, never the accent, which stays the footer's one action.
    enum Emphasis {
        case primary
        case on
        case secondary
    }

    let title: String
    var systemImage: String?
    var keyCaps: [String] = []
    var emphasis: Emphasis = .primary
    let onActivate: () -> Void

    var body: some View {
        Button(action: onActivate) {
            if let systemImage {
                Label {
                    Text(title)
                } icon: {
                    Image(systemName: systemImage)
                        .symbolVariant(emphasis == .on ? .fill : .none)
                        .contentTransition(.symbolEffect(.replace))
                }
            } else {
                Text(title)
            }
        }
        .buttonStyle(.modalAction(role, fillsWidth: false))
        .tooltip(keyCaps: keyCaps)
    }

    private var role: ModalActionButtonStyle.Role {
        switch emphasis {
        case .primary: .primary
        case .on: .standard
        case .secondary: .cancel
        }
    }
}
