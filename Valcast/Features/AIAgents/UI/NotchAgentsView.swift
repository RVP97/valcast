import SwiftUI

/// The notch's Agents page: the pending permission prompt first, otherwise every live session.
struct NotchAgentsView: View {
    let coordinator: AIAgentsCoordinator

    var body: some View {
        let board = coordinator.board
        Group {
            if let prompt = board.activePrompt {
                NotchAgentPromptCard(
                    prompt: prompt,
                    projectName: board.sessions[prompt.session]?.projectName(home: coordinator.homePath)
                        ?? prompt.session.agentName,
                    queuedCount: board.prompts.count - 1,
                    coordinator: coordinator)
                    .transition(.opacity)
            } else if board.sessions.isEmpty {
                emptyState
            } else {
                ScrollView(.vertical) {
                    VStack(spacing: 4) {
                        ForEach(board.orderedSessions) { session in
                            NotchAgentSessionRow(
                                session: session, home: coordinator.homePath, coordinator: coordinator)
                        }
                    }
                }
                .scrollIndicators(.never)
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .animation(NotchMicroMotion.ifEnabled(NotchMicroMotion.state), value: board.activePrompt?.id)
    }

    private var emptyState: some View {
        VStack(spacing: 6) {
            Image(systemName: "sparkles")
                .font(.title3)
                .foregroundStyle(.white.opacity(0.45))
            Text("No agent sessions")
                .font(.callout.weight(.semibold))
                .foregroundStyle(.white.opacity(0.85))
            Text("Claude Code and Codex sessions appear here once their hooks are installed.")
                .font(.caption)
                .foregroundStyle(.white.opacity(0.55))
                .multilineTextAlignment(.center)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity)
    }
}

private struct NotchAgentPromptCard: View {
    let prompt: AgentPermissionPrompt
    let projectName: String
    let queuedCount: Int
    let coordinator: AIAgentsCoordinator

    var body: some View {
        VStack(alignment: .leading, spacing: 8) {
            HStack(spacing: 8) {
                Image(systemName: "hand.raised.fill")
                    .font(.system(size: 11, weight: .semibold))
                    .foregroundStyle(.orange)
                    .frame(width: 22, height: 22)
                    .background(.orange.opacity(0.16), in: Circle())
                Text("\(prompt.session.agentName) wants to use \(prompt.summary.displayToolName)")
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.white)
                    .lineLimit(1)
                Spacer(minLength: 4)
                Text(verbatim: projectName)
                    .font(.caption.weight(.medium))
                    .foregroundStyle(.white.opacity(0.55))
                    .lineLimit(1)
                if queuedCount > 0 {
                    Text(verbatim: "+\(queuedCount)")
                        .font(.caption2.weight(.semibold).monospacedDigit())
                        .foregroundStyle(.orange)
                        .accessibilityLabel(Text("\(queuedCount) more waiting"))
                }
            }
            if let detail = prompt.summary.detail {
                Text(verbatim: detail)
                    .font(.system(.caption, design: .monospaced))
                    .foregroundStyle(.white.opacity(0.85))
                    .lineLimit(2)
                    .truncationMode(.middle)
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .frame(maxWidth: .infinity, alignment: .leading)
                    .background(.white.opacity(0.07), in: RoundedRectangle(cornerRadius: 7, style: .continuous))
            }
            HStack(spacing: 6) {
                NotchAgentButton(title: "Deny", style: .secondary) {
                    coordinator.decide(prompt, .deny)
                }
                NotchAgentButton(title: "Terminal", style: .plain) {
                    coordinator.answerInTerminal(prompt)
                }
                .help(Text("Answer in Claude Code's own prompt instead"))
                Spacer(minLength: 0)
                if prompt.canAlwaysAllow {
                    NotchAgentButton(title: "Always Allow", style: .secondary) {
                        coordinator.decide(prompt, .alwaysAllow)
                    }
                }
                NotchAgentButton(title: "Allow", style: .primary) {
                    coordinator.decide(prompt, .allow)
                }
            }
        }
        .padding(10)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
        .background {
            let shape = RoundedRectangle(cornerRadius: 15, style: .continuous)
            shape.fill(.white.opacity(0.05))
                .overlay(shape.strokeBorder(Color.orange.opacity(0.3), lineWidth: 0.5))
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel(Text("Permission request from \(prompt.session.agentName)"))
    }
}

private struct NotchAgentButton: View {
    enum Style { case primary, secondary, plain }

    let title: LocalizedStringKey
    let style: Style
    let action: () -> Void

    @State private var isHovered = false

    var body: some View {
        Button(action: action) {
            Text(title)
                .font(.caption.weight(.semibold))
                .foregroundStyle(foreground)
                .padding(.horizontal, 11)
                .padding(.vertical, 5)
                .background(background, in: Capsule())
        }
        .buttonStyle(NotchTactileButtonStyle())
        .onHover { isHovered = $0 }
    }

    private var foreground: Color {
        switch style {
        case .primary: .black
        case .secondary: .white
        case .plain: .white.opacity(isHovered ? 0.9 : 0.6)
        }
    }

    private var background: Color {
        switch style {
        case .primary: .white.opacity(isHovered ? 0.88 : 1)
        case .secondary: .white.opacity(isHovered ? 0.2 : 0.12)
        case .plain: .clear
        }
    }
}

private struct NotchAgentSessionRow: View {
    let session: AgentSession
    let home: String
    let coordinator: AIAgentsCoordinator

    @State private var isHovered = false

    var body: some View {
        Button {
            coordinator.openTerminal(for: session.key)
        } label: {
            HStack(spacing: 8) {
                Circle()
                    .fill(phaseColor)
                    .frame(width: 7, height: 7)
                VStack(alignment: .leading, spacing: 1) {
                    HStack(spacing: 5) {
                        Text(verbatim: session.projectName(home: home))
                            .font(.callout.weight(.semibold))
                            .foregroundStyle(.white)
                        Text(verbatim: agentLabel)
                            .font(.caption2)
                            .foregroundStyle(.white.opacity(0.45))
                    }
                    .lineLimit(1)
                    if let subtitle {
                        Text(verbatim: subtitle)
                            .font(.caption)
                            .foregroundStyle(.white.opacity(0.55))
                            .lineLimit(1)
                            .truncationMode(.middle)
                    }
                }
                Spacer(minLength: 6)
                Text(verbatim: phaseTitle)
                    .font(.caption2.weight(.semibold))
                    .foregroundStyle(phaseColor)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .background(
                .white.opacity(isHovered ? 0.1 : 0.05),
                in: RoundedRectangle(cornerRadius: 10, style: .continuous))
            .contentShape(Rectangle())
        }
        .buttonStyle(NotchTactileButtonStyle())
        .onHover { isHovered = $0 }
        .contextMenu {
            Button {
                coordinator.openTerminal(for: session.key)
            } label: {
                isInT3Code ? Text("Open T3 Code") : Text("Open Terminal")
            }
            Button("Remove from List") { coordinator.dismiss(session.key) }
        }
        .accessibilityElement(children: .ignore)
        .accessibilityLabel(
            Text(verbatim: [session.projectName(home: home), phaseTitle, subtitle].compactMap(\.self)
                .joined(separator: ", ")))
        .accessibilityHint(
            isInT3Code ? Text("Opens T3 Code, which runs this session")
                : Text("Opens the terminal running this session"))
        .accessibilityAddTraits(.isButton)
    }

    private var isInT3Code: Bool { session.host.ownsApprovals }

    private var agentLabel: String {
        isInT3Code ? String(localized: "\(session.agentName) in T3 Code") : session.agentName
    }

    private var subtitle: String? {
        if case .needsYou(.terminal(let message?)) = session.phase { return message }
        if case .failed(let message?) = session.phase { return message }
        guard let file = session.currentFile else { return session.title }
        return String(localized: "Editing \((file as NSString).lastPathComponent)")
    }

    private var phaseTitle: String {
        switch session.phase {
        case .idle: String(localized: "Idle")
        case .working: String(localized: "Working")
        case .needsYou(.t3Code(.approval)): String(localized: "Needs approval")
        case .needsYou(.t3Code(.question)): String(localized: "Has a question")
        case .needsYou: String(localized: "Needs you")
        case .done: String(localized: "Done")
        case .failed: String(localized: "Stopped on an error")
        }
    }

    private var phaseColor: Color {
        switch session.phase {
        case .idle: .white.opacity(0.4)
        case .working: .blue
        case .needsYou: .orange
        case .done: .green
        case .failed: .red
        }
    }
}
