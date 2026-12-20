import AVFoundation
import OSLog

// Both synthesis and conversion to playable PCM run off the UI thread.
private actor SpeechRenderer {
    private var engine: KokoroEngine?
    private let cache = NSCache<NSString, Clip>()

    final class Clip: Sendable {
        let wav: Data
        let frames: Int
        let peak: Float

        init(samples: [Float]) throws {
            guard !samples.isEmpty, samples.count < Int(UInt32.max - 36) / 2 else {
                throw CocoaError(.fileReadCorruptFile)
            }
            frames = samples.count
            let byteCount = UInt32(samples.count * 2)
            var data = Data(capacity: 44 + Int(byteCount))
            func integer<T: FixedWidthInteger>(_ value: T) {
                var little = value.littleEndian
                withUnsafeBytes(of: &little) { data.append(contentsOf: $0) }
            }
            data.append(contentsOf: "RIFF".utf8)
            integer(36 + byteCount)
            data.append(contentsOf: "WAVEfmt ".utf8)
            integer(UInt32(16))
            integer(UInt16(1)) // PCM
            integer(UInt16(1)) // Mono
            integer(UInt32(24_000))
            integer(UInt32(48_000))
            integer(UInt16(2))
            integer(UInt16(16))
            data.append(contentsOf: "data".utf8)
            integer(byteCount)
            var maximum: Float = 0
            var pcm = [Int16](repeating: 0, count: frames)
            for i in samples.indices {
                let sample = samples[i]
                guard sample.isFinite else { throw CocoaError(.fileReadCorruptFile) }
                maximum = max(maximum, abs(sample))
                pcm[i] = Int16(min(1, max(-1, sample)) * 32_767).littleEndian
            }
            pcm.withUnsafeBytes { data.append(contentsOf: $0) }
            wav = data
            peak = maximum
        }
    }

    init() {
        cache.totalCostLimit = 12 * 1024 * 1024
        cache.countLimit = 128
    }

    func render(_ text: String, request: KokoroSynthesisRequest) throws -> (Clip, cached: Bool) {
        try Task.checkCancellation()
        let key = text as NSString
        if let clip = cache.object(forKey: key) { return (clip, true) }
        if engine == nil { engine = try KokoroEngine() }
        guard let engine else { throw CocoaError(.fileNoSuchFile) }
        try Task.checkCancellation()
        let samples = try engine.synthesize(text, request: request)
        try Task.checkCancellation()
        let clip = try Clip(samples: samples)
        cache.setObject(clip, forKey: key, cost: clip.wav.count)
        return (clip, false)
    }
}

// AVAudioPlayer may synchronously activate the audio route from play() and stop().
private actor SpeechOutput {
    private var owner: KokoroSynthesisRequest?
    private var player: AVAudioPlayer?

    func play(_ clip: SpeechRenderer.Clip, rate: Double, for request: KokoroSynthesisRequest,
              delegate: AVAudioPlayerDelegate) throws {
        guard !request.isCancelled else { throw CancellationError() }
        let audio = try AVAudioPlayer(data: clip.wav, fileTypeHint: AVFileType.wav.rawValue)
        audio.delegate = delegate
        audio.enableRate = true
        audio.rate = Float(rate)
        audio.volume = 0.75
        #if os(iOS)
        if owner == nil {
            let session = AVAudioSession.sharedInstance()
            try session.setCategory(.playback, mode: .spokenAudio)
            try session.setActive(true)
        }
        #endif
        player?.stop()
        owner = request
        player = audio
        guard !request.isCancelled, audio.play() else {
            release(request)
            throw CocoaError(.featureUnsupported)
        }
    }

    func setRate(_ rate: Double, for request: KokoroSynthesisRequest) {
        if owner === request { player?.rate = Float(rate) }
    }

    func owns(_ audio: AVAudioPlayer, request: KokoroSynthesisRequest) -> Bool {
        owner === request && player === audio
    }

    func release(_ request: KokoroSynthesisRequest) {
        guard owner === request else { return }
        player?.stop()
        player = nil
        owner = nil
        #if os(iOS)
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
        #endif
    }
}

