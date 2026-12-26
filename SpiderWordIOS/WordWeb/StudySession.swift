import Combine
import Foundation

enum StudyScreen {
    case graph, trail, quiz, vocabulary, vocabularyHistory
}

enum SpeechButton { case word, trail, quiz, vocabulary }

enum AdvanceInput { case keyboard, homeKey, gamepad, markKey, leftTrigger, menu }

enum WorkspaceTool: String, CaseIterable, Identifiable {
    case search = "找词", vocabulary = "词汇量测试", history = "历史趋势", exitTest = "退出测试"
    case theme = "切换主题"
    case credits = "数据署名", home = "首页"
    var id: Self { self }
}

enum WordControl {
    case move(Int, Int), choice(Int, Int)
    case confirm, back, toggleChinese, advance, speak, fill, clear
}

struct TrailStep: Codable, Hashable {
    let id: Int
    let breakBefore: Bool
}

private struct PreviousWord: Codable {
    let id: Int
    let incoming: Bool
}

// Keep the keys and node IDs written by the first iOS build.
private struct SavedRound: Codable {
    let id: Int
    let start: Int
    let mode: String
    let words: [Int]
    let trail: [TrailStep]?
    let studyReady: Bool?
    let history: [PreviousWord]?
}

@MainActor
final class StudySession: ObservableObject {
    let library: WordLibrary
    let controls = PassthroughSubject<WordControl, Never>()
    @Published private(set) var current: WordNode
    @Published private(set) var direction: WordDirection
    @Published private(set) var visited: [Int]
    @Published private(set) var trail: [TrailStep]
    @Published private(set) var ready: Bool
    @Published private(set) var screen = StudyScreen.graph
    @Published private(set) var quiz: WordQuiz?
    @Published private(set) var vocabulary: VocabularyTest?
    @Published private(set) var vocabularyHistory: [VocabularyRecord] = []
    @Published private(set) var vocabularySaveFailed = false
    @Published var vocabularySelection: Int?
    @Published var vocabularyShowsChinese = false
    @Published private(set) var menuHoldProgress = 0.0
    @Published var detail: DetailWord? {
        didSet {
            if detail != nil {
                detailSelection.resetEntry()
                selection = nil
            }
        }
    }
    @Published var detailSelection = WordDetailSelection()
    @Published private(set) var advanceHoldProgress = 0.0
    @Published private(set) var markHoldProgress = 0.0
    @Published private(set) var markedWords: Set<String>
    @Published private(set) var studyStatus: String?
    private var holdTask: Task<Void, Never>?
    private var holdInput: AdvanceInput?
    @Published var isSearching = false
    @Published var isShowingTools = false {
        didSet {
            cancelAdvanceHold()
            if isShowingTools { toolSelection = 0 }
        }
    }
    @Published var isShowingCredits = false
    @Published var toolSelection = 0
    @Published var trailSelection = 0
    @Published var trailShowsChinese = false
    @Published var trailScrollRow: Int?
    @Published var selection: Int?
    @Published var connected = false
    @Published private var playingButton: SpeechButton?
    @Published private var unavailableButton: SpeechButton?
    private var speechStatusTask: Task<Void, Never>?
    @Published var showChinese: Bool {
        didSet { defaults.set(String(showChinese), forKey: "wordnet-chinese") }
    }
    @Published var isDark: Bool {
        didSet { defaults.set(isDark ? "dark" : "light", forKey: "wordnet-theme") }
    }
    @Published private(set) var speechRate: Double

    private let defaults: UserDefaults
    private let speaker = OfflineSpeech()
    private var start: Int
    private var history: [PreviousWord]
    private static let roundKey = "wordnet-study-round"
    private static let marksKey = "wordnet-marked-words"
    static let batch = 24

