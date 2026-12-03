import AVFoundation

@MainActor
final class OfflineSpeech: NSObject, AVSpeechSynthesizerDelegate {
    var onFinish: (() -> Void)?
    private let synthesizer = AVSpeechSynthesizer()
    private var current: AVSpeechUtterance?
    private let spokenForms = ["dna": "D N A", "rna": "R N A", "etc": "et cetera", "pres": "president"]

    override init() {
        super.init()
        synthesizer.delegate = self
        synthesizer.usesApplicationAudioSession = false
    }

    func play(_ text: String, rate: Double) -> Bool {
        guard let voice = AVSpeechSynthesisVoice(language: "en-US") else { return false }
        stop()
        let utterance = AVSpeechUtterance(string: spokenForms[text.lowercased()] ?? text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(rate)
        utterance.volume = 0.75
        current = utterance
        synthesizer.speak(utterance)
        return true
    }

    func stop() {
        current = nil
        if synthesizer.isSpeaking { synthesizer.stopSpeaking(at: .immediate) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        Task { @MainActor in finish(utterance) }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        Task { @MainActor in finish(utterance) }
    }

    private func finish(_ utterance: AVSpeechUtterance) {
        guard current === utterance else { return }
        current = nil
        onFinish?()
    }
}