@MainActor
final class OfflineSpeech: NSObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    var onFinish: ((Bool) -> Void)?

    private let renderer = SpeechRenderer()
    private let output = SpeechOutput()
    private let log = Logger(subsystem: "com.lihao.spiderword", category: "KokoroSpeech")
    private var generation = 0
    private var request: KokoroSynthesisRequest?
    private var work: Task<Void, Never>?
    private var text = ""
    private var rate = 1.0

    private lazy var systemSpeech: AVSpeechSynthesizer = {
        let speech = AVSpeechSynthesizer()
        #if os(iOS)
        speech.usesApplicationAudioSession = false
        #endif
        speech.delegate = self
        return speech
    }()
    private var systemUtterance: AVSpeechUtterance?
    private let spokenForms = ["dna": "D N A", "rna": "R N A", "etc": "et cetera", "pres": "president"]

    #if os(iOS)
    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }
    #endif

    func play(_ text: String, rate: Double) {
        stop()
        self.text = text
        self.rate = rate
        generation += 1
        let id = generation
        let token = KokoroSynthesisRequest()
        request = token
        log.info("event=request id=\(id) rate=\(rate)")
        let start = ProcessInfo.processInfo.systemUptime
        work = Task { [weak self, renderer, output] in
            do {
                let (clip, cached) = try await renderer.render(text, request: token)
                guard let self, self.request === token else { return }
                let ms = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                self.log.info("event=rendered id=\(id) frames=\(clip.frames) hz=24000 peak=\(clip.peak) elapsedMs=\(ms) cached=\(cached, privacy: .public)")
                let startingRate = self.rate
                try await output.play(clip, rate: startingRate, for: token, delegate: self)
                guard self.request === token else { return }
                if self.rate != startingRate { await output.setRate(self.rate, for: token) }
                let onset = Int((ProcessInfo.processInfo.systemUptime - start) * 1000)
                self.log.info("event=playing id=\(id) rate=\(self.rate) totalMs=\(onset)")
            } catch {
                guard let self, self.request === token else { return }
                self.log.error("event=fallback id=\(id) error=\(String(describing: error), privacy: .public)")
                self.startSystemSpeech()
            }
        }
    }

    func setRate(_ value: Double) {
        rate = value
        guard let request else { return }
        log.info("event=rate id=\(self.generation) rate=\(value)")
        Task { [output] in await output.setRate(value, for: request) }
        if systemUtterance != nil { startSystemSpeech() }
    }

    func stop() {
        guard request != nil else { return }
        log.info("event=cancelled id=\(self.generation)")
        work?.cancel()
        request?.cancel()
        resetPlayback()
    }

    private func resetPlayback() {
        let finishedRequest = request
        request = nil
        work = nil
        if systemUtterance != nil {
            systemUtterance = nil
            systemSpeech.stopSpeaking(at: .immediate)
        }
        if let finishedRequest {
            Task { [output] in await output.release(finishedRequest) }
        }
    }

    private func startSystemSpeech() {
        if let request { Task { [output] in await output.release(request) } }
        if systemUtterance != nil {
            systemUtterance = nil
            systemSpeech.stopSpeaking(at: .immediate)
        }
        guard let voice = AVSpeechSynthesisVoice(language: "en-US") else {
            finish(success: false)
            return
        }
        let utterance = AVSpeechUtterance(string: spokenForms[text.lowercased()] ?? text)
        utterance.voice = voice
        utterance.rate = AVSpeechUtteranceDefaultSpeechRate * Float(rate)
        utterance.volume = 0.75
        systemUtterance = utterance
        systemSpeech.speak(utterance)
    }

    private func finish(success: Bool) {
        log.info("event=finished id=\(self.generation) success=\(success, privacy: .public)")
        resetPlayback()
        onFinish?(success)
    }

    #if os(iOS)
    @objc private nonisolated func interrupted(_ note: Notification) {
        guard let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              type == AVAudioSession.InterruptionType.began.rawValue else { return }
        Task { @MainActor [weak self] in
            guard let self, self.request != nil else { return }
            self.stop()
            self.onFinish?(true)
        }
    }
    #endif

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        Task { @MainActor in
            guard let token = self.request, await self.output.owns(player, request: token),
                  self.request === token else { return }
            self.finish(success: flag)
        }
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: Error?) {
        Task { @MainActor in
            guard let token = self.request, await self.output.owns(player, request: token),
                  self.request === token else { return }
            self.log.error("event=fallback id=\(self.generation) error=decode")
            self.startSystemSpeech()
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        endSystemSpeech(utterance)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        endSystemSpeech(utterance)
    }

    private nonisolated func endSystemSpeech(_ utterance: AVSpeechUtterance) {
        Task { @MainActor in
            guard self.systemUtterance === utterance else { return }
            self.systemUtterance = nil
            self.finish(success: true)
        }
    }
}
