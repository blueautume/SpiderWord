import SwiftUI

struct VocabularyTestView: View {
    @ObservedObject var session: StudySession
    let test: VocabularyTest
    @State private var lastAdvance: ContinuousClock.Instant?

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var reviewing: Bool { test.phase == .result }
    private var selection: Int? { session.vocabularySelection }
    private var words: [WordHeadword] { reviewing ? test.reviewWords : test.words }

    var body: some View {
        GeometryReader { geometry in
            let width = geometry.size.width
            let compact = width < 570
            let columns = max(2, min(reviewing ? 5 : 7, Int(width / (compact ? 112 : 138))))
            let inset: CGFloat = compact ? 10 : 16
            let vertical: CGFloat = geometry.size.height < 400 ? 4 : 10
            VStack(spacing: 0) {
                header(compact: compact)
                    .padding(.horizontal, inset)
                    .padding(.vertical, vertical)
                Divider().overlay(theme.rule)
                wordList(columns: columns, inset: inset)
                    .id(test.phase)
                Divider().overlay(theme.rule)
                Group {
                    if reviewing && selection == nil {
                        Button { session.vocabularySelection = 0 } label: {
                            Label("回看单词", systemImage: "arrow.down")
                        }
                        .buttonStyle(WordActionStyle(theme: theme, accent: true))
                        .accessibilityIdentifier("wordnet.vocabulary.review")
                    } else if reviewing { reviewActions(compact: compact) }
                    else { testActions(width: width) }
                }
                .padding(.horizontal, inset)
                .padding(.vertical, vertical)
            }
            .foregroundStyle(theme.ink)
            .modifier(StudyPanel(theme: theme))
            .onReceive(session.controls) { action in
                guard session.screen == .vocabulary, session.detail == nil else { return }
                handle(action, columns: columns)
            }
        }
        .onAppear { session.refreshVocabularyHistory() }
    }

    private func header(compact: Bool) -> some View {
        HStack(spacing: 6) {
            VStack(alignment: .leading, spacing: 3) {
                Text(reviewing ? "词汇量结果" : "词汇量测试")
                    .font(WordTheme.chinese(size: compact ? 22 : 27, relativeTo: .title))
                    .accessibilityAddTraits(.isHeader)
                if !reviewing {
                    let round = test.phase == .first ? "第一轮" : "第二轮"
                    Text("\(round) · \((selection ?? 0) + 1) / \(words.count) · 认识 \(test.knownIDs.count)")
                        .font(.system(size: 13).monospacedDigit())
                        .foregroundStyle(theme.muted)
                        .accessibilityIdentifier("wordnet.vocabulary.progress")
                }
            }
            Spacer(minLength: 0)
            if reviewing {
                Button { session.vocabularyShowsChinese.toggle() } label: {
                    if compact { Text("中文") }
                    else { WordButtonLabel("中文", key: "X", theme: theme) }
                }
                .buttonStyle(WordActionStyle(theme: theme, active: session.vocabularyShowsChinese))
                .accessibilityLabel("中文释义")
                .accessibilityAddTraits(session.vocabularyShowsChinese ? .isSelected : [])
                .accessibilityIdentifier("wordnet.vocabulary.chinese")
            }
            Button(action: session.toggleVocabularyHistory) {
                HStack(spacing: 6) {
                    Image(systemName: "chart.xyaxis.line")
                    if !reviewing || !compact { Text("历史趋势") }
                }
            }
            .buttonStyle(WordActionStyle(theme: theme, kind: reviewing && compact ? .icon : .regular))
            .accessibilityLabel("历史趋势")
            .accessibilityIdentifier("wordnet.vocabulary.history")
            .help("历史趋势 (H)")
        }
    }

