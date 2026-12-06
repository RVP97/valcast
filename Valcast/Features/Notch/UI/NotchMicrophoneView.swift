import AppKit
import SwiftUI

/// The app holding the microphone, resolved once per session from its bundle ID.
struct NotchMicrophoneApp: Equatable {
    let name: String
    let icon: NSImage?

    static func resolve(_ appKey: String) -> NotchMicrophoneApp {
        for candidate in NotchMicrophonePolicy.appCandidates(for: appKey) {
            guard let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: candidate)
            else { continue }
            let name = FileManager.default.displayName(atPath: url.path)
            return NotchMicrophoneApp(
                name: name.hasSuffix(".app") ? String(name.dropLast(4)) : name,
                icon: NSWorkspace.shared.icon(forFile: url.path))
        }
        return NotchMicrophoneApp(name: String(localized: "An app"), icon: nil)
    }
}

/// The Microphone page: which app is recording and for how long.
struct NotchMicrophoneView: View {
    let session: NotchCallSession
    let app: NotchMicrophoneApp

    var body: some View {
        let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
        HStack(spacing: Theme.Spacing.xl) {
            NotchMicrophoneGlyph(icon: app.icon, size: 48)
            VStack(alignment: .leading, spacing: Theme.Spacing.xxs) {
                Text(verbatim: app.name)
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Text("Using the microphone")
                    .font(.caption)
                    .foregroundStyle(.white.opacity(0.55))
            }
            Spacer(minLength: Theme.Spacing.md)
            TimelineView(.periodic(from: session.startedAt, by: 1)) { timeline in
                Text(verbatim: NotchCallSession.clock(session.elapsed(at: timeline.date)))
                    .font(.title3.weight(.semibold).monospacedDigit())
                    .foregroundStyle(.orange)
                    .contentTransition(.numericText())
            }
        }
        .padding(Theme.Spacing.lg)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .background(.white.opacity(0.05), in: shape)
        .overlay(shape.stroke(.white.opacity(0.09), lineWidth: 0.5))
        .accessibilityElement(children: .combine)
    }
}

/// The recording app's icon with the orange dot macOS uses for a live microphone.
struct NotchMicrophoneGlyph: View {
    let icon: NSImage?
    let size: CGFloat

    var body: some View {
        ZStack(alignment: .bottomTrailing) {
            if let icon {
                Image(nsImage: icon).resizable().scaledToFit()
            } else {
                Image(systemName: "mic.fill")
                    .font(.system(size: size * 0.5, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: size, height: size)
                    .background(.orange.opacity(0.16), in: Circle())
            }
            if icon != nil {
                Circle()
                    .fill(.orange)
                    .frame(width: size * 0.3, height: size * 0.3)
                    .overlay(Circle().stroke(.black, lineWidth: max(1, size * 0.05)))
            }
        }
        .frame(width: size, height: size)
        .accessibilityHidden(true)
    }
}
