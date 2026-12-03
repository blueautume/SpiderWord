import Foundation

enum WordDirection: String, Codable, CaseIterable, Sendable {
    case incoming = "in"
    case outgoing = "out"

    var label: String {
        switch self {
        case .incoming: "来路"
        case .outgoing: "去路"
        }
    }
}

enum WordPartOfSpeech: String, Decodable, CaseIterable, Hashable, Sendable {
    case noun, verb, adjective

    var label: String {
        switch self {
        case .noun: "名词"
        case .verb: "动词"
        case .adjective: "形容词"
        }
    }
}

enum WordEdgeSource: String, Decodable, Hashable, Sendable {
    case observed, estimated, related

    var label: String {
        switch self {
        case .observed: "模型采样"
        case .estimated: "模型补全"
        case .related: "间接联想"
        }
    }
}

struct WordEdge: Decodable, Hashable, Sendable {
    let targetID: Int
    let source: WordEdgeSource

    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        targetID = try row.decode(Int.self)
        source = try row.decode(WordEdgeSource.self)
    }
}

struct WordHeadword: Identifiable, Hashable, Sendable {
    let id: Int
    let word: String
    let band: Int
    let gloss: String
    let ipa: String
}

struct WordNode: Identifiable, Hashable, Sendable {
    let hasPartGloss: Bool
    let id: Int
    let baseID: Int
    let word: String
    let partOfSpeech: WordPartOfSpeech
    let band: Int
    let gloss: String
    let ipa: String
}

struct WordExample: Decodable, Hashable, Sendable {
    let text: String
    let translation: String?
    let translationNote: String?
    let context: String?
    let source: String?
    let credit: String?
    let translationSource: String?
}

struct WordPronunciation: Decodable, Hashable, Sendable {
    let ipa: String
    let label: String?
    let approx: String?
    let note: String?
    let source: String?
    let credit: String?
}

struct WordDetails: Decodable, Sendable {
    let examples: [WordExample]
    let family: [String]
    let origin: [WordExample]
    let pronunciation: [WordPronunciation]

    fileprivate static let empty = WordDetails(examples: [], family: [], origin: [], pronunciation: [])

    private enum CodingKeys: String, CodingKey {
        case examples, family, origin, pronunciation
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        examples = try fields.decodeIfPresent([WordExample].self, forKey: .examples) ?? []
        family = try fields.decodeIfPresent([String].self, forKey: .family) ?? []
        origin = try fields.decodeIfPresent([WordExample].self, forKey: .origin) ?? []
        pronunciation = try fields.decodeIfPresent([WordPronunciation].self, forKey: .pronunciation) ?? []
    }

    private init(examples: [WordExample], family: [String], origin: [WordExample], pronunciation: [WordPronunciation]) {
        self.examples = examples
        self.family = family
        self.origin = origin
        self.pronunciation = pronunciation
    }

    fileprivate func fillingPronunciation(from ipa: String) -> WordDetails {
        guard pronunciation.isEmpty, !ipa.isEmpty else { return self }
        return WordDetails(
            examples: examples, family: family, origin: origin,
            pronunciation: [WordPronunciation(ipa: ipa, label: nil, approx: nil, note: nil, source: nil, credit: nil)]
        )
    }
}

struct WordFamilyShape: Decodable, Hashable, Sendable {
    let base: String
    let kind: String
}

struct WordFamilyEntry: Decodable, Hashable, Sendable {
    let gloss: String?
    let pos: String?
    let ipa: String?
    let definition: String?
    let shape: [WordFamilyShape]

    private enum CodingKeys: String, CodingKey {
        case gloss, pos, ipa, definition, shape
    }

    init(from decoder: Decoder) throws {
        let fields = try decoder.container(keyedBy: CodingKeys.self)
        gloss = try fields.decodeIfPresent(String.self, forKey: .gloss)
        pos = try fields.decodeIfPresent(String.self, forKey: .pos)
        ipa = try fields.decodeIfPresent(String.self, forKey: .ipa)
        definition = try fields.decodeIfPresent(String.self, forKey: .definition)
        shape = try fields.decodeIfPresent([WordFamilyShape].self, forKey: .shape) ?? []
    }

