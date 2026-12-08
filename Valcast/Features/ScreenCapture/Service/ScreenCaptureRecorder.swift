import AVFoundation
import CoreGraphics
import CoreMedia
import CoreVideo
import Foundation
import ImageIO
import ScreenCaptureKit
import UniformTypeIdentifiers

/// Native ScreenCaptureKit MP4 & animated GIF recorder; leaves out Valcast's own windows and sounds.
final class ScreenCaptureRecorder: NSObject, @unchecked Sendable, SCStreamOutput {
    enum Failure: Error {
        case displayNotFound
        case writerSetupFailed
        case noFrames
    }

    private let format: ScreenCaptureRecordingFormat
    private let outputURL: URL
    private let includeAudio: Bool
    private let includeMicrophone: Bool
    private let microphoneID: String?
    /// Two audio sources are written as two tracks here, then mixed into `outputURL` on stop.
    private let stagingURL: URL?
    private let queue = DispatchQueue(label: "com.rovapin.valcast.screen-recorder", qos: .userInitiated)

    private var stream: SCStream?
    private var writer: AVAssetWriter?
    private var videoInput: AVAssetWriterInput?
    private var audioInput: AVAssetWriterInput?
    private var microphoneInput: AVAssetWriterInput?
    private var started = false
    private var paused = false
    private var pauseStart: CMTime?
    private var totalPauseOffset = CMTime.zero
    private var lastScreenPTS: CMTime?
    private var gifFrames: [CGImage] = []
    private var lastGifTimestamp: Double = -1
    private let maxGifFrames = 360

    /// A `microphone` naming a device this Mac no longer has records the default input instead.
    init(
        format: ScreenCaptureRecordingFormat, outputURL: URL, includeAudio: Bool,
        microphone: ScreenCaptureMicrophone
    ) {
        self.format = format
        self.outputURL = outputURL
        self.includeAudio = includeAudio && format == .mp4
        includeMicrophone = microphone != .off && format == .mp4
        if case .device(let id) = microphone, AVCaptureDevice(uniqueID: id) != nil {
            microphoneID = id
        } else {
            microphoneID = nil
        }
        stagingURL =
            includeAudio && includeMicrophone
            ? FileManager.default.temporaryDirectory.appending(path: "recording-\(UUID().uuidString).mp4")
            : nil
        super.init()
    }

    func start(target: ScreenCaptureTarget) async throws {
        let content = try await SCShareableContent.excludingDesktopWindows(
            false, onScreenWindowsOnly: true)
        let ownPID = ProcessInfo.processInfo.processIdentifier
        let ownApps = content.applications.filter { $0.processID == ownPID }

        let filter: SCContentFilter
        let config = SCStreamConfiguration()
        config.showsCursor = true
        config.minimumFrameInterval = CMTime(value: 1, timescale: CMTimeScale(format.targetFPS))
        config.pixelFormat = kCVPixelFormatType_32BGRA
        config.capturesAudio = includeAudio
        config.excludesCurrentProcessAudio = true
        config.captureMicrophone = includeMicrophone
        config.microphoneCaptureDeviceID = microphoneID

        let pixelWidth: Int
        let pixelHeight: Int

        switch target {
        case .region(let rect):
            guard let display = content.displays.first(where: { $0.frame.intersects(rect) })
                ?? content.displays.first
            else { throw Failure.displayNotFound }
            filter = SCContentFilter(
                display: display, excludingApplications: ownApps, exceptingWindows: [])
            let local = CGRect(
                x: rect.minX - display.frame.minX,
                y: rect.minY - display.frame.minY,
                width: rect.width,
                height: rect.height)
            config.sourceRect = local
            let scale = format == .gif ? 1.0 : 2.0
            pixelWidth = max(2, (Int((rect.width * scale).rounded()) / 2) * 2)
            pixelHeight = max(2, (Int((rect.height * scale).rounded()) / 2) * 2)
        case .window(let window):
            guard let match = content.windows.first(where: { $0.windowID == window.id }) else {
                throw Failure.displayNotFound
            }
            filter = SCContentFilter(desktopIndependentWindow: match)
            let scale = format == .gif ? 1.0 : 2.0
            pixelWidth = max(2, (Int((match.frame.width * scale).rounded()) / 2) * 2)
            pixelHeight = max(2, (Int((match.frame.height * scale).rounded()) / 2) * 2)
        }

        config.width = pixelWidth
        config.height = pixelHeight

        if format == .mp4 {
            try setupMP4Writer(width: pixelWidth, height: pixelHeight)
        }

        let scStream = SCStream(filter: filter, configuration: config, delegate: nil)
        try scStream.addStreamOutput(self, type: .screen, sampleHandlerQueue: queue)
        if includeAudio {
            try? scStream.addStreamOutput(self, type: .audio, sampleHandlerQueue: queue)
        }
        if includeMicrophone {
            try? scStream.addStreamOutput(self, type: .microphone, sampleHandlerQueue: queue)
        }
        stream = scStream
        try await scStream.startCapture()
    }