    init(library: WordLibrary, defaults: UserDefaults = .standard) {
        self.library = library
        self.defaults = defaults
        markedWords = Set((defaults.stringArray(forKey: Self.marksKey) ?? []).map { $0.lowercased() })
        let stored = defaults.string(forKey: Self.roundKey).flatMap {
            try? JSONDecoder().decode(SavedRound.self, from: Data($0.utf8))
        }
        let saved = stored.flatMap { library.node($0.id) != nil && library.node($0.start) != nil ? $0 : nil }
        let node = saved.flatMap { library.node($0.id) } ?? library.randomNode()
        self.current = node
        self.start = saved?.start ?? node.id
        self.direction = saved?.mode == "in" ? .incoming : .outgoing
        var seen = Set<Int>()
        let restoredWords = Array((saved?.words ?? []).filter {
            library.headword($0) != nil && seen.insert($0).inserted
        }.suffix(Self.batch))
        self.visited = restoredWords
        let recorded = saved?.trail?.filter { library.node($0.id) != nil } ?? []
        if !recorded.isEmpty {
            self.trail = recorded
        } else if !restoredWords.isEmpty, let saved {
            var recovered = [saved.start] + restoredWords.compactMap { library.firstNode(forBaseID: $0)?.id }
            if recovered.last != node.id { recovered.append(node.id) }
            self.trail = recovered.enumerated().map { TrailStep(id: $0.element, breakBefore: $0.offset > 0) }
        } else {
            self.trail = [TrailStep(id: node.id, breakBefore: false)]
        }
        self.history = saved?.history?.filter { library.node($0.id) != nil } ?? []
        self.ready = restoredWords.count == Self.batch && saved?.studyReady != false
        self.isDark = defaults.string(forKey: "wordnet-theme") == "dark"
        self.showChinese = defaults.string(forKey: "wordnet-chinese") != "false"
        let storedRate = defaults.double(forKey: "wordnet-speech-rate")
        self.speechRate = (0.5...1).contains(storedRate) ? storedRate : 1
        speaker.onFinish = { [weak self] success in self?.speechFinished(success: success) }
    }

    var canGoBack: Bool { !ready && !history.isEmpty }
    var edges: [WordEdge?] { library.edges(from: current.id, direction: direction) }

    var graphTarget: WordNode {
        guard !ready, let selection, edges.indices.contains(selection),
              let edge = edges[selection], let node = library.node(edge.targetID) else { return current }
        return node
    }

    private var selectedMarkWord: String? {
        guard !isSearching, !isShowingTools, !isShowingCredits else { return nil }
        if let detail { return detail.word }
        switch screen {
        case .graph: return graphTarget.word
        case .trail: return trail.indices.contains(trailSelection) ? library.node(trail[trailSelection].id)?.word : nil
        case .quiz: return quiz?.selectedReviewBaseID.flatMap { library.headword($0)?.word }
        case .vocabulary: return vocabularyReviewWord?.word
        case .vocabularyHistory: return nil
        }
    }

    func isMarked(_ word: String) -> Bool { markedWords.contains(word.lowercased()) }

    func toggleSelectedMark() {
        if holdInput == .leftTrigger || holdInput == .markKey { cancelAdvanceHold() }
        guard let word = selectedMarkWord?.lowercased() else { return }
        if !markedWords.insert(word).inserted { markedWords.remove(word) }
        defaults.set(markedWords.sorted(), forKey: Self.marksKey)
    }

    func openQuizDetails(baseID: Int) {
        guard screen == .quiz, quiz?.isSubmitted == true else { return }
        let nodeID = trail.last(where: { library.node($0.id)?.baseID == baseID })?.id
            ?? library.firstNode(forBaseID: baseID)?.id
        detail = nodeID.flatMap(library.node).map(DetailWord.init)
    }

    var detailSpeechText: String {
        guard let node = detail else { return "" }
        return detailSelection.speechText(for: node, in: library)
    }

    var searchSuggestions: [WordNode] {
        guard current.id != start, let origin = library.node(start) else { return [current] }
        return [current, origin]
    }

    func goHome() {
        if vocabulary != nil {
            exitVocabulary()
            return
        }
        cancelAdvanceHold()
        stopSpeech()
        isSearching = false
        isShowingTools = false
        detail = nil
        detailSelection = WordDetailSelection()
        screen = .graph
        quiz = nil
        selection = nil
        history.removeAll()
        studyStatus = nil
        if visited.isEmpty && trail.count == 1 {
            current = library.randomNode()
            start = current.id
            direction = .outgoing
            trail = [TrailStep(id: start, breakBefore: false)]
        }
        save()
    }

