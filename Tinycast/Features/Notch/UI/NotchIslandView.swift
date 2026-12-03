import AppKit
import SwiftUI

struct NotchIslandView: View {
    let screen: NotchScreenMetrics
    let nonNotchStyle: NotchNonNotchStyle
    let coordinator: NotchCoordinator

    var body: some View {
        let state = coordinator.state
        let expanded = state.isExpanded(on: screen.displayID)
        let silhouette = NotchGeometry.silhouette(for: screen, nonNotchStyle: nonNotchStyle)
            ?? .attachedNotch
        let isPill = silhouette == .floatingPill
        let corners = NotchGeometry.corners(
            for: screen, nonNotchStyle: nonNotchStyle, expanded: expanded)
        let closedBase = NotchGeometry.closedSize(for: screen, nonNotchStyle: nonNotchStyle)
        let wing = CGFloat(state.closedPresentation.wingWidth)
        let closedTotalWidth = min(
            closedBase.width + wing * 2 + (isPill ? 0 : corners.top * 2),
            max(closedBase.width, screen.frame.width - 24))
        let expandedSize = NotchGeometry.expandedSize(for: screen)
        let width = expanded ? expandedSize.width + (isPill ? 0 : corners.top * 2) : closedTotalWidth
        let height = expanded ? expandedSize.height : closedBase.height
        let topInset = NotchGeometry.topInset(
            for: screen, nonNotchStyle: nonNotchStyle, expanded: expanded)
        let shape = NotchShape(
            topCornerRadius: corners.top,
            bottomCornerRadius: corners.bottom,
            isFloatingPill: isPill)

        VStack(spacing: 0) {
            ZStack(alignment: .top) {
                if expanded {
                    expandedContent(
                        topClearance: topClearance(isPill: isPill),
                        sideInset: isPill ? 14 : corners.top + 14)
                        .transition(.opacity.combined(with: .scale(scale: 0.96, anchor: .top)))
                } else if state.closedPresentation != .idle {
                    NotchClosedWingsView(
                        presentation: state.closedPresentation,
                        artwork: coordinator.nowPlaying.artwork,
                        centerGapWidth: isPill ? 24 : closedBase.width)
                        .padding(.horizontal, isPill ? 4 : corners.top)
                        .frame(width: width, height: height)
                        .transition(.opacity)
                }
            }
            .frame(width: width, height: height)
            .clipShape(shape)
            .background {
                shape
                    .fill(.black)
                    .overlay {
                        if expanded || isPill {
                            shape.stroke(.white.opacity(expanded ? 0.13 : 0.16), lineWidth: 0.5)
                        }
                    }
                    .shadow(
                        color: .black.opacity(expanded ? 0.48 : (isPill ? 0.32 : 0)),
                        radius: expanded ? 18 : 8,
                        y: expanded ? 8 : 3)
            }
            .padding(.top, topInset)
            Spacer(minLength: 0)
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
        .animation(.spring(response: 0.34, dampingFraction: 0.80), value: expanded)
        .animation(.spring(response: 0.28, dampingFraction: 0.84), value: state.closedPresentation)
        .accessibilityElement(children: .contain)
        .accessibilityLabel(String(localized: "Notch"))
    }

    private func topClearance(isPill: Bool) -> CGFloat {
        if screen.hasHardwareNotch { return max(28, ceil(screen.safeAreaTop) + 2) }
        return isPill ? 10 : 14
    }

    private func expandedContent(topClearance: CGFloat, sideInset: CGFloat) -> some View {
        let modules = coordinator.modules
        let activeModule = modules.first { $0.id == coordinator.state.selectedModuleID } ?? modules.first
        return VStack(spacing: 10) {
            HStack(spacing: 4) {
                ForEach(modules, id: \.id) { module in
                    moduleTabButton(module, isSelected: module.id == activeModule?.id)
                }
                Spacer(minLength: 4)
                Button {
                    coordinator.openSettings()
                } label: {
                    Image(systemName: "gearshape.fill")
                        .font(.system(size: 11, weight: .medium))
                        .foregroundStyle(.white.opacity(0.55))
                        .frame(width: 24, height: 24)
                        .background(.white.opacity(0.07), in: Circle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(String(localized: "Notch Settings"))
            }
            .padding(.top, topClearance)

            if let activeModule {
                activeModule.makePageView()
                    .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
            }
        }
        .padding(.horizontal, sideInset)
        .padding(.bottom, 14)
    }

    private func moduleTabButton(_ module: any NotchModule, isSelected: Bool) -> some View {
        Button {
            coordinator.selectModule(id: module.id)
        } label: {
            HStack(spacing: 4) {
                ZStack(alignment: .topTrailing) {
                    Image(systemName: module.systemImage)
                        .font(.system(size: 11, weight: .semibold))
                    if module.hasActiveBadge && !isSelected {
                        Circle()
                            .fill(.orange)
                            .frame(width: 5, height: 5)
                            .offset(x: 2, y: -2)
                    }
                }
                if isSelected {
                    Text(verbatim: module.title)
                        .font(.caption2.weight(.semibold))
                        .lineLimit(1)
                }
            }
            .foregroundStyle(isSelected ? .black : .white.opacity(0.7))
            .padding(.horizontal, isSelected ? 9 : 7)
            .padding(.vertical, 5)
            .background(
                isSelected ? Color.white : Color.white.opacity(0.08),
                in: Capsule())
        }
        .buttonStyle(.plain)
        .accessibilityLabel(module.title)
    }
}
