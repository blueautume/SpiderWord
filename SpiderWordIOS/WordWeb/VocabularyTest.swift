import Foundation

struct VocabularyBand: Codable, Hashable, Sendable {
    let band: Int
    let known: Int
    let total: Int
}

struct VocabularyRecord: Codable, Identifiable, Hashable, Sendable {
    struct Round: Codable, Hashable, Sendable {
        let words: [String]
        let knownIndices: [Int]

        fileprivate init(_ items: [WordHeadword], knownIDs: Set<Int>) {
            words = items.map(\.word)
            knownIndices = items.indices.filter { knownIDs.contains(items[$0].id) }
        }
    }

    let id: UUID
    let date: Date
    let known: Int
    let total: Int
    let bands: [VocabularyBand]
    let rounds: [Round]
}

struct VocabularyTest: Sendable {
    enum Phase: Sendable { case first, second, result }

    private static let samplePerBand = 7
    private static let secondRoundSize = 98

    private struct Pool: Sendable {
        let band: Int
        let words: [WordHeadword]

        // Draw both rounds from the same shuffle so they never share a word.
        var first: ArraySlice<WordHeadword> { words.prefix(VocabularyTest.samplePerBand) }
        var remaining: ArraySlice<WordHeadword> { words.dropFirst(first.count) }
    }

    private let pools: [Pool]
    private var firstKnownIDs = Set<Int>()
    private(set) var phase = Phase.first
    private(set) var words: [WordHeadword]
    private(set) var knownIDs = Set<Int>()
    private(set) var result: VocabularyRecord?
    private(set) var reviewWords: [WordHeadword] = []
    private(set) var reviewKnownCount = 0

    init(headwords: [WordHeadword]) {
        pools = Dictionary(grouping: headwords, by: \.band)
            .sorted { $0.key < $1.key }
            .map { Pool(band: $0.key, words: $0.value.shuffled()) }
        words = pools.flatMap(\.first)
    }

    mutating func setKnown(_ known: Bool, at index: Int) {
        guard phase != .result, words.indices.contains(index) else { return }
        let id = words[index].id
        if known { knownIDs.insert(id) }
        else { knownIDs.remove(id) }
    }

    mutating func advance() {
        switch phase {
        case .first:
            firstKnownIDs = knownIDs
            words = secondRound()
            knownIDs.removeAll()
            phase = .second
        case .second:
            let first = pools.flatMap(\.first)
            let all = first + words
            let known = firstKnownIDs.union(knownIDs)
            reviewWords = all.filter { known.contains($0.id) } + all.filter { !known.contains($0.id) }
            reviewKnownCount = known.count
            let bands = estimate(known: known)
            result = VocabularyRecord(
                id: UUID(), date: Date(),
                known: bands.reduce(0) { $0 + $1.known }, total: bands.reduce(0) { $0 + $1.total },
                bands: bands, rounds: [
                    .init(first, knownIDs: firstKnownIDs),
                    .init(words, knownIDs: knownIDs)
                ]
            )
            phase = .result
        case .result:
            break
        }
    }

    private func transitionBand() -> Double {
        // Find the bands closest to 50% recognition. When tied, take the last
        // majority-known band and the first majority-unknown band, as on the web.
        let balances = pools.map { pool in
            let count = pool.first.count(where: { firstKnownIDs.contains($0.id) })
            return Double(2 * count - pool.first.count) / Double(pool.first.count)
        }
        guard let distance = balances.map(abs).min() else { return 0 }
        let lower = balances.lastIndex(of: distance)
        let upper = balances.firstIndex(of: -distance)
        let targets = [lower, upper].compactMap { $0 }.map { Double(pools[$0].band) }
        return targets.reduce(0, +) / Double(targets.count)
    }

    private func secondRound() -> [WordHeadword] {
        let target = transitionBand()
        let weights = pools.map { max(0, 3 - abs(Double($0.band) - target)) }
        let minimums = pools.map { min(Self.samplePerBand, $0.remaining.count) }
        var counts = minimums
        // Guarantee coverage of each band, then favor the transition region.
        func priority(_ index: Int) -> Double {
            weights[index] / Double(1 + counts[index] - minimums[index])
        }
        let extras = Self.secondRoundSize - minimums.reduce(0, +)
        for _ in 0..<max(0, extras) {
            let available = pools.indices.filter { counts[$0] < pools[$0].remaining.count }
            guard let next = available.max(by: { priority($0) < priority($1) }) else { break }
            counts[next] += 1
        }
        return pools.indices.flatMap { pools[$0].remaining.prefix(counts[$0]) }
    }

    private func estimate(known: Set<Int>) -> [VocabularyBand] {
        let second = Dictionary(grouping: words, by: \.band)
        return pools.map { pool in
            // Round one guides sampling. It only contributes to a score if
            // that band had no words left for the independent second sample.
            let sample = second[pool.band] ?? Array(pool.first)
            let count = sample.count(where: { known.contains($0.id) })
            let estimate = Double(pool.words.count * count) / Double(sample.count)
            return VocabularyBand(band: pool.band, known: Int(estimate.rounded()), total: pool.words.count)
        }
    }
}

enum VocabularyHistory {
    private static let keyPrefix = "wordnet-vocabulary-test:"

    static func save(_ record: VocabularyRecord, to defaults: UserDefaults) -> Bool {
        // Separate keys let multiple windows complete tests independently.
        let key = keyPrefix + record.id.uuidString
        guard let data = try? JSONEncoder().encode(record) else { return false }
        defaults.set(data, forKey: key)
        return defaults.data(forKey: key) == data
    }

    static func load(from defaults: UserDefaults) -> [VocabularyRecord] {
        let decoder = JSONDecoder()
        return defaults.dictionaryRepresentation().compactMap { key, value -> VocabularyRecord? in
            guard key.hasPrefix(keyPrefix), let data = value as? Data,
                  let record = try? decoder.decode(VocabularyRecord.self, from: data),
                  key == keyPrefix + record.id.uuidString,
                  record.total > 0, (0...record.total).contains(record.known) else { return nil }
            return record
        }.sorted { $0.date < $1.date }
    }
}
