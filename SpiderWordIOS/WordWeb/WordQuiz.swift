import Combine
import Foundation

final class WordQuiz: ObservableObject {
    static let questionCount = 6
    static let choiceCount = 8
    static let passingScore = 5

    struct Question {
        let baseID: Int
        let before: String
        let answer: String
        let after: String
        let translation: String
        let translationNote: String?

        var sentence: String { before + answer + after }
    }

    struct Choice: Identifiable {
        let baseID: Int
        let word: String
        let gloss: String

        var id: String { word }
    }

    enum Selection: Hashable {
        case question(Int), choice(Int)
    }

    let questions: [Question]
    let choices: [Choice]
    @Published private(set) var answers: [String?]
    @Published private(set) var selectedQuestion = 0
    @Published private(set) var selectedChoice = 0
    @Published private(set) var reviewingChoices = false
    @Published private(set) var score: Int?
    @Published private(set) var notice: String?

    var questionIDs: [Int] { questions.map(\.baseID) }
    var filledCount: Int { answers.compactMap { $0 }.count }
    var isSubmitted: Bool { score != nil }
    var passed: Bool { (score ?? 0) >= Self.passingScore }
    var canClear: Bool { !isSubmitted && answers[selectedQuestion] != nil }
    var selection: Selection { reviewingChoices ? .choice(selectedChoice) : .question(selectedQuestion) }
    var selectedReviewBaseID: Int? {
        guard isSubmitted else { return nil }
        return reviewingChoices ? choices[selectedChoice].baseID : questions[selectedQuestion].baseID
    }
    var speechText: String? {
        guard isSubmitted else { return nil }
        return reviewingChoices ? choices[selectedChoice].word : questions[selectedQuestion].sentence
    }

    private init(questions: [Question], choices: [Choice]) {
        self.questions = questions
        self.choices = choices
        self.answers = Array(repeating: nil, count: questions.count)
    }

    func selectQuestion(_ index: Int) {
        guard questions.indices.contains(index) else { return }
        if reviewingChoices { reviewingChoices = false }
        if index != selectedQuestion { selectedQuestion = index }
    }

    func moveQuestion(_ offset: Int) {
        selectQuestion(min(max(0, selectedQuestion + offset), questions.count - 1))
    }

    func moveChoice(dx: Int, dy: Int, columns: Int) {
        guard !isSubmitted || reviewingChoices, columns > 0 else { return }
        let row = min(max(0, selectedChoice / columns + dy), (choices.count - 1) / columns)
        let column = min(max(0, selectedChoice % columns + dx), columns - 1)
        let next = min(row * columns + column, choices.count - 1)
        if next != selectedChoice { selectedChoice = next }
    }

    func reviewChoice(_ index: Int) {
        guard isSubmitted, choices.indices.contains(index) else { return }
        if !reviewingChoices { reviewingChoices = true }
        if selectedChoice != index { selectedChoice = index }
    }

    func moveReview(dx: Int, dy: Int, columns: Int) {
        guard isSubmitted, columns > 0 else { return }
        if reviewingChoices {
            if dy < 0 && selectedChoice < columns { selectQuestion(questions.count - 1) }
            else { moveChoice(dx: dx, dy: dy, columns: columns) }
        } else if dy > 0 && selectedQuestion == questions.count - 1 {
            reviewChoice(selectedChoice % columns)
        } else if dy != 0 {
            moveQuestion(dy)
        }
    }

    func fillChoice(_ index: Int) {
        guard !isSubmitted, choices.indices.contains(index) else { return }
        selectedChoice = index
        confirmChoice()
    }

    func confirmChoice() {
        guard !isSubmitted else { return }
        let word = choices[selectedChoice].word
        let previous = answers.firstIndex(of: word)
        guard previous != selectedQuestion else { return }

        var updated = answers
        if let previous { updated[previous] = nil }
        updated[selectedQuestion] = word
        answers = updated
        notice = previous.map { "已将此词从第 \($0 + 1) 句移到第 \(selectedQuestion + 1) 句。" }
        if let next = answers.indices.first(where: { $0 > selectedQuestion && answers[$0] == nil })
            ?? answers.firstIndex(of: nil) {
            selectQuestion(next)
        }
    }

    func clearAnswer() {
        guard canClear else { return }
        answers[selectedQuestion] = nil
        notice = nil
    }

    func submit() {
        guard !isSubmitted else { return }
        score = questions.indices.count(where: { answers[$0] == questions[$0].answer })
        selectedQuestion = 0
        selectedChoice = 0
        notice = nil
    }

    func gloss(for word: String) -> String? {
        choices.first(where: { $0.word == word })?.gloss
    }
}

extension WordQuiz {
    private struct Entry {
        let baseID: Int
        let word: String
        let key: String
        let gloss: String
    }

    private struct Option {
        let question: Question
        let sentenceKey: String
        let priority: Int
        let contextLength: Int
    }