    func setDirection(_ next: WordDirection) {
        guard !ready, next != direction else { return }
        direction = next
        if let slot = selection, edges[slot] == nil { selection = nil }
        save()
    }

    func follow(_ slot: Int) {
        guard edges.indices.contains(slot), let target = edges[slot]?.targetID else { return }
        move(to: target, linked: true)
    }

    func selectSearchResult(_ id: Int) {
        isSearching = false
        if current.id == id { speak(current.word) }
        else { move(to: id, linked: false) }
    }

    func randomStart() {
        guard isExploring, !ready else { return }
        cancelAdvanceHold()
        current = library.randomNode(excluding: current.id)
        start = current.id
        history.removeAll()
        selection = nil
        finishRound()
        speak(current.word)
    }

    private func move(to id: Int, linked: Bool) {
        guard screen == .graph, !ready, let next = library.node(id), id != current.id else { return }
        history.append(PreviousWord(id: current.id, incoming: direction == .incoming))
        if linked && !visited.contains(next.baseID) {
            if visited.count == Self.batch { visited.removeFirst() }
            visited.append(next.baseID)
            studyStatus = nil
            ready = visited.count == Self.batch
            if ready { cancelAdvanceHold() }
        }
        trail.append(TrailStep(id: next.id, breakBefore: !linked || trail.last?.id != current.id))
        arrive(at: next)
    }

    func back() {
        guard !ready, let previous = history.popLast(), let node = library.node(previous.id) else { return }
        direction = previous.incoming ? .incoming : .outgoing
        arrive(at: node)
    }

    private func arrive(at node: WordNode) {
        current = node
        selection = nil
        save()
        speak(node.word)
    }

    func openTrail() {
        guard ready else { return }
        detail = nil
        trailSelection = 0
        trailShowsChinese = false
        trailScrollRow = nil
        screen = .trail
    }

    func startQuiz() {
        guard ready else { return }
        guard let attempt = WordQuiz.make(library: library, baseIDs: visited, previousIDs: quiz?.questionIDs ?? []) else {
            guard screen == .trail else { return }
            ready = false
            quiz = nil
            screen = .graph
            studyStatus = "可出题的例句不足，继续走词"
            save()
            return
        }
        quiz = attempt
        screen = .quiz
    }

    func finishRound() {
        visited = []
        trail = [TrailStep(id: current.id, breakBefore: false)]
        ready = false
        studyStatus = nil
        quiz = nil
        screen = .graph
        save()
    }

    // Testing is independent of the current graph, including a completed 24-word trail.
    func openVocabulary() {
        guard isExploring else { return }
        cancelAdvanceHold()
        stopSpeech()
        vocabulary = VocabularyTest(headwords: library.headwords)
        vocabularySelection = 0
        vocabularyShowsChinese = false
        vocabularySaveFailed = false
        screen = .vocabulary
    }

    func exitVocabulary() {
        guard vocabulary != nil else { return }
        cancelAdvanceHold()
        stopSpeech()
        detail = nil
        screen = .graph
        vocabulary = nil
        vocabularySelection = nil
        vocabularyHistory = []
    }

    var vocabularyReviewWord: WordHeadword? {
        guard let vocabulary, let index = vocabularySelection, vocabulary.reviewWords.indices.contains(index)
        else { return nil }
        return vocabulary.reviewWords[index]
    }

    func answerVocabulary(known: Bool, at index: Int, moveNext: Bool) {
        guard screen == .vocabulary, let test = vocabulary, test.phase != .result,
              test.words.indices.contains(index) else { return }
        vocabulary?.setKnown(known, at: index)
        vocabularySelection = moveNext ? min(index + 1, test.words.count - 1) : index
    }