    fileprivate init(entry: WordFamilyEntry?, fallback: WordHeadword?) {
        gloss = entry?.gloss ?? fallback?.gloss
        pos = entry?.pos
        ipa = entry?.ipa ?? fallback?.ipa
        definition = entry?.definition
        shape = entry?.shape ?? []
    }
}

struct WordLibrary: Sendable {
    let nodes: [WordNode]
    let credits: String

    private let headwords: [WordHeadword]
    private let headwordIDsBySpelling: [String: Int]
    private let nodeIDsByHeadword: [[Int]]
    private let searchableHeadwordIDs: [Int]
    private let incoming: [[WordEdge?]]
    private let outgoing: [[WordEdge?]]
    private let detailsByHeadword: [WordDetails]
    private let familyBySpelling: [String: WordFamilyEntry]

    private enum LoadError: LocalizedError {
        case invalidData

        var errorDescription: String? { "词库数据不完整。" }
    }

    static func load(bundle: Bundle = .main) throws -> WordLibrary {
        guard let directory = bundle.resourceURL?.appendingPathComponent("WordData", isDirectory: true) else {
            throw LoadError.invalidData
        }
        return try load(from: directory)
    }

    static func load(from directory: URL) throws -> WordLibrary {
        let decoder = JSONDecoder()
        func read<T: Decodable>(_ type: T.Type, _ name: String) throws -> T {
            let path = directory.appendingPathComponent(name).appendingPathExtension("json")
            return try decoder.decode(type, from: Data(contentsOf: path, options: .mappedIfSafe))
        }

        let base = try read(HeadwordData.self, "graph")
        let graph = try read(AssociationData.self, "pos-graph")
        let lexicon = try read([[String]].self, "lexicon")
        let glosses = try read([[String: String]?].self, "pos-glosses")
        let details = try read([WordDetails].self, "details-data")
        let family = try read([String: WordFamilyEntry].self, "family-details")
        let credits = try String(contentsOf: directory.appendingPathComponent("Credits.txt"), encoding: .utf8)

        guard lexicon.count == base.words.count, glosses.count == base.words.count,
              details.count == base.words.count, lexicon.allSatisfy({ $0.count == 2 }),
              !graph.words.isEmpty, graph.words.allSatisfy({ base.words.indices.contains($0.baseID) }),
              validEdges(graph.incoming, nodeCount: graph.words.count),
              validEdges(graph.outgoing, nodeCount: graph.words.count) else {
            throw LoadError.invalidData
        }

        let headwords = base.words.indices.map { id in
            WordHeadword(id: id, word: base.words[id].word, band: base.words[id].band, gloss: lexicon[id][0], ipa: lexicon[id][1])
        }
        var spellingIndex: [String: Int] = [:]
        for entry in headwords {
            spellingIndex[entry.word.lowercased()] = entry.id
        }

        var nodeIDsByHeadword = Array(repeating: [Int](), count: headwords.count)
        let nodes = graph.words.enumerated().map { id, record in
            let headword = headwords[record.baseID]
            let gloss = glosses[headword.id]?[record.partOfSpeech.rawValue]
            nodeIDsByHeadword[headword.id].append(id)
            return WordNode(
                hasPartGloss: !(gloss ?? "").isEmpty, id: id, baseID: headword.id, word: headword.word, partOfSpeech: record.partOfSpeech,
                band: headword.band, gloss: gloss.flatMap { $0.isEmpty ? nil : $0 } ?? headword.gloss, ipa: headword.ipa
            )
        }
        let eligible = nodeIDsByHeadword.indices.filter { !nodeIDsByHeadword[$0].isEmpty }
        return WordLibrary(
            nodes: nodes, credits: credits, headwords: headwords, headwordIDsBySpelling: spellingIndex,
            nodeIDsByHeadword: nodeIDsByHeadword, searchableHeadwordIDs: eligible,
            incoming: graph.incoming, outgoing: graph.outgoing,
            detailsByHeadword: headwords.map { details[$0.id].fillingPronunciation(from: $0.ipa) },
            familyBySpelling: family
        )
    }

