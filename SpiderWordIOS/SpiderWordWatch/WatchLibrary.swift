import Foundation

enum WatchDirection: String, CaseIterable, Sendable {
    case incoming = "in"
    case outgoing = "out"

    var label: String {
        switch self {
        case .incoming: "来路"
        case .outgoing: "去路"
        }
    }
}

enum WatchPart: Int, CaseIterable, Decodable, Sendable {
    case noun, verb, adjective

    var label: String {
        switch self {
        case .noun: "名词"
        case .verb: "动词"
        case .adjective: "形容词"
        }
    }
}

struct WatchNode: Identifiable, Equatable, Sendable {
    let id: Int
    let headwordID: Int
    let word: String
    let gloss: String
    let part: WatchPart
}

struct WatchExample: Decodable, Identifiable, Sendable {
    let id: Int
    let text: String
    let translation: String
    let source: String?
    let credit: String?
    private let inflections: [String]

    init(from decoder: Decoder) throws {
        var row = try decoder.unkeyedContainer()
        id = try row.decode(Int.self)
        text = try row.decode(String.self)
        translation = try row.decode(String.self)
        source = try row.decode(String?.self)
        credit = try row.decode(String?.self)
        inflections = row.isAtEnd ? [] : try row.decode([String].self)
    }

    func matchingRanges(for headword: String) -> [Range<String.Index>] {
        let key = headword.lowercased()
        return text.ranges(of: #/\w+/#).filter { range in
            let token = text[range].lowercased()
            return token == key || inflections.contains(token)
        }
    }
}

struct WatchLibrary: Sendable {
    private struct NodeRow: Decodable, Sendable {
        let headwordID: Int
        let part: WatchPart
        let gloss: String
        let incoming: [Int?]
        let outgoing: [Int?]

        init(from decoder: Decoder) throws {
            var row = try decoder.unkeyedContainer()
            headwordID = try row.decode(Int.self)
            part = try row.decode(WatchPart.self)
            gloss = try row.decode(String.self)
            incoming = try row.decode([Int?].self)
            outgoing = try row.decode([Int?].self)
        }
    }

    private struct Archive: Decodable, Sendable {
        let version: Int
        let headwords: [String]
        let nodes: [NodeRow]
        let examples: [[WatchExample]]
        let start: Int
    }

    private let archive: Archive

    private enum Failure: LocalizedError {
        case invalidLibrary

        var errorDescription: String? { "词图数据不完整。" }
    }

    static func load() throws -> WatchLibrary {
        guard let url = Bundle.main.url(forResource: "WatchLibrary", withExtension: "zlib") else {
            throw Failure.invalidLibrary
        }
        return try load(from: url)
    }

    static func load(from url: URL) throws -> WatchLibrary {
        let compressed = try Data(contentsOf: url, options: .mappedIfSafe) as NSData
        let archive = try JSONDecoder().decode(Archive.self, from: compressed.decompressed(using: .zlib) as Data)
        guard archive.version == 1,
              archive.nodes.indices.contains(archive.start),
              archive.headwords.count == archive.examples.count,
              archive.nodes.allSatisfy({ archive.headwords.indices.contains($0.headwordID) }) else {
            throw Failure.invalidLibrary
        }
        return WatchLibrary(archive: archive)
    }

    var start: WatchNode { node(at: archive.start) }

    func node(_ id: Int) -> WatchNode? {
        archive.nodes.indices.contains(id) ? node(at: id) : nil
    }

    func neighbors(from id: Int, direction: WatchDirection) -> [WatchNode?] {
        guard archive.nodes.indices.contains(id) else { return [nil, nil, nil] }
        let row = archive.nodes[id]
        let ids = direction == .incoming ? row.incoming : row.outgoing
        return WatchPart.allCases.map { part in
            guard ids.indices.contains(part.rawValue), let id = ids[part.rawValue],
                  let candidate = node(id), candidate.part == part else { return nil }
            return candidate
        }
    }

    func examples(for node: WatchNode) -> [WatchExample] {
        archive.examples[node.headwordID]
    }

    private func node(at id: Int) -> WatchNode {
        let row = archive.nodes[id]
        return WatchNode(id: id, headwordID: row.headwordID, word: archive.headwords[row.headwordID],
                         gloss: row.gloss, part: row.part)
    }
}