    private static let wordToken = try! NSRegularExpression(pattern: #"[\p{L}\p{M}\p{N}]+(?:['’‐‑-][\p{L}\p{M}\p{N}]+)*"#)
    private static let joiners = CharacterSet(charactersIn: "'’‐‑-")
    private static let inflectionKinds: Set<String> = ["过去式", "过去分词", "现在分词", "复数", "第三人称单数", "比较级", "最高级"]

    static func make(library: WordLibrary, baseIDs: [Int], previousIDs: [Int] = []) -> WordQuiz? {
        var entryKeys = Set<String>()
        let entries: [Entry] = baseIDs.compactMap { id in
            guard let headword = library.headword(id) else { return nil }
            let word = headword.word.trimmingCharacters(in: .whitespacesAndNewlines)
            let key = wordKey(word)
            guard !key.isEmpty, entryKeys.insert(key).inserted else { return nil }
            return Entry(baseID: id, word: word, key: key, gloss: headword.gloss)
        }
        guard entries.count >= choiceCount else { return nil }

        func inflectionBases(_ form: String) -> [String] {
            (library.familyEntry(form)?.shape ?? []).compactMap { shape in
                shape.kind.split(separator: "／").contains { inflectionKinds.contains(String($0)) }
                    ? shape.base : nil
            }
        }

        let previouslyAsked = Set(previousIDs)
        let shuffled = entries.shuffled()
        let questionOrder = shuffled.filter { !previouslyAsked.contains($0.baseID) }
            + shuffled.filter { previouslyAsked.contains($0.baseID) }
        var questions: [Question] = []
        var answers: [Choice] = []
        var targetKeys = Set<String>()
        var answerKeys = Set<String>()
        var usedSentences = Set<String>()

        for entry in questionOrder {
            let options = library.details(forBaseID: entry.baseID).examples.compactMap { example in
                option(for: entry, example: example, entryKeys: entryKeys, inflectionBases: inflectionBases)
            }.filter { !usedSentences.contains($0.sentenceKey) && !answerKeys.contains(wordKey($0.question.answer)) }

            let picked = options.shuffled().min { left, right in
                left.priority != right.priority ? left.priority < right.priority : left.contextLength > right.contextLength
            }
            guard let picked else { continue }
            questions.append(picked.question)
            answers.append(Choice(baseID: entry.baseID, word: picked.question.answer, gloss: entry.gloss))
            targetKeys.insert(entry.key)
            answerKeys.insert(wordKey(picked.question.answer))
            usedSentences.insert(picked.sentenceKey)
            if questions.count == questionCount { break }
        }
        guard questions.count == questionCount else { return nil }

        let targetBases = Set(targetKeys.flatMap(inflectionBases))
        let distractors = entries.shuffled().filter { entry in
            !targetKeys.contains(entry.key) && !answerKeys.contains(entry.key) && !targetBases.contains(entry.key)
                && !inflectionBases(entry.key).contains { targetKeys.contains($0) || targetBases.contains($0) }
        }.prefix(choiceCount - questionCount)
        guard distractors.count == choiceCount - questionCount else { return nil }

        if questions.map(\.baseID).elementsEqual(previousIDs.prefix(questionCount)) {
            questions.append(questions.removeFirst())
        }
        let choices = answers + distractors.map { Choice(baseID: $0.baseID, word: $0.word, gloss: $0.gloss) }
        return WordQuiz(questions: questions, choices: choices.shuffled())
    }

    private static func wordKey(_ word: String) -> String {
        word.precomposedStringWithCanonicalMapping.lowercased()
            .replacingOccurrences(of: "’", with: "'")
            .replacingOccurrences(of: "‐", with: "-")
            .replacingOccurrences(of: "‑", with: "-")
    }

    private static func option(
        for entry: Entry, example: WordExample, entryKeys: Set<String>, inflectionBases: (String) -> [String]
    ) -> Option? {
        guard let translation = example.translation,
              !translation.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return nil }
        let text = example.text as NSString
        var match: NSRange?

        for token in wordToken.matches(in: example.text, range: NSRange(location: 0, length: text.length)) {
            let form = wordKey(text.substring(with: token.range))
            let bases = inflectionBases(form)
            if form == entry.key || bases.contains(entry.key) {
                let ambiguous = form != entry.key && (entryKeys.contains(form)
                    || bases.contains { $0 != entry.key && entryKeys.contains($0) })
                guard match == nil, !ambiguous else { return nil }
                match = token.range
            } else if form.components(separatedBy: joiners).contains(where: { part in
                part == entry.key || inflectionBases(part).contains(entry.key)
            }) {
                return nil
            }
        }
        guard let match else { return nil }

        let answer = text.substring(with: match)
        let before = text.substring(to: match.location)
        let after = text.substring(from: NSMaxRange(match))
        let context = "\(before) \(after)"
        let priority = (wordKey(answer) == entry.key ? 0 : 2) + (answer == answer.lowercased() ? 0 : 1)
        return Option(
            question: Question(baseID: entry.baseID, before: before, answer: answer, after: after,
                               translation: translation, translationNote: example.translationNote),
            sentenceKey: wordKey(example.text).split(whereSeparator: \.isWhitespace).joined(separator: " "),
            priority: priority,
            contextLength: min(14, wordToken.numberOfMatches(in: context, range: NSRange(context.startIndex..., in: context)))
        )
    }
}