    func setPaused(_ isPaused: Bool) {
        queue.sync {
            guard self.paused != isPaused else { return }
            self.paused = isPaused
        }
    }

    func stop(discard: Bool = false) async throws -> URL? {
        if let stream {
            try? await stream.stopCapture()
            self.stream = nil
        }

        if discard {
            queue.sync {
                self.writer?.cancelWriting()
                self.writer = nil
                self.gifFrames.removeAll()
            }
            try? FileManager.default.removeItem(at: outputURL)
            if let stagingURL { try? FileManager.default.removeItem(at: stagingURL) }
            return nil
        }

        if format == .gif {
            let frames: [CGImage] = queue.sync {
                let copy = self.gifFrames
                self.gifFrames.removeAll()
                return copy
            }
            guard !frames.isEmpty else { throw Failure.noFrames }
            try encodeGIF(frames: frames, fps: format.targetFPS, to: outputURL)
            return outputURL
        }

        let (activeWriter, didStart): (AVAssetWriter?, Bool) = queue.sync {
            guard self.started, let writer = self.writer else { return (self.writer, false) }
            self.videoInput?.markAsFinished()
            self.audioInput?.markAsFinished()
            self.microphoneInput?.markAsFinished()
            if let last = self.lastScreenPTS, !self.paused {
                writer.endSession(atSourceTime: CMTimeSubtract(last, self.totalPauseOffset))
            }
            return (writer, true)
        }
        guard let activeWriter, didStart else {
            activeWriter?.cancelWriting()
            try? FileManager.default.removeItem(at: activeWriter?.outputURL ?? outputURL)
            throw Failure.noFrames
        }
        await activeWriter.finishWriting()
        guard activeWriter.status == .completed else {
            throw activeWriter.error ?? Failure.writerSetupFailed
        }
        if let stagingURL {
            defer { try? FileManager.default.removeItem(at: stagingURL) }
            do {
                try await ScreenCaptureAudioMixer.mix(stagingURL, into: outputURL)
            } catch {
                // Two unmixed tracks still beat losing the take.
                try? FileManager.default.removeItem(at: outputURL)
                try FileManager.default.moveItem(at: stagingURL, to: outputURL)
            }
        }
        return outputURL
    }

    // MARK: - SCStreamOutput

    func stream(
        _ stream: SCStream, didOutputSampleBuffer sampleBuffer: CMSampleBuffer,
        of type: SCStreamOutputType
    ) {
        guard sampleBuffer.isValid else { return }
        let pts = CMSampleBufferGetPresentationTimeStamp(sampleBuffer)
        if type == .screen { lastScreenPTS = pts }

        if paused {
            if pauseStart == nil { pauseStart = pts }
            return
        }
        if let pauseStart {
            let gap = CMTimeSubtract(pts, pauseStart)
            if gap.seconds > 0 { totalPauseOffset = CMTimeAdd(totalPauseOffset, gap) }
            self.pauseStart = nil
        }
        // SCStream sends idle frames with no image while the screen is still; they fail the writer.
        if type == .screen, !Self.isCompleteFrame(sampleBuffer) { return }

        if format == .gif {
            guard type == .screen, gifFrames.count < maxGifFrames else { return }
            let now = pts.seconds
            let minStep = 1.0 / Double(format.targetFPS)
            guard lastGifTimestamp < 0 || now - lastGifTimestamp >= minStep * 0.85 else { return }
            guard let pixelBuffer = CMSampleBufferGetImageBuffer(sampleBuffer),
                let cgImage = makeCGImage(from: pixelBuffer)
            else { return }
            lastGifTimestamp = now
            gifFrames.append(cgImage)
            return
        }

        guard let writer else { return }
        let adjusted = adjustedSampleBuffer(sampleBuffer, offset: totalPauseOffset) ?? sampleBuffer
        let adjustedPTS = CMSampleBufferGetPresentationTimeStamp(adjusted)

        if !started {
            guard type == .screen else { return }
            guard writer.startWriting() else { return }
            writer.startSession(atSourceTime: adjustedPTS)
            started = true
        }

        switch type {
        case .screen:
            if let input = videoInput, input.isReadyForMoreMediaData {
                input.append(adjusted)
            }
        case .audio:
            if let input = audioInput, input.isReadyForMoreMediaData {
                input.append(adjusted)
            }
        case .microphone:
            if let input = microphoneInput, input.isReadyForMoreMediaData {
                input.append(adjusted)
            }
        default:
            break
        }
    }

    // MARK: - Helpers

    private static func isCompleteFrame(_ sample: CMSampleBuffer) -> Bool {
        guard CMSampleBufferGetImageBuffer(sample) != nil,
            let attachments = CMSampleBufferGetSampleAttachmentsArray(
                sample, createIfNecessary: false) as? [[SCStreamFrameInfo: Any]],
            let raw = attachments.first?[.status] as? Int
        else { return false }
        return SCFrameStatus(rawValue: raw) == .complete
    }