    private func wordList(columns: Int, inset: CGFloat) -> some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(alignment: .leading, spacing: 12) {
                    if let result = test.result {
                        VocabularySummary(record: result, history: session.vocabularyHistory, theme: theme)
                            .id(-1)
                        if session.vocabularySaveFailed {
                            Text("本次成绩未能保存，仅在当前页面显示。")
                                .font(.footnote).foregroundStyle(theme.rust)
                        }
                        reviewGroup("认识", range: 0..<test.reviewKnownCount, columns: columns)
                        reviewGroup("不认识", range: test.reviewKnownCount..<words.count, columns: columns)
                    } else {
                        Text("点选认识的单词，未选的按不认识计算。")
                            .font(.footnote)
                            .foregroundStyle(theme.muted)
                        grid(words.indices, columns: columns)
                    }
                }
                .padding(inset)
            }
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .onChange(of: selection) { _, index in
                if let index { scroll.scrollTo(index, anchor: reviewing && index == 0 ? .center : nil) }
                else { scroll.scrollTo(-1, anchor: .top) }
            }
            .onChange(of: columns) { if let selection { scroll.scrollTo(selection) } }
            .onChange(of: session.vocabularyShowsChinese) { if let selection { scroll.scrollTo(selection) } }
            .onAppear {
                if let selection, reviewing || selection > 0 { scroll.scrollTo(selection, anchor: .center) }
            }
        }
    }

    private func reviewGroup(_ label: String, range: Range<Int>, columns: Int) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("\(label) · \(range.count)")
                .font(WordTheme.chinese(size: 18, relativeTo: .headline))
                .accessibilityAddTraits(.isHeader)
            grid(range, columns: columns)
        }
    }

    private func grid(_ range: Range<Int>, columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 7), count: columns), spacing: 7) {
            ForEach(range, id: \.self) { index in
                let entry = words[index]
                let known = !reviewing && test.knownIDs.contains(entry.id)
                let marked = reviewing && session.isMarked(entry.word)
                let selected = index == selection
                let chinese = reviewing && session.vocabularyShowsChinese
                Button {
                    if reviewing { session.vocabularySelection = index }
                    else { session.answerVocabulary(known: !known, at: index, moveNext: false) }
                } label: {
                    VStack(spacing: 4) {
                        Text(verbatim: entry.word)
                            .font(WordTheme.english(size: reviewing ? 21 : 19, relativeTo: .title3))
                            .lineLimit(1)
                            .minimumScaleFactor(0.36)
                        if chinese {
                            Text(verbatim: entry.gloss)
                                .font(WordTheme.chinese(size: 13, relativeTo: .footnote))
                                .foregroundStyle(theme.translation)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.vertical, 7)
                    .frame(maxWidth: .infinity, minHeight: chinese ? 72 : reviewing ? 52 : 44)
                    .background {
                        let shape = RoundedRectangle(cornerRadius: 6)
                        shape.fill(known || (reviewing && selected) ? theme.selection : theme.card)
                        if marked { shape.fill(theme.markWash) }
                    }
                    .overlay {
                        RoundedRectangle(cornerRadius: 6)
                            .strokeBorder(selected ? theme.jade : theme.rule, lineWidth: selected ? 2 : 1)
                    }
                    .overlay(alignment: .topTrailing) {
                        if known {
                            Image(systemName: "checkmark").font(.system(size: 9, weight: .bold))
                                .foregroundStyle(theme.jade).padding(4)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .accessibilityLabel(chinese ? "\(entry.word)，\(entry.gloss)" : entry.word)
                .accessibilityValue(reviewing ? (marked ? "已标记" : "") : (known ? "认识" : "不认识"))
                .accessibilityAddTraits(selected ? .isSelected : [])
                .accessibilityIdentifier("wordnet.vocabulary.\(reviewing ? "review" : "word").\(index)")
                .id(index)
            }
        }
    }

    private func testActions(width: CGFloat) -> some View {
        let wide = width >= 760
        let tiny = width < 360
        let next = test.phase == .first ? "进入第二轮" : "查看结果"
        return HStack(spacing: tiny ? 3 : 7) {
            if wide {
                Button { session.handle(.confirm) } label: {
                    WordButtonLabel("切换认识状态", key: "A", theme: theme)
                }
                .buttonStyle(WordActionStyle(theme: theme))
            }
            Button { session.handle(.back) } label: {
                if wide { WordButtonLabel("上一个", key: "B", theme: theme) }
                else { Image(systemName: "chevron.left") }
            }
            .buttonStyle(WordActionStyle(theme: theme, kind: wide ? .regular : .icon))
            .accessibilityLabel("上一个")
            .disabled(selection == 0)
            .accessibilityIdentifier("wordnet.vocabulary.previous")
            answerButton(known: false, wide: wide)
            answerButton(known: true, wide: wide)
            Spacer(minLength: 0)
            Button {
                // Both rounds share this button. A double click should only change rounds.
                let now = ContinuousClock.now
                if let lastAdvance, now - lastAdvance < .milliseconds(450) { return }
                lastAdvance = now
                session.advanceVocabulary()
            } label: {
                if width >= 570 { WordButtonLabel(next, key: "长按 Y", theme: theme) }
                else { Text(tiny && test.phase == .first ? "第二轮" : next) }
            }
            .buttonStyle(WordActionStyle(theme: theme, accent: true, holdProgress: session.advanceHoldProgress))
            .accessibilityLabel(next)
            .accessibilityIdentifier("wordnet.vocabulary.next")
        }
        .lineLimit(1)
        .minimumScaleFactor(0.75)
    }

    private func answerButton(known: Bool, wide: Bool) -> some View {
        let title = known ? "认识" : "不认识"
        return Button { session.handle(known ? .fill : .clear) } label: {
            if wide { WordButtonLabel(title + "并下一个", key: known ? "RB" : "LB", theme: theme) }
            else { Text(title) }
        }
        .buttonStyle(WordActionStyle(theme: theme, active: known))
        .accessibilityLabel(title + "并下一个")
        .accessibilityIdentifier("wordnet.vocabulary." + (known ? "known" : "unknown"))
    }

    private func reviewActions(compact: Bool) -> some View {
        let word = session.vocabularyReviewWord?.word
        let marked = word.map(session.isMarked) ?? false
        return HStack(spacing: 7) {
            if !compact {
                Text(word ?? "选择单词查看详情").font(.footnote).foregroundStyle(theme.muted).lineLimit(1)
                Spacer(minLength: 0)
            }
            Button { session.handle(.confirm) } label: {
                if compact { Text("详情") }
                else { WordButtonLabel("详情", key: "A", theme: theme) }
            }
            .buttonStyle(WordActionStyle(theme: theme))
            .accessibilityIdentifier("wordnet.vocabulary.details")
            Button { session.handle(.speak) } label: {
                if compact { Text("朗读") }
                else { WordButtonLabel("朗读", key: "RT", theme: theme) }
            }
            .buttonStyle(WordActionStyle(theme: theme, playing: session.isSpeaking(on: .vocabulary)))
            .accessibilityIdentifier("wordnet.vocabulary.speak")
            if compact {
                Button(marked ? "取消标记" : "标记", action: session.toggleSelectedMark)
                    .buttonStyle(WordActionStyle(theme: theme, marked: marked, holdProgress: session.markHoldProgress))
                    .accessibilityAddTraits(marked ? .isSelected : [])
                    .accessibilityIdentifier("wordnet.mark")
            } else {
                WordMarkButton(session: session, marked: marked)
            }
            if session.speechUnavailable(on: .vocabulary) {
                Text("语音不可用").font(.caption).foregroundStyle(theme.rust)
            }
        }
        .disabled(word == nil)
    }

    private func handle(_ control: WordControl, columns: Int) {
        if case let .move(dx, dy) = control {
            move(dx: dx, dy: dy, columns: columns)
            return
        }
        if reviewing {
            switch control {
            case .toggleChinese: session.vocabularyShowsChinese.toggle()
            case .confirm:
                if let word = session.vocabularyReviewWord { session.detail = DetailWord(word) }
                else { session.vocabularySelection = 0 }
            case .speak: if let word = session.vocabularyReviewWord { session.speak(word.word) }
            case .back: session.exitVocabulary()
            default: break
            }
            return
        }
        guard let index = selection, words.indices.contains(index) else { return }
        switch control {
        case .confirm:
            session.answerVocabulary(known: !test.knownIDs.contains(words[index].id), at: index, moveNext: false)
        case .back: session.vocabularySelection = max(0, index - 1)
        case .clear: session.answerVocabulary(known: false, at: index, moveNext: true)
        case .fill: session.answerVocabulary(known: true, at: index, moveNext: true)
        case .advance: session.advanceVocabulary()
        default: break
        }
    }

    private func move(dx: Int, dy: Int, columns: Int) {
        guard let index = selection else {
            if dy > 0 && !words.isEmpty { session.vocabularySelection = 0 }
            return
        }
        if dy == 0 {
            let next = index + dx.signum()
            if words.indices.contains(next) { session.vocabularySelection = next }
            return
        }
        // The second review group starts a fresh row even if the first ends mid-row.
        let split = reviewing ? test.reviewKnownCount : 0
        let ranges = [0..<split, split..<words.count]
        let rows = ranges.flatMap { range in
            stride(from: range.lowerBound, to: range.upperBound, by: columns).map { start in
                start..<min(start + columns, range.upperBound)
            }
        }
        guard let row = rows.firstIndex(where: { $0.contains(index) }) else { return }
        let target = row + dy.signum()
        if reviewing && target < 0 { session.vocabularySelection = nil }
        guard rows.indices.contains(target) else { return }
        session.vocabularySelection = min(rows[target].upperBound - 1,
                                          rows[target].lowerBound + index - rows[row].lowerBound)
    }
}

struct VocabularyHistoryView: View {
    @ObservedObject var session: StudySession
    @State private var selection = 0
    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var records: ReversedCollection<[VocabularyRecord]> { session.vocabularyHistory.reversed() }

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("历史趋势")
                    .font(WordTheme.chinese(size: 24, relativeTo: .title))
                    .accessibilityAddTraits(.isHeader)
                Spacer()
                Button("返回测试", action: session.toggleVocabularyHistory)
                    .buttonStyle(WordActionStyle(theme: theme))
                    .accessibilityIdentifier("wordnet.vocabulary.historyBack")
            }
            .padding(.horizontal, 14)
            .padding(.vertical, 8)
            Divider().overlay(theme.rule)
            ScrollViewReader { scroll in
                ScrollView {
                    VStack(alignment: .leading, spacing: 14) {
                        if records.isEmpty {
                            ContentUnavailableView("暂无测试记录", systemImage: "chart.xyaxis.line",
                                                   description: Text("完成两轮测试后，成绩会保存在本机。"))
                        } else {
                            let items = Array(records)
                            VocabularySummary(record: items[min(selection, items.count - 1)],
                                              history: session.vocabularyHistory, theme: theme)
                                .id(-1)
                            Text("测试记录")
                                .font(WordTheme.chinese(size: 18, relativeTo: .headline))
                            ForEach(Array(items.enumerated()), id: \.element.id) { index, record in
                                Button {
                                    selection = index
                                    scroll.scrollTo(-1, anchor: .top)
                                } label: {
                                    HStack {
                                        Image(systemName: index == selection ? "checkmark.circle.fill" : "circle")
                                            .foregroundStyle(theme.jade)
                                        Text(record.date, format: .dateTime.year().month(.twoDigits).day(.twoDigits)
                                            .hour().minute().second().locale(Locale(identifier: "zh_CN")))
                                        Spacer()
                                        Text("\(record.known.formatted()) 词").bold()
                                    }
                                    .font(.subheadline.monospacedDigit())
                                    .padding(.horizontal, 12)
                                    .frame(minHeight: 44)
                                    .background(index == selection ? theme.selection : theme.well,
                                                in: RoundedRectangle(cornerRadius: 6))
                                    .contentShape(Rectangle())
                                }
                                .buttonStyle(.plain)
                                .accessibilityAddTraits(index == selection ? .isSelected : [])
                                .accessibilityHint("查看该次测试的分档结果")
                                .accessibilityIdentifier("wordnet.vocabulary.record.\(index)")
                                .id(index)
                            }
                        }
                    }
                    .padding(14)
                }
                .onReceive(session.controls) { control in
                    guard session.screen == .vocabularyHistory else { return }
                    switch control {
                    case .back: session.toggleVocabularyHistory()
                    case .move(_, let dy):
                        selection = max(0, min(selection + dy, records.count - 1))
                        scroll.scrollTo(selection)
                    case .confirm: scroll.scrollTo(-1, anchor: .top)
                    default: break
                    }
                }
            }
        }
        .foregroundStyle(theme.ink)
        .modifier(StudyPanel(theme: theme))
    }
}
