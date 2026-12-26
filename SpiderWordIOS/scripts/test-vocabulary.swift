// From SpiderWordIOS:
// tmp=$(mktemp -d)
// SRCROOT="$PWD" TARGET_BUILD_DIR="$tmp" UNLOCALIZED_RESOURCES_FOLDER_PATH=. sh build-word-data.sh
// swiftc WordWeb/WordLibrary.swift WordWeb/VocabularyTest.swift scripts/test-vocabulary.swift -o "$tmp/test"
// "$tmp/test" "$tmp/WordData"

import Foundation

@main
enum VocabularyChecks {
    static func main() throws {
        let directory = URL(fileURLWithPath: CommandLine.arguments[1], isDirectory: true)
        let headwords = try WordLibrary.load(from: directory).headwords
        precondition(headwords.count == 7_000)

        // Reference allocations from SpiderWord web, including tied transition bands.
        let cases = [
            (0,  [32, 23, 15, 7, 7, 7, 7], 3489),
            (21, [10, 15, 21, 21, 15, 9, 7], 3485),
            (24, [7, 12, 18, 24, 18, 12, 7], 3500),
            (49, [7, 7, 7, 7, 15, 23, 32], 3511)
        ]
        for (recognized, counts, score) in cases {
            var test = VocabularyTest(headwords: headwords)
            let first = test.words
            precondition(test.phase == .first && first.count == 49)
            precondition(Set(first.map(\.id)).count == 49)
            precondition((1...7).allSatisfy { band in first.count(where: { $0.band == band }) == 7 })
            test.setKnown(true, at: 0)
            test.setKnown(false, at: 0)
            for index in 0..<recognized { test.setKnown(true, at: index) }
            precondition(test.knownIDs.count == recognized)
            test.advance()
            let second = test.words
            precondition(test.phase == .second && test.knownIDs.isEmpty && second.count == 98)
            precondition(Set((first + second).map(\.id)).count == 147)
            precondition((1...7).map { band in second.count(where: { $0.band == band }) } == counts)
            for index in second.indices where index.isMultiple(of: 2) { test.setKnown(true, at: index) }
            test.advance()
            guard test.phase == .result, let record = test.result else { fatalError("Missing result") }
            precondition(record.known == score && record.total == 7_000)
            precondition(record.bands.map(\.band) == Array(1...7))
            precondition(record.rounds.map(\.words) == [first.map(\.word), second.map(\.word)])
            precondition(record.rounds[0].knownIndices == Array(0..<recognized))
            precondition(record.rounds[1].knownIndices == second.indices.filter { $0.isMultiple(of: 2) })
            let known = first.prefix(recognized) + second.filter { test.knownIDs.contains($0.id) }
            let unknown = first.dropFirst(recognized) + second.filter { !test.knownIDs.contains($0.id) }
            precondition(test.reviewKnownCount == known.count && test.reviewWords == Array(known + unknown))
            test.advance()
            precondition(test.result == record)
        }

        var extremes = VocabularyTest(headwords: headwords)
        for index in extremes.words.indices { extremes.setKnown(true, at: index) }
        extremes.advance()
        var allKnown = extremes
        extremes.advance()
        precondition(extremes.result?.known == 0)
        for index in allKnown.words.indices { allKnown.setKnown(true, at: index) }
        allKnown.advance()
        precondition(allKnown.result?.known == 7_000)
        checkHistory(earlier: extremes.result!, later: allKnown.result!)

        var small = VocabularyTest(headwords: Array(headwords.prefix(3)))
        small.setKnown(true, at: 1)
        small.advance()
        precondition(small.words.isEmpty)
        small.advance()
        precondition(small.result?.known == 1 && small.result?.total == 3)
        print("Vocabulary sampling, scoring, review and history passed")
    }

    private static func checkHistory(earlier: VocabularyRecord, later: VocabularyRecord) {
        let suite = "com.lihao.spiderword.vocabulary-test.\(UUID())"
        let defaults = UserDefaults(suiteName: suite)!
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set("dark", forKey: "wordnet-theme")
        defaults.set(Data([255]), forKey: "wordnet-vocabulary-test:\(UUID())")
        precondition(VocabularyHistory.save(later, to: defaults))
        precondition(VocabularyHistory.save(earlier, to: defaults))
        precondition(VocabularyHistory.save(earlier, to: defaults))
        let restored = VocabularyHistory.load(from: UserDefaults(suiteName: suite)!)
        precondition(restored == [earlier, later])
        precondition(defaults.string(forKey: "wordnet-theme") == "dark")
    }
}