    private func setupMP4Writer(width: Int, height: Int) throws {
        let url = stagingURL ?? outputURL
        try? FileManager.default.removeItem(at: url)
        let assetWriter = try AVAssetWriter(outputURL: url, fileType: .mp4)
        let videoSettings: [String: Any] = [
            AVVideoCodecKey: AVVideoCodecType.h264,
            AVVideoWidthKey: width,
            AVVideoHeightKey: height,
            AVVideoCompressionPropertiesKey: [
                AVVideoAverageBitRateKey: max(width * height * 6, 4_000_000),
                AVVideoExpectedSourceFrameRateKey: format.targetFPS,
                AVVideoProfileLevelKey: AVVideoProfileLevelH264HighAutoLevel
            ]
        ]
        let vInput = AVAssetWriterInput(mediaType: .video, outputSettings: videoSettings)
        vInput.expectsMediaDataInRealTime = true
        guard assetWriter.canAdd(vInput) else { throw Failure.writerSetupFailed }
        assetWriter.add(vInput)

        if includeAudio {
            audioInput = Self.addAudioInput(to: assetWriter)
        }
        if includeMicrophone {
            microphoneInput = Self.addAudioInput(to: assetWriter)
        }

        writer = assetWriter
        videoInput = vInput
    }

    private static func addAudioInput(to writer: AVAssetWriter) -> AVAssetWriterInput? {
        let input = AVAssetWriterInput(mediaType: .audio, outputSettings: ScreenCaptureAudioMixer.aacSettings)
        input.expectsMediaDataInRealTime = true
        guard writer.canAdd(input) else { return nil }
        writer.add(input)
        return input
    }

    private func adjustedSampleBuffer(_ sample: CMSampleBuffer, offset: CMTime) -> CMSampleBuffer? {
        guard offset.seconds > 0.001 else { return sample }
        var count: CMItemCount = 0
        CMSampleBufferGetSampleTimingInfoArray(
            sample, entryCount: 0, arrayToFill: nil, entriesNeededOut: &count)
        guard count > 0 else { return sample }
        var timing = [CMSampleTimingInfo](repeating: .invalid, count: count)
        CMSampleBufferGetSampleTimingInfoArray(
            sample, entryCount: count, arrayToFill: &timing, entriesNeededOut: &count)
        for i in 0..<count {
            timing[i].presentationTimeStamp = CMTimeSubtract(timing[i].presentationTimeStamp, offset)
            if timing[i].decodeTimeStamp.isValid {
                timing[i].decodeTimeStamp = CMTimeSubtract(timing[i].decodeTimeStamp, offset)
            }
        }
        var output: CMSampleBuffer?
        CMSampleBufferCreateCopyWithNewTiming(
            allocator: kCFAllocatorDefault, sampleBuffer: sample,
            sampleTimingEntryCount: count, sampleTimingArray: &timing, sampleBufferOut: &output)
        return output
    }

    private func makeCGImage(from pixelBuffer: CVPixelBuffer) -> CGImage? {
        CVPixelBufferLockBaseAddress(pixelBuffer, .readOnly)
        defer { CVPixelBufferUnlockBaseAddress(pixelBuffer, .readOnly) }
        guard let base = CVPixelBufferGetBaseAddress(pixelBuffer) else { return nil }
        let width = CVPixelBufferGetWidth(pixelBuffer)
        let height = CVPixelBufferGetHeight(pixelBuffer)
        let bytesPerRow = CVPixelBufferGetBytesPerRow(pixelBuffer)
        let colorSpace = CGColorSpaceCreateDeviceRGB()
        let bitmapInfo = CGBitmapInfo.byteOrder32Little.rawValue
            | CGImageAlphaInfo.premultipliedFirst.rawValue
        guard let ctx = CGContext(
            data: base, width: width, height: height, bitsPerComponent: 8,
            bytesPerRow: bytesPerRow, space: colorSpace, bitmapInfo: bitmapInfo)
        else { return nil }
        return ctx.makeImage()
    }

    private func encodeGIF(frames: [CGImage], fps: Int, to url: URL) throws {
        try? FileManager.default.removeItem(at: url)
        guard let dest = CGImageDestinationCreateWithURL(
            url as CFURL, UTType.gif.identifier as CFString, frames.count, nil)
        else { throw Failure.writerSetupFailed }

        let fileProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [kCGImagePropertyGIFLoopCount: 0]
        ]
        CGImageDestinationSetProperties(dest, fileProps as CFDictionary)

        let delay = 1.0 / Double(max(fps, 1))
        let frameProps: [CFString: Any] = [
            kCGImagePropertyGIFDictionary: [
                kCGImagePropertyGIFDelayTime: delay,
                kCGImagePropertyGIFUnclampedDelayTime: delay
            ]
        ]
        for frame in frames {
            CGImageDestinationAddImage(dest, frame, frameProps as CFDictionary)
        }
        guard CGImageDestinationFinalize(dest) else { throw Failure.writerSetupFailed }
    }
}
