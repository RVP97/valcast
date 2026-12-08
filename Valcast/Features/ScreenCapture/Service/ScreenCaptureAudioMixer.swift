import AVFoundation
import CoreMedia

/// Folds a recording's separate audio tracks into one, since most players only play the first.
enum ScreenCaptureAudioMixer {
    enum Failure: Error {
        case noVideo
        case setupFailed
        case readFailed
    }

    /// Copies the video untouched and mixes every audio track of `source` into one AAC track.
    @concurrent
    static func mix(_ source: URL, into destination: URL) async throws {
        let asset = AVURLAsset(url: source)
        guard let video = try await asset.loadTracks(withMediaType: .video).first else {
            throw Failure.noVideo
        }
        let audio = try await asset.loadTracks(withMediaType: .audio)
        let hint = try await video.load(.formatDescriptions).first
        let transform = try await video.load(.preferredTransform)

        let reader = try AVAssetReader(asset: asset)
        let videoOutput = AVAssetReaderTrackOutput(track: video, outputSettings: nil)
        let audioOutput = AVAssetReaderAudioMixOutput(audioTracks: audio, audioSettings: pcmSettings)
        guard reader.canAdd(videoOutput), reader.canAdd(audioOutput) else { throw Failure.setupFailed }

        try? FileManager.default.removeItem(at: destination)
        let writer = try AVAssetWriter(outputURL: destination, fileType: .mp4)
        let videoInput = AVAssetWriterInput(mediaType: .video, outputSettings: nil, sourceFormatHint: hint)
        videoInput.transform = transform
        let audioInput = AVAssetWriterInput(mediaType: .audio, outputSettings: aacSettings)
        guard writer.canAdd(videoInput), writer.canAdd(audioInput) else { throw Failure.setupFailed }

        let pumps = [
            Pump(provider: reader.outputProvider(for: videoOutput), receiver: writer.inputReceiver(for: videoInput)),
            Pump(provider: reader.outputProvider(for: audioOutput), receiver: writer.inputReceiver(for: audioInput))
        ]
        try reader.start()
        try writer.start()
        writer.startSession(atSourceTime: .zero)

        do {
            try await withThrowingTaskGroup { group in
                for pump in pumps { group.addTask { try await pump.run() } }
                try await group.waitForAll()
            }
        } catch {
            reader.cancelReading()
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw error
        }
        guard reader.status == .completed else {
            writer.cancelWriting()
            try? FileManager.default.removeItem(at: destination)
            throw reader.error ?? Failure.readFailed
        }
        await writer.finishWriting()
        guard writer.status == .completed else { throw writer.error ?? Failure.setupFailed }
    }

    /// Each pump is drained by exactly one task; the writer interleaves, so both must run at once.
    private struct Pump: @unchecked Sendable {
        let provider: AVAssetReaderOutput.Provider<CMReadySampleBuffer<CMSampleBuffer.DynamicContent>>
        let receiver: AVAssetWriterInput.SampleBufferReceiver

        func run() async throws {
            while let sample = try await provider.next() {
                try await receiver.append(sample)
            }
            receiver.finish()
        }
    }

    private static var pcmSettings: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatLinearPCM,
            AVSampleRateKey: 48_000,
            AVNumberOfChannelsKey: 2,
            AVLinearPCMBitDepthKey: 32,
            AVLinearPCMIsFloatKey: true,
            AVLinearPCMIsNonInterleaved: false,
            AVLinearPCMIsBigEndianKey: false
        ]
    }

    static var aacSettings: [String: Any] {
        [
            AVFormatIDKey: kAudioFormatMPEG4AAC,
            AVNumberOfChannelsKey: 2,
            AVSampleRateKey: 48_000,
            AVEncoderBitRateKey: 192_000
        ]
    }
}
