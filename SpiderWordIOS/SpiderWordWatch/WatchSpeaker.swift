import AVFoundation
import Combine
import OSLog

enum WatchSpeechItem: Equatable {
    case word(Int)
    case example(Int)
}

struct WatchClipPack {
    private let data: Data
    private let count: Int
    private let payloadStart: Int

    init(url: URL) throws {
        let data = try Data(contentsOf: url, options: .mappedIfSafe)
        guard data.count >= 8, data.starts(with: "SWAC".utf8) else {
            throw CocoaError(.fileReadCorruptFile)
        }
        guard let count = Self.integer(in: data, at: 4), count > 0, count <= (data.count - 8) / 8 else {
            throw CocoaError(.fileReadCorruptFile)
        }
        self.data = data
        self.count = count
        payloadStart = 8 + count * 8
    }

    func clip(for headwordID: Int) -> Data? {
        guard (0..<count).contains(headwordID) else { return nil }
        let row = 8 + headwordID * 8
        let payloadLength = data.count - payloadStart
        guard let offset = Self.integer(in: data, at: row), let length = Self.integer(in: data, at: row + 4),
              offset <= payloadLength, length >= 7, length <= payloadLength - offset else { return nil }
        let start = payloadStart + offset
        return data.subdata(in: start..<(start + length))
    }

    private static func integer(in data: Data, at offset: Int) -> Int? {
        data.withUnsafeBytes { bytes in
            Int(exactly: UInt32(littleEndian: bytes.loadUnaligned(fromByteOffset: offset, as: UInt32.self)))
        }
    }
}

// AAC playback and system speech share one route. Session changes can block the calling thread.
private actor WatchAudioOutput {
    private lazy var pack: WatchClipPack? = {
        guard let url = Bundle.main.url(forResource: "words", withExtension: "aacpack") else { return nil }
        return try? WatchClipPack(url: url)
    }()
    private var sequence = 0
    private var player: AVAudioPlayer?
    private var sessionIsActive = false

    func preparePlayback(sequence: Int) throws {
        try Task.checkCancellation()
        guard sequence >= self.sequence else { throw CancellationError() }
        self.sequence = sequence
        player?.stop()
        player = nil
        guard !sessionIsActive else { return }
        let session = AVAudioSession.sharedInstance()
        try session.setCategory(.playback, mode: .spokenAudio)
        try session.setActive(true)
        sessionIsActive = true
    }

    func play(headwordID: Int, rate: Double, volume: Float, sequence: Int, delegate: WatchSpeaker) throws {
        try preparePlayback(sequence: sequence)
        guard let clip = pack?.clip(for: headwordID) else { throw CocoaError(.fileReadCorruptFile) }
        let audio = try AVAudioPlayer(data: clip, fileTypeHint: "public.aac-audio")
        audio.delegate = delegate
        audio.enableRate = true
        audio.rate = Float(rate)
        audio.volume = volume
        player = audio
        guard !Task.isCancelled, audio.play() else {
            stop(through: sequence)
            throw CocoaError(.featureUnsupported)
        }
    }

    func setRate(_ rate: Double, sequence: Int) {
        if self.sequence == sequence { player?.rate = Float(rate) }
    }

    func stop(through sequence: Int) {
        guard sequence >= self.sequence else { return }
        self.sequence = sequence
        player?.stop()
        player = nil
        guard sessionIsActive else { return }
        sessionIsActive = false
        try? AVAudioSession.sharedInstance().setActive(false, options: .notifyOthersOnDeactivation)
    }

    func complete(_ id: ObjectIdentifier) -> Int? {
        guard let player, ObjectIdentifier(player) == id else { return nil }
        stop(through: sequence)
        return sequence
    }
}

private struct WatchEnglishSpeech {
    let voice: AVSpeechSynthesisVoice?
    let synthesizer: AVSpeechSynthesizer

    @concurrent static func load() async -> sending Self {
        let voice = AVSpeechSynthesisVoice(language: "en-US")
        let synthesizer = AVSpeechSynthesizer()
        synthesizer.usesApplicationAudioSession = true
        return Self(voice: voice, synthesizer: synthesizer)
    }

    // Writing to buffers loads the voice without playing audio or taking the user's audio route.
    // Use a separate synthesizer so a real request can begin before preparation finishes.
    @concurrent static func warm(_ voice: AVSpeechSynthesisVoice) async -> Bool {
        guard !Task.isCancelled else { return false }
        let renderer = AVSpeechSynthesizer()
        let sample = AVSpeechUtterance(string: "One.")
        sample.voice = voice
        let (buffers, continuation) = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
        renderer.write(sample) { buffer in
            if let pcm = buffer as? AVAudioPCMBuffer, pcm.frameLength > 0 {
                continuation.yield(())
            } else {
                continuation.finish()
            }
        }
        var rendered = false
        for await _ in buffers { rendered = true }
        if Task.isCancelled {
            renderer.stopSpeaking(at: .immediate)
            return false
        }
        return rendered
    }
}

@MainActor
final class WatchSpeaker: NSObject, ObservableObject, AVAudioPlayerDelegate, AVSpeechSynthesizerDelegate {
    @Published private(set) var active: WatchSpeechItem?

    private let output = WatchAudioOutput()
    private let log = Logger(subsystem: "com.lihao.spiderword.watchkitapp", category: "WatchSpeech")
    private var english: WatchEnglishSpeech?
    private lazy var loadEnglish = Task { @MainActor [weak self] in
        let english = await WatchEnglishSpeech.load()
        english.synthesizer.delegate = self
        self?.english = english
    }
    private var preparation: Task<Void, Never>?
    private var voiceIsWarm = false
    private var work: Task<Void, Never>?
    private var utterance: AVSpeechUtterance?
    private var sequence = 0
    private var text = ""
    private var rate = 1.0
    private var volume: Float = 1

