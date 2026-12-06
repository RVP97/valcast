import Foundation

/// The mixer's sample math, safe on the real-time IO thread: no allocation, locks or Swift actors.
enum NotchAudioGainKernel {
    /// Scales one channel from `source` into `destination`, ramping the gain linearly across the
    /// buffer so a slider move never clicks. Returns the input's peak magnitude.
    static func render(
        source: UnsafePointer<Float>,
        sourceStride: Int,
        destination: UnsafeMutablePointer<Float>,
        destinationStride: Int,
        frames: Int,
        startGain: Float,
        endGain: Float
    ) -> Float {
        guard frames > 0 else { return 0 }
        let step = (endGain - startGain) / Float(frames)
        var gain = startGain
        var peak: Float = 0
        var sourceIndex = 0
        var destinationIndex = 0
        for _ in 0..<frames {
            let sample = source[sourceIndex]
            peak = max(peak, abs(sample))
            gain += step
            destination[destinationIndex] = min(1, max(-1, sample * gain))
            sourceIndex += sourceStride
            destinationIndex += destinationStride
        }
        return peak
    }

    /// Which tap channel feeds output channel `index`; a mono tap fills both sides of a stereo pair.
    static func sourceChannel(forOutput index: Int, sourceChannels: Int) -> Int? {
        guard sourceChannels > 0 else { return nil }
        if index < sourceChannels { return index }
        return sourceChannels == 1 && index == 1 ? 0 : nil
    }

    /// Stored as bit patterns so the IO thread reads gain through a lock-free atomic.
    static func bits(_ gain: Double) -> UInt32 {
        Float(gain).bitPattern
    }

    static func gain(fromBits bits: UInt32) -> Float {
        Float(bitPattern: bits)
    }
}