    func node(_ id: Int) -> WordNode? {
        nodes.indices.contains(id) ? nodes[id] : nil
    }

    func headword(_ id: Int) -> WordHeadword? {
        headwords.indices.contains(id) ? headwords[id] : nil
    }

    func firstNode(forBaseID id: Int) -> WordNode? {
        guard nodeIDsByHeadword.indices.contains(id) else { return nil }
        return nodeIDsByHeadword[id].first.flatMap(node)
    }

    func edges(from id: Int, direction: WordDirection) -> [WordEdge?] {
        guard nodes.indices.contains(id) else { return [] }
        return direction == .incoming ? incoming[id] : outgoing[id]
    }

    func details(for id: Int) -> WordDetails {
        guard let node = node(id) else { return .empty }
        return details(forBaseID: node.baseID)
    }

    func details(forBaseID baseID: Int) -> WordDetails {
        detailsByHeadword.indices.contains(baseID) ? detailsByHeadword[baseID] : .empty
    }

    func familyEntry(_ word: String) -> WordFamilyEntry? {
        let spelling = word.lowercased()
        let data = familyBySpelling[spelling]
        let fallback = headwordIDsBySpelling[spelling].flatMap(headword)
        guard data != nil || fallback != nil else { return nil }
        return WordFamilyEntry(entry: data, fallback: fallback)
    }

    func randomNode(excluding id: Int? = nil) -> WordNode {
        let count = searchableHeadwordIDs.count
        let selectedIndex: Int
        if count > 1, let excluded = id.flatMap(node)?.baseID,
           let excludedIndex = searchableHeadwordIDs.firstIndex(of: excluded) {
            let availableIndex = Int.random(in: 0..<(count - 1))
            selectedIndex = availableIndex >= excludedIndex ? availableIndex + 1 : availableIndex
        } else {
            selectedIndex = Int.random(in: 0..<count)
        }
        let group = nodeIDsByHeadword[searchableHeadwordIDs[selectedIndex]]
        return nodes[group[Int.random(in: 0..<group.count)]]
    }

    func search(_ query: String, limit: Int = 8) -> [WordNode] {
        let spelling = query.trimmingCharacters(in: .whitespacesAndNewlines).lowercased()
        guard !spelling.isEmpty, limit > 0 else { return [] }
        let exactID = headwordIDsBySpelling[spelling]
        let exact = exactID.map { nodeIDsByHeadword[$0] } ?? []
        var prefixes: [Int] = []
        var substrings: [Int] = []
        for id in searchableHeadwordIDs {
            guard exact.count + prefixes.count < limit else { break }
            guard exactID != id else { continue }
            let candidate = headwords[id].word
            if candidate.hasPrefix(spelling) {
                prefixes.append(contentsOf: nodeIDsByHeadword[id])
            } else if substrings.count < limit, candidate.contains(spelling) {
                substrings.append(contentsOf: nodeIDsByHeadword[id])
            }
        }
        return (exact + prefixes + substrings).prefix(limit).map { nodes[$0] }
    }

    private static func validEdges(_ rows: [[WordEdge?]], nodeCount: Int) -> Bool {
        rows.count == nodeCount && rows.allSatisfy { row in
            row.count == 8 && row.allSatisfy { edge in
                edge.map { (0..<nodeCount).contains($0.targetID) } ?? true
            }
        }
    }
}

private struct HeadwordData: Decodable {
    struct Word: Decodable {
        let word: String
        let band: Int

        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            word = try row.decode(String.self)
            band = try row.decode(Int.self)
        }
    }

    let words: [Word]
}

private struct AssociationData: Decodable {
    struct Node: Decodable {
        let baseID: Int
        let partOfSpeech: WordPartOfSpeech

        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            baseID = try row.decode(Int.self)
            partOfSpeech = try row.decode(WordPartOfSpeech.self)
        }
    }

    let words: [Node]
    let incoming: [[WordEdge?]]
    let outgoing: [[WordEdge?]]

    private enum CodingKeys: String, CodingKey {
        case words
        case incoming = "in"
        case outgoing = "out"
    }
}
