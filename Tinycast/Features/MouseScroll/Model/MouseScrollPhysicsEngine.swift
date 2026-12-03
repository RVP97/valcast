import Foundation

struct MouseScrollFrame: Equatable, Sendable {
    let deltaX: Int32
    let deltaY: Int32
    let isActive: Bool
    let consumedModifiers: Bool
}

struct MouseScrollPhysicsEngine: Equatable, Sendable {
    static let settleEpsilon: Double = 0.25
    static let maxQueuedPixels: Double = 6000.0
    static let minTimestep: TimeInterval = 1.0 / 480.0
    static let maxTimestep: TimeInterval = 1.0 / 20.0
    // Reaching 1.5% remaining at t = duration produces a natural, non-floaty stop.
    private static let decayConstant: Double = 4.2

    private(set) var remainingX: Double = 0
    private(set) var remainingY: Double = 0
    private var carryX: Double = 0
    private var carryY: Double = 0
    private var durationSeconds: Double = 0.32
    private(set) var consumedModifiers: Bool = false

    var isActive: Bool {
        abs(remainingX) >= Self.settleEpsilon || abs(remainingY) >= Self.settleEpsilon
    }

    mutating func reset() {
        remainingX = 0
        remainingY = 0
        carryX = 0
        carryY = 0
        consumedModifiers = false
    }

    mutating func enqueue(
        impulseX: Double,
        impulseY: Double,
        durationSeconds: Double,
        consumedModifiers: Bool
    ) {
        self.durationSeconds = max(0.08, min(1.0, durationSeconds))
        self.consumedModifiers = consumedModifiers

        if impulseX != 0 {
            if impulseX * remainingX < 0 {
                remainingX = 0
                carryX = 0
            }
            remainingX = clamp(remainingX + impulseX)
        }
        if impulseY != 0 {
            if impulseY * remainingY < 0 {
                remainingY = 0
                carryY = 0
            }
            remainingY = clamp(remainingY + impulseY)
        }
    }

    mutating func step(dt rawDT: TimeInterval) -> MouseScrollFrame {
        guard isActive else {
            reset()
            return MouseScrollFrame(deltaX: 0, deltaY: 0, isActive: false, consumedModifiers: false)
        }

        let dt = min(max(rawDT, Self.minTimestep), Self.maxTimestep)
        let lambda = Self.decayConstant / durationSeconds
        let fraction = 1.0 - exp(-lambda * dt)

        let rawStepX = remainingX * fraction
        let rawStepY = remainingY * fraction
        remainingX -= rawStepX
        remainingY -= rawStepY

        var totalX = rawStepX + carryX
        var totalY = rawStepY + carryY
        let settled = !isActive

        if settled {
            totalX += remainingX
            totalY += remainingY
            remainingX = 0
            remainingY = 0
        }

        let emitX = Int32(clamping: Int(totalX.rounded()))
        let emitY = Int32(clamping: Int(totalY.rounded()))
        carryX = settled ? 0 : totalX - Double(emitX)
        carryY = settled ? 0 : totalY - Double(emitY)

        let modifiersFlag = consumedModifiers
        if settled {
            consumedModifiers = false
        }

        return MouseScrollFrame(
            deltaX: emitX,
            deltaY: emitY,
            isActive: !settled,
            consumedModifiers: modifiersFlag
        )
    }

    private func clamp(_ value: Double) -> Double {
        min(max(value, -Self.maxQueuedPixels), Self.maxQueuedPixels)
    }
}