    func advanceVocabulary() {
        guard screen == .vocabulary, vocabulary?.phase != .result else { return }
        cancelAdvanceHold()
        vocabulary?.advance()
        vocabularySelection = vocabulary?.phase == .result ? nil : 0
        if let record = vocabulary?.result {
            vocabularySaveFailed = !VocabularyHistory.save(record, to: defaults)
            refreshVocabularyHistory()
        }
    }

    func refreshVocabularyHistory() {
        guard screen == .vocabularyHistory || vocabulary?.result != nil else { return }
        var records = VocabularyHistory.load(from: defaults)
        if let record = vocabulary?.result, !records.contains(where: { $0.id == record.id }) {
            records.append(record)
            records.sort { $0.date < $1.date }
        }
        if records != vocabularyHistory { vocabularyHistory = records }
    }

    func toggleVocabularyHistory() {
        guard vocabulary != nil, detail == nil else { return }
        cancelAdvanceHold()
        stopSpeech()
        screen = screen == .vocabularyHistory ? .vocabulary : .vocabularyHistory
        refreshVocabularyHistory()
    }

    private func save() {
        let state = SavedRound(id: current.id, start: start, mode: direction == .incoming ? "in" : "out",
                               words: visited, trail: trail, studyReady: ready, history: history)
        if let data = try? JSONEncoder().encode(state) {
            defaults.set(String(decoding: data, as: UTF8.self), forKey: Self.roundKey)
        }
    }

    func changeRate(_ step: Int) {
        let next = min(10, max(5, Int((speechRate * 10).rounded()) + step))
        let rate = Double(next) / 10
        guard rate != speechRate else { return }
        speechRate = rate
        defaults.set(String(rate), forKey: "wordnet-speech-rate")
        speaker.setRate(rate)
    }

    func speak(_ text: String) {
        guard !text.isEmpty else { return }
        let button: SpeechButton
        switch screen {
        case .trail where detail == nil: button = .trail
        case .quiz where detail == nil: button = .quiz
        case .vocabulary where detail == nil: button = .vocabulary
        default: button = .word
        }
        speechStatusTask?.cancel()
        unavailableButton = nil
        playingButton = button
        speaker.play(text, rate: speechRate)
    }

    private func speechFinished(success: Bool) {
        let button = playingButton
        playingButton = nil
        guard !success, let button else { return }
        unavailableButton = button
        speechStatusTask = Task { @MainActor [weak self] in
            do { try await Task.sleep(for: .seconds(3)) } catch { return }
            self?.unavailableButton = nil
        }
    }

    func isSpeaking(on button: SpeechButton) -> Bool { playingButton == button }
    func speechUnavailable(on button: SpeechButton) -> Bool { unavailableButton == button }

    func stopSpeech() {
        speaker.stop()
        playingButton = nil
    }

    var isExploring: Bool {
        screen == .graph && detail == nil && !isSearching && !isShowingTools && !isShowingCredits
    }

    func handle(_ action: WordControl) {
        if isShowingCredits {
            switch action {
            case .back, .confirm: isShowingCredits = false
            case let .move(_, dy): toolSelection = min(max(0, toolSelection + dy), max(0, creditLines.count - 1))
            default: break
            }
            return
        }
        if isShowingTools {
            switch action {
            case let .move(_, dy): toolSelection = min(max(0, toolSelection + dy), tools.count - 1)
            case .back: isShowingTools = false
            case .confirm: performTool(tools[toolSelection])
            default: break
            }
            return
        }
        if case .advance = action, ready, detail != nil, screen == .graph {
            openTrail()
            return
        }
        if let node = detail {
            switch action {
            case .confirm: self.detail = nil
            case let .move(x, y):
                if y != 0 { detailSelection.moveEntry(y, for: node, in: library) }
                else if x != 0 { detailSelection.moveCategory(x) }
            case .speak: speak(detailSpeechText)
            case .toggleChinese: showChinese.toggle()
            default: break
            }
            return
        }
        guard isExploring else {
            controls.send(action)
            return
        }
        switch action {
        case let .move(x, y):
            selection = Self.slot(x, y).flatMap { slot in
                !ready && edges.indices.contains(slot) && edges[slot] != nil ? slot : nil
            }
        case let .choice(x, y):
            if let index = Self.slot(x, y) { follow(index) }
        case .confirm:
            if let selection { follow(selection) }
            else { detail = DetailWord(current) }
        case .back: back()
        case .toggleChinese: showChinese.toggle()
        case .advance:
            if ready { openTrail() } else { randomStart() }
        case .speak: speak(graphTarget.word)
        case .clear: setDirection(direction == .incoming ? .outgoing : .incoming)
        case .fill: break
        }
    }

