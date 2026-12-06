import CoreAudio
import Foundation
import OSLog
import Synchronization

/// The only state the main actor and the real-time IO thread share, and only through atomics.
final class NotchAudioTapRenderState: Sendable {
    let targetGainBits: Atomic<UInt32>
    /// Written only by the IO thread; it carries the ramp from one buffer into the next.
    let currentGainBits: Atomic<UInt32>
    let hasHeardSignal = Atomic<Bool>(false)

    init(gain: Double) {
        targetGainBits = Atomic(NotchAudioGainKernel.bits(gain))
        currentGainBits = Atomic(NotchAudioGainKernel.bits(gain))
    }
}

/// One app's tap; a gain adds the private aggregate device and IOProc that replay it, scaled.
final class NotchAudioProcessTap: Sendable {
    let plan: NotchAudioTapPlan
    private let tap: AudioHardwareTap
    private let aggregate: AudioHardwareAggregateDevice?
    private let ioProcID: AudioDeviceIOProcID?
    private let renderState: NotchAudioTapRenderState?

    private static let logger = Logger(subsystem: "com.rovapin.valcast", category: "NotchAudioTap")

    private init(
        plan: NotchAudioTapPlan,
        tap: AudioHardwareTap,
        aggregate: AudioHardwareAggregateDevice?,
        ioProcID: AudioDeviceIOProcID?,
        renderState: NotchAudioTapRenderState?
    ) {
        self.plan = plan
        self.tap = tap
        self.aggregate = aggregate
        self.ioProcID = ioProcID
        self.renderState = renderState
    }

    var hasHeardSignal: Bool {
        renderState?.hasHeardSignal.load(ordering: .relaxed) ?? true
    }

    func setGain(_ gain: Double) {
        renderState?.targetGainBits.store(NotchAudioGainKernel.bits(gain), ordering: .relaxed)
    }

    /// Off-main: creating an aggregate device and starting IO can block for tens of milliseconds.
    @concurrent
    static func make(plan: NotchAudioTapPlan) async -> NotchAudioProcessTap? {
        let system = AudioHardwareSystem.shared
        let description = CATapDescription(stereoMixdownOfProcesses: plan.processObjectIDs)
        description.uuid = UUID()
        description.name = "Valcast Volume \(plan.bundleID)"
        description.isPrivate = true
        description.muteBehavior = plan.isMuted ? .muted : .mutedWhenTapped

        let tap: AudioHardwareTap
        do {
            guard let created = try system.makeProcessTap(description: description) else { return nil }
            tap = created
        } catch {
            let reason = String(describing: error)
            logger.error("Tap for \(plan.bundleID, privacy: .public) failed: \(reason, privacy: .public)")
            return nil
        }
        if plan.isMuted {
            return NotchAudioProcessTap(
                plan: plan, tap: tap, aggregate: nil, ioProcID: nil, renderState: nil)
        }

        guard let format = try? tap.format, isFloat32(format), let tapUID = try? tap.uid else {
            logger.error("Tap for \(plan.bundleID, privacy: .public) has no float format")
            try? system.destroyProcessTap(tap)
            return nil
        }
        let composition: [String: Any] = [
            kAudioAggregateDeviceUIDKey: "com.rovapin.valcast.volume.\(UUID().uuidString)",
            kAudioAggregateDeviceNameKey: "Valcast Volume",
            kAudioAggregateDeviceIsPrivateKey: true,
            kAudioAggregateDeviceIsStackedKey: false,
            kAudioAggregateDeviceMainSubDeviceKey: plan.outputDeviceUID,
            kAudioAggregateDeviceSubDeviceListKey: [[kAudioSubDeviceUIDKey: plan.outputDeviceUID]],
            kAudioAggregateDeviceTapListKey: [
                [kAudioSubTapUIDKey: tapUID, kAudioSubTapDriftCompensationKey: true]
            ]
        ]
        guard let aggregate = try? system.makeAggregateDevice(description: composition) else {
            logger.error("Aggregate for \(plan.bundleID, privacy: .public) failed")
            try? system.destroyProcessTap(tap)
            return nil
        }

        let state = NotchAudioTapRenderState(gain: plan.gain)
        var procID: AudioDeviceIOProcID?
        let created = AudioDeviceCreateIOProcIDWithBlock(
            &procID, aggregate.id, nil, makeRenderBlock(state: state))
        guard created == noErr, let procID else {
            try? system.destroyAggregateDevice(aggregate)
            try? system.destroyProcessTap(tap)
            return nil
        }
        let started = AudioDeviceStart(aggregate.id, procID)
        guard started == noErr else {
            logger.error("IO for \(plan.bundleID, privacy: .public) did not start: \(started)")
            AudioDeviceDestroyIOProcID(aggregate.id, procID)
            try? system.destroyAggregateDevice(aggregate)
            try? system.destroyProcessTap(tap)
            return nil
        }
        return NotchAudioProcessTap(
            plan: plan, tap: tap, aggregate: aggregate, ioProcID: procID, renderState: state)
    }

