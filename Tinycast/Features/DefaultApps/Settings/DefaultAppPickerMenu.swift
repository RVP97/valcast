import AppKit
import SwiftUI

/// Native dropdown menu displaying the current default app and registered candidates for one target or role.
struct DefaultAppPickerMenu: View {
    let currentApp: DefaultAppDescriptor?
    let isMixed: Bool
    let candidates: [DefaultAppDescriptor]
    let changeCountProvider: ((DefaultAppDescriptor) -> Int)?
    let disabled: Bool
    let onSelect: (DefaultAppDescriptor) -> Void
    let onChooseOther: () -> Void

    init(
        currentApp: DefaultAppDescriptor?,
        isMixed: Bool = false,
        candidates: [DefaultAppDescriptor],
        changeCountProvider: ((DefaultAppDescriptor) -> Int)? = nil,
        disabled: Bool = false,
        onSelect: @escaping (DefaultAppDescriptor) -> Void,
        onChooseOther: @escaping () -> Void
    ) {
        self.currentApp = currentApp
        self.isMixed = isMixed
        self.candidates = candidates
        self.changeCountProvider = changeCountProvider
        self.disabled = disabled
        self.onSelect = onSelect
        self.onChooseOther = onChooseOther
    }

    var body: some View {
        Menu {
            if candidates.isEmpty {
                Text("No registered apps found")
            } else {
                ForEach(candidates) { app in
                    Button {
                        onSelect(app)
                    } label: {
                        menuItemLabel(for: app)
                    }
                }
            }
            Divider()
            Button("Choose Other App…") {
                onChooseOther()
            }
        } label: {
            HStack(spacing: Theme.Spacing.sm) {
                if let currentApp, !isMixed {
                    EntryIconView(
                        source: .file(stamp: FileIconStamp.value(for: currentApp.url)),
                        fileURL: currentApp.url)
                        .frame(width: 16, height: 16)
                } else if isMixed {
                    Image(systemName: "square.stack.3d.up")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                Text(buttonTitle)
                    .lineLimit(1)
            }
        }
        .menuStyle(.borderlessButton)
        .fixedSize()
        .disabled(disabled)
        .accessibilityLabel(buttonTitle)
    }

    private var buttonTitle: String {
        if isMixed {
            if let currentApp {
                return String(localized: "Mixed (\(currentApp.name))")
            }
            return String(localized: "Mixed")
        }
        if let currentApp {
            return currentApp.disambiguatedName(within: candidates)
        }
        return String(localized: "None")
    }

    @ViewBuilder
    private func menuItemLabel(for app: DefaultAppDescriptor) -> some View {
        let isSelected = !isMixed && currentApp?.bundlePath == app.bundlePath
        let name = app.disambiguatedName(within: candidates)
        let suffix: String = {
            guard let provider = changeCountProvider else { return "" }
            let count = provider(app)
            return count > 1 ? " (\(String(localized: "\(count) changes")))" : ""
        }()
        if isSelected {
            Label("\(name)\(suffix)", systemImage: "checkmark")
        } else {
            Text(verbatim: "\(name)\(suffix)")
        }
    }
}