    var creditLines: [Substring] { library.credits.split(separator: "\n") }

    var tools: [WorkspaceTool] {
        WorkspaceTool.allCases.filter { tool in
            switch tool {
            case .search: screen == .graph && detail == nil && !ready
            case .vocabulary: screen == .graph && detail == nil
            case .history: screen == .vocabulary && detail == nil
            case .exitTest: vocabulary != nil
            case .home: vocabulary == nil
            default: true
            }
        }
    }

    func performTool(_ tool: WorkspaceTool) {
        isShowingTools = false
        switch tool {
        case .search: if isExploring && !ready { isSearching = true }
        case .vocabulary: openVocabulary()
        case .history: toggleVocabularyHistory()
        case .exitTest: exitVocabulary()
        case .theme: isDark.toggle()
        case .credits:
            toolSelection = 0
            isShowingCredits = true
        case .home: goHome()
        }
    }

    func beginAdvanceHold(from input: AdvanceInput) {
        let marking = input == .markKey || input == .leftTrigger
        let word = selectedMarkWord
        guard !isSearching, !isShowingTools, !isShowingCredits else { return }
        if input == .menu {
            guard isExploring || vocabulary != nil else { return }
        } else if marking {
            guard word != nil else { return }
        } else if screen == .vocabularyHistory || vocabulary?.phase == .result {
            return
        } else if detail != nil && !(screen == .graph && ready) {
            return
        }
        cancelAdvanceHold()
        holdInput = input
        let origin = screen
        let originDetail = detail
        let attempt = quiz
        let submitted = attempt?.isSubmitted
        let startTime = ProcessInfo.processInfo.systemUptime
        holdTask = Task { @MainActor [weak self] in
            while !Task.isCancelled, let self {
                guard screen == origin, detail == originDetail, quiz === attempt, quiz?.isSubmitted == submitted,
                      !isSearching, !isShowingTools, !isShowingCredits,
                      !marking || selectedMarkWord == word else {
                    cancelAdvanceHold()
                    return
                }
                let elapsed = ProcessInfo.processInfo.systemUptime - startTime
                if elapsed >= 0.65 {
                    cancelAdvanceHold()
                    if input == .menu {
                        if vocabulary == nil { openVocabulary() } else { exitVocabulary() }
                    } else if marking { toggleSelectedMark() } else { handle(.advance) }
                    return
                }
                if input == .menu { menuHoldProgress = elapsed / 0.65 }
                else if marking { markHoldProgress = elapsed / 0.65 }
                else { advanceHoldProgress = elapsed / 0.65 }
                do { try await Task.sleep(for: .milliseconds(16)) } catch { return }
            }
        }
    }

    func releaseMenu() {
        guard holdInput == .menu else { return }
        cancelAdvanceHold()
        isShowingTools = true
    }

    func cancelAdvanceHold(from input: AdvanceInput? = nil) {
        guard holdInput != nil, input == nil || input == holdInput else { return }
        holdTask?.cancel()
        holdTask = nil
        holdInput = nil
        advanceHoldProgress = 0
        markHoldProgress = 0
        menuHoldProgress = 0
    }

    private static func slot(_ x: Int, _ y: Int) -> Int? {
        switch (x, y) {
        case (0, -1): return 0
        case (0, 1): return 1
        case (-1, 0): return 2
        case (1, 0): return 3
        case (-1, -1): return 4
        case (1, -1): return 5
        case (1, 1): return 6
        case (-1, 1): return 7
        default: return nil
        }
    }
}
