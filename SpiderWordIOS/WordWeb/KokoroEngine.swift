import Foundation
import SQLite3

/// Synchronous, offline af_heart synthesis. The caller controls the playback rate.
final class KokoroEngine {
    static let sampleRate = 24_000

    private enum Failure: Error {
        case missingResources, invalidIndex, unknownText, invalidAudio
    }

    private let graph: KokoroInference
    private let voice: Data
    private let index: OpaquePointer

    convenience init(bundle: Bundle = .main) throws {
        guard let resources = bundle.resourceURL else { throw Failure.missingResources }
        try self.init(directory: resources.appendingPathComponent("KokoroResources", isDirectory: true))
    }

    init(directory: URL) throws {
        let voice = try Data(contentsOf: directory.appendingPathComponent("af_heart.f32"), options: .mappedIfSafe)
        guard voice.count == 510 * 256 * MemoryLayout<Float>.size else { throw Failure.missingResources }
        self.voice = voice
        graph = try KokoroInference(modelURL: directory.appendingPathComponent("kokoro-v1.0.int8.onnx"))

        var database: OpaquePointer?
        let flags = SQLITE_OPEN_READONLY | SQLITE_OPEN_FULLMUTEX
        guard sqlite3_open_v2(directory.appendingPathComponent("speech.sqlite3").path, &database, flags, nil) == SQLITE_OK,
              let database else {
            sqlite3_close(database)
            throw Failure.invalidIndex
        }
        var version: OpaquePointer?
        let prepared = sqlite3_prepare_v2(database, "PRAGMA user_version", -1, &version, nil)
        let supported = prepared == SQLITE_OK && sqlite3_step(version) == SQLITE_ROW && sqlite3_column_int(version, 0) == 1
        sqlite3_finalize(version)
        guard supported else {
            sqlite3_close(database)
            throw Failure.invalidIndex
        }
        index = database
    }

    deinit { sqlite3_close(index) }

    func synthesize(_ text: String, request: KokoroSynthesisRequest) throws -> [Float] {
        if request.isCancelled { throw CancellationError() }
        let text = text.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !text.isEmpty else { throw Failure.unknownText }

        let query = "SELECT tokens, pause_samples FROM segments WHERE text = ? ORDER BY ordinal"
        var statement: OpaquePointer?
        guard sqlite3_prepare_v2(index, query, -1, &statement, nil) == SQLITE_OK else { throw Failure.invalidIndex }
        defer { sqlite3_finalize(statement) }
        let transient = unsafeBitCast(-1, to: sqlite3_destructor_type.self)
        guard sqlite3_bind_text(statement, 1, text, Int32(exactly: text.utf8.count) ?? -1, transient) == SQLITE_OK else {
            throw Failure.invalidIndex
        }

        var samples: [Float] = []
        var result = sqlite3_step(statement)
        while result == SQLITE_ROW {
            if request.isCancelled { throw CancellationError() }
            let tokenCount = Int(sqlite3_column_bytes(statement, 0))
            let pause = sqlite3_column_int64(statement, 1)
            guard (1...510).contains(tokenCount), let bytes = sqlite3_column_blob(statement, 0),
                  (0...Int64(Self.sampleRate)).contains(pause) else { throw Failure.invalidIndex }
            let tokens = Data(bytes: bytes, count: tokenCount)
            let rowSize = 256 * MemoryLayout<Float>.size
            let style = voice.subdata(in: (tokenCount - 1) * rowSize ..< tokenCount * rowSize)
            let audio: Data
            do {
                audio = try graph.infer(tokens: tokens, style: style, request: request)
            } catch {
                if request.isCancelled { throw CancellationError() }
                throw error
            }
            if request.isCancelled { throw CancellationError() }
            try Self.appendTrimmed(audio, to: &samples)
            samples.append(contentsOf: repeatElement(0, count: Int(pause)))
            result = sqlite3_step(statement)
        }
        guard result == SQLITE_DONE else { throw Failure.invalidIndex }
        if request.isCancelled { throw CancellationError() }
        guard !samples.isEmpty else { throw Failure.unknownText }
        return samples
    }

    /// kokoro-onnx trims centered 2048-sample RMS frames in 512-sample hops at 60 dB
    /// below the loudest frame. Four adjacent energy blocks make one zero-padded frame.
    private static func appendTrimmed(_ audio: Data, to output: inout [Float]) throws {
        try audio.withUnsafeBytes { (bytes: UnsafeRawBufferPointer) in
            let pcm = bytes.bindMemory(to: Float.self)
            guard !pcm.isEmpty, bytes.count == pcm.count * MemoryLayout<Float>.size else { throw Failure.invalidAudio }
            let hop = 512
            let frames = 1 + pcm.count / hop
            var energy = [Double](repeating: 0, count: frames + 3)
            for offset in stride(from: 0, to: pcm.count, by: hop) {
                var sum = 0.0
                for value in pcm[offset ..< min(offset + hop, pcm.count)] {
                    let sample = Double(value)
                    sum += sample * sample
                }
                guard sum.isFinite else { throw Failure.invalidAudio }
                energy[2 + offset / hop] = sum
            }
            let power = (0 ..< frames).map { frame in
                max(1e-10, (energy[frame] + energy[frame + 1] + energy[frame + 2] + energy[frame + 3]) / 2048)
            }
            let threshold = (power.max() ?? 0) * 1e-6
            guard let first = power.firstIndex(where: { $0 > threshold }),
                  let last = power.lastIndex(where: { $0 > threshold }) else { throw Failure.invalidAudio }
            output.append(contentsOf: pcm[first * hop ..< min(pcm.count, (last + 1) * hop)])
        }
    }
}