    /// Stops IO before destroying what it reads, so the IOProc never runs against a dead tap.
    @concurrent
    func teardown() async {
        let system = AudioHardwareSystem.shared
        if let aggregate {
            if let ioProcID {
                AudioDeviceStop(aggregate.id, ioProcID)
                AudioDeviceDestroyIOProcID(aggregate.id, ioProcID)
            }
            try? system.destroyAggregateDevice(aggregate)
        }
        try? system.destroyProcessTap(tap)
    }

    private static func isFloat32(_ format: AudioStreamBasicDescription) -> Bool {
        format.mFormatID == kAudioFormatLinearPCM
            && format.mFormatFlags & kAudioFormatFlagIsFloat != 0
            && format.mBitsPerChannel == 32
    }

    /// Nonisolated on purpose: a closure formed on the main actor would trap on the IO thread.
    private static func makeRenderBlock(state: NotchAudioTapRenderState) -> AudioDeviceIOBlock {
        { _, inputData, _, outputData, _ in
            let inputs = UnsafeMutableAudioBufferListPointer(UnsafeMutablePointer(mutating: inputData))
            let outputs = UnsafeMutableAudioBufferListPointer(outputData)
            let start = NotchAudioGainKernel.gain(
                fromBits: state.currentGainBits.load(ordering: .relaxed))
            let target = NotchAudioGainKernel.gain(
                fromBits: state.targetGainBits.load(ordering: .relaxed))

            // Taps follow the output device's own inputs, so the mixdown is the last buffer or two.
            var left: UnsafePointer<Float>?
            var right: UnsafePointer<Float>?
            var sourceStride = 1
            var sourceFrames = 0
            let inputCount = inputs.count
            if inputCount > 0, let data = inputs[inputCount - 1].mData {
                let last = inputs[inputCount - 1]
                let channels = Int(max(1, last.mNumberChannels))
                let samples = data.assumingMemoryBound(to: Float.self)
                sourceFrames = Int(last.mDataByteSize) / (MemoryLayout<Float>.size * channels)
                if channels >= 2 {
                    sourceStride = channels
                    left = UnsafePointer(samples)
                    right = UnsafePointer(samples + 1)
                } else if inputCount > 1, inputs[inputCount - 2].mNumberChannels == 1,
                    let first = inputs[inputCount - 2].mData
                {
                    left = UnsafePointer(first.assumingMemoryBound(to: Float.self))
                    right = UnsafePointer(samples)
                } else {
                    left = UnsafePointer(samples)
                }
            }
            let sourceChannels = right == nil ? 1 : 2

            var outputChannel = 0
            var peak: Float = 0
            for buffer in outputs {
                guard let data = buffer.mData else { continue }
                memset(data, 0, Int(buffer.mDataByteSize))
                let channels = Int(buffer.mNumberChannels)
                guard channels > 0, let left else {
                    outputChannel += channels
                    continue
                }
                let samples = data.assumingMemoryBound(to: Float.self)
                let frames = min(
                    sourceFrames, Int(buffer.mDataByteSize) / (MemoryLayout<Float>.size * channels))
                for channel in 0..<channels {
                    let source = NotchAudioGainKernel.sourceChannel(
                        forOutput: outputChannel + channel, sourceChannels: sourceChannels)
                    guard let source, let pointer = source == 0 ? left : right else { continue }
                    let channelPeak = NotchAudioGainKernel.render(
                        source: pointer, sourceStride: sourceStride,
                        destination: samples + channel, destinationStride: channels,
                        frames: frames, startGain: start, endGain: target)
                    peak = max(peak, channelPeak)
                }
                outputChannel += channels
            }
            state.currentGainBits.store(target.bitPattern, ordering: .relaxed)
            if peak > 0 { state.hasHeardSignal.store(true, ordering: .relaxed) }
        }
    }
}
