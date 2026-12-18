import AVFoundation
import Foundation

@MainActor
public final class PronunciationPlayer: NSObject, ObservableObject, AVSpeechSynthesizerDelegate {
    private let synthesizer = AVSpeechSynthesizer()
    @Published public private(set) var activeUtteranceID: String?

    public override init() {
        super.init()
        synthesizer.delegate = self
    }

    public func speak(_ text: String, id: String, rate: Float = 0.48) {
        let trimmed = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !trimmed.isEmpty else { return }

        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
            if activeUtteranceID == id {
                activeUtteranceID = nil
                return
            }
        }

        let utterance = AVSpeechUtterance(string: trimmed)
        utterance.voice = AVSpeechSynthesisVoice(language: "en-US")
        utterance.rate = min(max(rate, 0.25), 0.75)
        utterance.pitchMultiplier = 1.0
        activeUtteranceID = id
        synthesizer.speak(utterance)
    }

    public func stop() {
        if synthesizer.isSpeaking {
            synthesizer.stopSpeaking(at: .immediate)
        }
        activeUtteranceID = nil
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.activeUtteranceID = nil
        }
    }

    nonisolated public func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in
            self.activeUtteranceID = nil
        }
    }
}
