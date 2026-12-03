import Foundation

struct MouseScrollAppEffect: Equatable, Sendable {
    var smoothEnabled: Bool
    var reverseVertical: Bool
    var reverseHorizontal: Bool
    var modifiersEnabled: Bool
    var buttonsEnabled: Bool

    static let bypassed = MouseScrollAppEffect(
        smoothEnabled: false,
        reverseVertical: false,
        reverseHorizontal: false,
        modifiersEnabled: false,
        buttonsEnabled: false
    )
}

enum MouseScrollRoutingDecision: Equatable, Sendable {
    case passThrough
    case rewriteDiscrete(deltaX: Double, deltaY: Double, clearModifiers: Bool)
    case enqueueSmooth(impulseX: Double, impulseY: Double, consumedModifiers: Bool)
}

enum MouseScrollButtonCommand: Equatable, Sendable {
    case navigateBack
    case navigateForward
    case closeTab
    case newTab
}

enum MouseScrollButtonDecision: Equatable, Sendable {
    case passThrough
    case suppress
    case trigger(MouseScrollButtonCommand)
}

enum MouseScrollPolicy {
    static func effect(for bundleID: String?, config: MouseScrollConfig) -> MouseScrollAppEffect {
        let base = MouseScrollAppEffect(
            smoothEnabled: config.smoothEnabled,
            reverseVertical: config.reverseVertical,
            reverseHorizontal: config.reverseHorizontal,
            modifiersEnabled: true,
            buttonsEnabled: config.sideButtons != .disabled || config.middleClickAction != .native
        )

        let normalized = bundleID?.lowercased()
        let match = normalized.flatMap { id in
            config.appRules.first { $0.bundleID.lowercased() == id }
        }

        switch config.exceptionMode {
        case .blocklist:
            guard let match else { return base }
            switch match.scope {
            case .all:
                return .bypassed
            case .smoothOnly:
                var next = base
                next.smoothEnabled = false
                return next
            case .reverseOnly:
                var next = base
                next.reverseVertical = false
                next.reverseHorizontal = false
                return next
            }
        case .allowlist:
            return match != nil ? base : .bypassed
        }
    }

    static func route(
        event: MouseScrollInputEvent,
        frontmostBundleID: String?,
        config: MouseScrollConfig,
        acceleration: inout MouseScrollAcceleration
    ) -> MouseScrollRoutingDecision {
        guard MouseScrollEventClassifier.classify(event) == .discreteMouseWheel else {
            return .passThrough
        }

        let appEffect = effect(for: frontmostBundleID, config: config)
        guard appEffect.modifiersEnabled else {
            return .passThrough
        }

        if config.bypassModifier.matches(event.modifierFlags) {
            acceleration.reset()
            return .passThrough
        }

        guard event.deltaX != 0 || event.deltaY != 0 else {
            return .passThrough
        }

        let horizontalActive = config.horizontalModifier.matches(event.modifierFlags)
        let boostActive = config.boostModifier.matches(event.modifierFlags)
        let consumedModifiers = horizontalActive || boostActive

        var dx = event.deltaX
        var dy = event.deltaY

        if horizontalActive && dy != 0 {
            dx += dy
            dy = 0
        }

        if appEffect.reverseVertical {
            dy = -dy
        }
        if appEffect.reverseHorizontal {
            dx = -dx
        }

        let boostScale = boostActive ? config.effectiveBoostMultiplier : 1.0

        if appEffect.smoothEnabled {
            let dirX = dx == 0 ? 0 : (dx > 0 ? 1 : -1)
            let dirY = dy == 0 ? 0 : (dy > 0 ? 1 : -1)
            let accel = acceleration.sample(
                directionX: dirX,
                directionY: dirY,
                at: event.timestamp,
                maxMultiplier: config.effectiveAccelerationMax
            )
            // Normalize huge driver ticks slightly while preserving multi-notch bursts cleanly.
            let step = config.effectiveStepSize * accel * boostScale
            let impulseX = normalizedNotches(dx) * step
            let impulseY = normalizedNotches(dy) * step
            return .enqueueSmooth(
                impulseX: impulseX,
                impulseY: impulseY,
                consumedModifiers: consumedModifiers
            )
        }

        let scaledX = dx * boostScale
        let scaledY = dy * boostScale
        if scaledX == event.deltaX && scaledY == event.deltaY && !consumedModifiers {
            return .passThrough
        }
        return .rewriteDiscrete(deltaX: scaledX, deltaY: scaledY, clearModifiers: consumedModifiers)
    }

    static func buttonDecision(
        buttonNumber: Int64,
        isDown: Bool,
        frontmostBundleID: String?,
        config: MouseScrollConfig,
        activeRemappedButtons: inout Set<Int64>
    ) -> MouseScrollButtonDecision {
        if !isDown {
            return activeRemappedButtons.remove(buttonNumber) != nil ? .suppress : .passThrough
        }

        let appEffect = effect(for: frontmostBundleID, config: config)
        guard appEffect.buttonsEnabled else { return .passThrough }

        let command: MouseScrollButtonCommand?
        switch buttonNumber {
        case 2:
            switch config.middleClickAction {
            case .native: command = nil
            case .closeTab: command = .closeTab
            case .newTab: command = .newTab
            case .navigateBack: command = .navigateBack
            }
        case 3:
            switch config.sideButtons {
            case .disabled: command = nil
            case .standard: command = .navigateBack
            case .swapped: command = .navigateForward
            }
        case 4:
            switch config.sideButtons {
            case .disabled: command = nil
            case .standard: command = .navigateForward
            case .swapped: command = .navigateBack
            }
        default:
            command = nil
        }

        guard let command else { return .passThrough }
        activeRemappedButtons.insert(buttonNumber)
        return .trigger(command)
    }

    private static func normalizedNotches(_ delta: Double) -> Double {
        guard delta != 0 else { return 0 }
        let sign = delta > 0 ? 1.0 : -1.0
        let magnitude = min(abs(delta), 6.0)
        return sign * max(magnitude, 0.25)
    }
}
