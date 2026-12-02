import AVFoundation
import Observation

/// Reads one reply aloud on device; starting another, or stopping, ends the one before.
@MainActor
@Observable
final class ChatSpeechPlayer: NSObject {
    private(set) var speakingID: UUID?
    @ObservationIgnored private let synthesizer = AVSpeechSynthesizer()
    @ObservationIgnored private var utterance: ObjectIdentifier?

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    func toggle(_ message: ChatMessage) {
        guard speakingID != message.id else {
            stop()
            return
        }
        stop()
        let text = ChatSpeech.plainText(of: message.text)
        guard !text.isEmpty else { return }
        let next = AVSpeechUtterance(string: text)
        speakingID = message.id
        utterance = ObjectIdentifier(next)
        synthesizer.speak(next)
    }

    func stop() {
        speakingID = nil
        utterance = nil
        synthesizer.stopSpeaking(at: .immediate)
    }

    /// Delivered after a hop, so an utterance that has since been replaced clears nothing.
    private func finished(_ id: ObjectIdentifier) {
        guard utterance == id else { return }
        speakingID = nil
        utterance = nil
    }
}

extension ChatSpeechPlayer: AVSpeechSynthesizerDelegate {
    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in finished(id) }
    }

    nonisolated func speechSynthesizer(
        _ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance
    ) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in finished(id) }
    }
}