    override init() {
        super.init()
        NotificationCenter.default.addObserver(self, selector: #selector(interrupted),
                                               name: AVAudioSession.interruptionNotification, object: nil)
    }

    @objc private nonisolated func interrupted(_ note: Notification) {
        guard let type = note.userInfo?[AVAudioSessionInterruptionTypeKey] as? UInt,
              type == AVAudioSession.InterruptionType.began.rawValue else { return }
        Task { @MainActor [weak self] in self?.stop() }
    }

    func prepareExampleSpeech() {
        guard !voiceIsWarm, preparation == nil, utterance == nil else { return }
        preparation = Task { [weak self] in
            guard let self else { return }
            await loadEnglish.value
            guard !Task.isCancelled else { return }
            if let voice = english?.voice {
                let rendered = await WatchEnglishSpeech.warm(voice)
                guard !Task.isCancelled else { return }
                voiceIsWarm = rendered
            }
            preparation = nil
        }
    }

    func suspendExampleSpeechPreparation() {
        preparation?.cancel()
        preparation = nil
        voiceIsWarm = false
    }

    func playWord(_ node: WatchNode, rate: Double, volume: Float) {
        guard let id = begin(.word(node.id), text: node.word, rate: rate, volume: volume) else { return }
        work = Task { [weak self, output] in
            guard let self else { return }
            do {
                try await output.play(headwordID: node.headwordID, rate: rate, volume: volume, sequence: id, delegate: self)
                guard self.sequence == id, !Task.isCancelled else { return }
                self.log.info("Word AAC started, ID \(node.headwordID)")
                if self.rate != rate { await output.setRate(self.rate, sequence: id) }
            } catch {
                guard self.sequence == id, !Task.isCancelled else { return }
                self.log.error("Word AAC unavailable, ID \(node.headwordID): \(error.localizedDescription, privacy: .public)")
                self.startSystemSpeech()
            }
        }
    }

    func playExample(_ example: WatchExample, rate: Double, volume: Float) {
        guard begin(.example(example.id), text: example.text, rate: rate, volume: volume) != nil else { return }
        startSystemSpeech()
    }

    func setRate(_ rate: Double) {
        self.rate = rate
        guard active != nil else { return }
        if utterance != nil {
            stopUtterance()
            startSystemSpeech()
        } else {
            let id = sequence
            Task { [output] in await output.setRate(rate, sequence: id) }
        }
    }

    func stop() {
        guard active != nil else { return }
        sequence += 1
        work?.cancel()
        work = nil
        stopUtterance()
        active = nil
        let id = sequence
        Task { [output] in await output.stop(through: id) }
    }

    private func begin(_ item: WatchSpeechItem, text: String, rate: Double, volume: Float) -> Int? {
        guard volume > 0 else {
            stop()
            return nil
        }
        work?.cancel()
        stopUtterance()
        sequence += 1
        active = item
        self.text = text
        self.rate = rate
        self.volume = volume
        return sequence
    }

    private func startSystemSpeech() {
        preparation?.cancel()
        preparation = nil
        let id = sequence
        work = Task { [weak self] in
            guard let self else { return }
            do {
                try await output.preparePlayback(sequence: id)
            } catch {
                guard !Task.isCancelled, sequence == id else { return }
                log.error("Speech playback session unavailable: \(error.localizedDescription, privacy: .public)")
                stop()
                return
            }
            await loadEnglish.value
            guard !Task.isCancelled, sequence == id, let english else { return }
            let utterance = AVSpeechUtterance(string: text)
            utterance.voice = english.voice
            utterance.volume = volume
            utterance.rate = min(AVSpeechUtteranceMaximumSpeechRate,
                                 max(AVSpeechUtteranceMinimumSpeechRate, AVSpeechUtteranceDefaultSpeechRate * Float(rate)))
            self.utterance = utterance
            english.synthesizer.speak(utterance)
            log.info("English system speech requested")
        }
    }

    private func stopUtterance() {
        guard utterance != nil else { return }
        utterance = nil
        english?.synthesizer.stopSpeaking(at: .immediate)
    }

    private nonisolated func finishClip(_ id: ObjectIdentifier, success: Bool) {
        Task { @MainActor [weak self] in
            guard let self, let sequence = await self.output.complete(id), self.sequence == sequence else { return }
            if success {
                self.active = nil
                self.work = nil
            } else {
                self.startSystemSpeech()
            }
        }
    }

    nonisolated func audioPlayerDidFinishPlaying(_ player: AVAudioPlayer, successfully flag: Bool) {
        finishClip(ObjectIdentifier(player), success: flag)
    }

    nonisolated func audioPlayerDecodeErrorDidOccur(_ player: AVAudioPlayer, error: (any Error)?) {
        finishClip(ObjectIdentifier(player), success: false)
    }

    private nonisolated func finishUtterance(_ id: ObjectIdentifier, completed: Bool) {
        Task { @MainActor [weak self] in
            guard let self, let utterance = self.utterance, ObjectIdentifier(utterance) == id else { return }
            if completed { self.voiceIsWarm = true }
            self.utterance = nil
            self.active = nil
            self.work = nil
            await self.output.stop(through: self.sequence)
        }
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        finishUtterance(ObjectIdentifier(utterance), completed: true)
    }

    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didCancel utterance: AVSpeechUtterance) {
        finishUtterance(ObjectIdentifier(utterance), completed: false)
    }
}
