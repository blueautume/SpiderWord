import SwiftUI

struct StudyTrailView: View {
    @ObservedObject var session: StudySession
    @State private var scrollHeight: CGFloat?
    @AccessibilityFocusState private var focusedStep: Int?
    private let restoresSelection: Bool

    init(session: StudySession) {
        self.session = session
        self.restoresSelection = session.trailScrollRow != nil
    }

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var steps: [TrailStep] { session.trail }
    private var selectedStep: TrailStep? {
        steps.indices.contains(session.trailSelection) ? steps[session.trailSelection] : nil
    }
    private var selectedWord: String? { selectedStep.flatMap { session.library.node($0.id)?.word } }
    private var showChinese: Bool { session.trailShowsChinese }
    private var scrollPosition: Binding<Int?> {
        Binding(get: { session.trailScrollRow }, set: { row in
            if session.detail == nil { session.trailScrollRow = row }
        })
    }

    var body: some View {
        GeometryReader { geometry in
            let columns = geometry.size.width > 680 ? 5 : (geometry.size.width > 480 ? 4 : 3)
            let gap = min(29, max(17, min(geometry.size.width, geometry.size.height) * 0.03))
            VStack(spacing: 0) {
                HStack {
                    Text("词链回顾")
                        .font(WordTheme.chinese(size: min(30, max(22, 18 + geometry.size.width * 0.0095)), relativeTo: .title))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { session.trailShowsChinese.toggle() } label: {
                        WordButtonLabel("中文", key: "X", theme: theme)
                    }
                        .buttonStyle(WordActionStyle(theme: theme, active: showChinese))
                        .accessibilityLabel("中文释义")
                        .accessibilityValue(showChinese ? "显示" : "隐藏")
                        .accessibilityAddTraits(showChinese ? .isSelected : [])
                        .accessibilityIdentifier("wordnet.trail.chinese")
                }
                .padding(14)

                Divider().overlay(theme.rule)
                ScrollViewReader { scroll in
                    ScrollView {
                        LazyVStack(spacing: 0) {
                            ForEach(0..<rowCount(columns: columns), id: \.self) { row in
                                VStack(spacing: 0) {
                                    trailRow(row, columns: columns, gap: gap)
                                    if row + 1 < rowCount(columns: columns) {
                                        turnConnector(row, columns: columns, gap: gap)
                                    }
                                }
                                .id(row)
                            }
                        }
                        .scrollTargetLayout()
                        .padding(14)
                        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scrollHeight = $0 }
                    }
                    .scrollPosition(id: scrollPosition)
                    .frame(maxHeight: scrollHeight ?? .infinity)
                    .accessibilityLabel("按访问顺序排列的单词")
                    .onChange(of: session.trailSelection) { oldSelection, selection in
                        scroll.scrollTo(selection / columns)
                        if focusedStep == oldSelection { focusedStep = selection }
                    }
                    .onChange(of: columns) { scroll.scrollTo(session.trailSelection / columns) }
                    .onChange(of: showChinese) { scroll.scrollTo(session.trailSelection / columns) }
                    .task {
                        guard restoresSelection else { return }
                        scroll.scrollTo(session.trailSelection / columns)
                        await Task.yield()
                        if !Task.isCancelled { focusedStep = session.trailSelection }
                    }
                }

                Divider().overlay(theme.rule)
                trailFooter
                    .padding(14)
            }
            .foregroundStyle(theme.ink)
            .modifier(StudyPanel(theme: theme))
            .onReceive(session.controls) { control in
                guard session.screen == .trail, session.detail == nil else { return }
                handle(control, columns: columns)
            }
        }
    }

    private func rowCount(columns: Int) -> Int { (steps.count + columns - 1) / columns }

    private func index(row: Int, column: Int, columns: Int) -> Int {
        row * columns + (row.isMultiple(of: 2) ? column : columns - 1 - column)
    }

    private func trailRow(_ row: Int, columns: Int, gap: CGFloat) -> some View {
        HStack(spacing: 0) {
            ForEach(0..<columns, id: \.self) { column in
                let position = index(row: row, column: column, columns: columns)
                Group {
                    if steps.indices.contains(position), let node = session.library.node(steps[position].id) {
                        trailCard(index: position, word: node.word, gloss: node.gloss)
                    } else {
                        Color.clear.accessibilityHidden(true)
                    }
                }
                .frame(maxWidth: .infinity)
                if column + 1 < columns {
                    let reverse = !row.isMultiple(of: 2)
                    let destination = reverse ? position : position + 1
                    let isVisible = steps.indices.contains(position) && steps.indices.contains(destination)
                    if isVisible {
                        trailArrow(angle: reverse ? .degrees(180) : .zero, gap: gap,
                                   isJump: steps[destination].breakBefore)
                    } else {
                        Color.clear.frame(width: gap).accessibilityHidden(true)
                    }
                }
            }
        }
    }

    private func turnConnector(_ row: Int, columns: Int, gap: CGFloat) -> some View {
        let destination = (row + 1) * columns
        let turnColumn = row.isMultiple(of: 2) ? columns - 1 : 0
        return HStack(spacing: 0) {
            ForEach(0..<columns, id: \.self) { column in
                Group {
                    if column == turnColumn {
                        trailArrow(angle: .degrees(90), gap: gap, isJump: steps[destination].breakBefore)
                    } else {
                        Color.clear
                    }
                }
                .frame(maxWidth: .infinity)
                if column + 1 < columns { Color.clear.frame(width: gap) }
            }
        }
        .frame(height: gap)
        .accessibilityHidden(true)
    }

    private func trailArrow(angle: Angle, gap: CGFloat, isJump: Bool) -> some View {
        Canvas { context, size in
            let y = size.height / 2
            let end = size.width - 4
            let color = isJump ? theme.rust : theme.jade
            let shaft = Path { path in
                path.move(to: CGPoint(x: 3, y: y))
                path.addLine(to: CGPoint(x: end, y: y))
            }
            context.stroke(shaft, with: .color(color),
                           style: StrokeStyle(lineWidth: 1.6, dash: isJump ? [2.5, 2] : []))
            let head = Path { path in
                path.move(to: CGPoint(x: end - 4, y: y - 4))
                path.addLine(to: CGPoint(x: end, y: y))
                path.addLine(to: CGPoint(x: end - 4, y: y + 4))
            }
            context.stroke(head, with: .color(color), lineWidth: 1.6)
        }
        .frame(width: gap, height: gap)
        .rotationEffect(angle)
        .accessibilityHidden(true)
    }

    private func trailCard(index: Int, word: String, gloss: String) -> some View {
        let selected = index == session.trailSelection
        let isJump = steps[index].breakBefore
        let border = selected ? theme.jade : isJump ? theme.rust : theme.rule
        return Button { session.trailSelection = index } label: {
            VStack(spacing: 4) {
                Text(verbatim: word)
                    .font(WordTheme.english(size: 22, relativeTo: .title3))
                    .lineLimit(1)
                    .minimumScaleFactor(0.38)
                if showChinese && !gloss.isEmpty {
                    Text(verbatim: gloss)
                        .font(WordTheme.chinese(size: 13, relativeTo: .footnote))
                        .foregroundStyle(theme.translation)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: showChinese ? 72 : 52)
            .background {
                let shape = RoundedRectangle(cornerRadius: 6)
                shape.fill(selected ? theme.selection : theme.card)
                if session.isMarked(word) { shape.fill(theme.markWash) }
            }
            .overlay {
                RoundedRectangle(cornerRadius: 6)
                    .strokeBorder(border, style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: isJump ? [5, 3] : []))
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(showChinese && !gloss.isEmpty ? "\(word)，\(gloss)" : word)
        .accessibilityValue(session.isMarked(word) ? "已标记" : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityHint(isJump ? "新起点" : "")
        .accessibilitySortPriority(Double(steps.count - index))
        .accessibilityIdentifier("wordnet.trail.node.\(index)")
        .accessibilityFocused($focusedStep, equals: index)
    }

    private var trailFooter: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                trailHint
                Spacer(minLength: 4)
                trailActions
            }
            WordWrap(itemSpacing: 6) {
                trailHint
                trailActions
            }
        }
    }

    private var trailHint: some View {
        Text("左摇杆选词")
            .font(.caption)
            .foregroundStyle(theme.muted)
    }

    @ViewBuilder private var trailActions: some View {
        Button(action: openDetails) { WordButtonLabel("详情", key: "A", theme: theme) }
            .buttonStyle(WordActionStyle(theme: theme))
            .accessibilityLabel(selectedWord.map { "查看 \($0) 的详情" } ?? "详情")
            .accessibilityIdentifier("wordnet.trail.details")
            .disabled(selectedStep == nil)
        Button(action: speakSelection) { WordButtonLabel("朗读", key: "RT", theme: theme) }
            .buttonStyle(WordActionStyle(theme: theme, playing: session.isSpeaking(on: .trail)))
            .accessibilityLabel(selectedWord.map { "朗读 \($0)" } ?? "朗读")
            .accessibilityIdentifier("wordnet.trail.speech")
            .disabled(selectedWord == nil)
        WordMarkButton(session: session, marked: selectedWord.map(session.isMarked) ?? false)
            .accessibilityIdentifier("wordnet.trail.mark")
            .disabled(selectedWord == nil)
        if session.speechUnavailable(on: .trail) {
            Text("当前语音不可用")
                .font(.footnote)
                .foregroundStyle(theme.muted)
        }
        Button(action: session.startQuiz) { WordButtonLabel("开始测验", key: "长按 Y", theme: theme) }
            .buttonStyle(WordActionStyle(theme: theme, accent: true, holdProgress: session.advanceHoldProgress))
            .accessibilityIdentifier("wordnet.trail.startQuiz")
    }

    private func openDetails() {
        guard let selectedStep else { return }
        if session.trailScrollRow == nil { session.trailScrollRow = 0 }
        session.detail = session.library.node(selectedStep.id).map(DetailWord.init)
    }

    private func speakSelection() {
        if let selectedWord { session.speak(selectedWord) }
    }

    private func handle(_ control: WordControl, columns: Int) {
        switch control {
        case .move(let dx, let dy): moveSelection(dx: dx, dy: dy, columns: columns)
        case .confirm: openDetails()
        case .toggleChinese: session.trailShowsChinese.toggle()
        case .advance: session.startQuiz()
        case .speak: speakSelection()
        default: break
        }
    }

    private func moveSelection(dx: Int, dy: Int, columns: Int) {
        guard selectedStep != nil else { return }
        let row = session.trailSelection / columns
        let offset = session.trailSelection % columns
        let column = row.isMultiple(of: 2) ? offset : columns - 1 - offset
        let targetRow = row + dy.signum()
        guard targetRow >= 0 && targetRow < rowCount(columns: columns) else { return }
        let rowLength = min(columns, steps.count - targetRow * columns)
        let firstColumn = targetRow.isMultiple(of: 2) ? 0 : columns - rowLength
        let lastColumn = firstColumn + rowLength - 1
        let targetColumn = min(lastColumn, max(firstColumn, column + (dy == 0 ? dx.signum() : 0)))
        let target = index(row: targetRow, column: targetColumn, columns: columns)
        if target != session.trailSelection { session.trailSelection = target }
    }
}

struct WordQuizView: View {
    @ObservedObject var session: StudySession

    var body: some View {
        if let quiz = session.quiz {
            QuizAttemptView(session: session, quiz: quiz)
                .id(ObjectIdentifier(quiz))
        }
    }
}

private struct QuizAttemptView: View {
    @ObservedObject var session: StudySession
    @ObservedObject var quiz: WordQuiz
    @State private var showAnswerChinese = false
    @State private var scrollHeight: CGFloat?
    @AccessibilityFocusState private var focusedItem: WordQuiz.Selection?

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var showChinese: Bool { quiz.isSubmitted ? session.showChinese : showAnswerChinese }
    private var errorInk: Color { quizColor(0x903f34, 0xe6a795) }
    private var errorRule: Color { quizColor(0xb16a57, 0xa96958) }
    private var errorBackground: Color { quizColor(0xf6e5d7, 0x432d29) }
    private var progressText: String {
        if let score = quiz.score { return "答对 \(score) / \(quiz.questions.count)" }
        return "已填 \(quiz.filledCount) / \(quiz.questions.count)"
    }

    var body: some View {
        GeometryReader { geometry in
            let columns = geometry.size.width > 480 ? 4 : 3
            let compactHeight = geometry.size.height < 390
            let padding: CGFloat = compactHeight ? 6 : 10
            VStack(spacing: 0) {
                titleBar(width: geometry.size.width)
                    .padding(.horizontal, 14)
                    .padding(.vertical, padding)
                Divider().overlay(theme.rule)
                ScrollViewReader { scroll in
                    ViewThatFits(in: .vertical) {
                        VStack(spacing: 0) {
                            ScrollView { questionList }
                                .frame(minHeight: 68, idealHeight: 68, maxHeight: max(68, scrollHeight ?? .infinity))
                            Divider().overlay(theme.rule)
                            wordBank(columns: columns, compactHeight: compactHeight)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ScrollView {
                            VStack(spacing: 0) {
                                questionList
                                Divider().overlay(theme.rule)
                                wordBank(columns: columns, compactHeight: compactHeight)
                            }
                        }
                    }
                    .onChange(of: quiz.selection) { previous, selection in
                        scroll.scrollTo(selection)
                        if focusedItem == previous { focusedItem = selection }
                    }
                    .onChange(of: quiz.selectedChoice) { _, index in
                        if !quiz.isSubmitted { scroll.scrollTo(WordQuiz.Selection.choice(index)) }
                    }
                    .onChange(of: quiz.isSubmitted) { scroll.scrollTo(quiz.selection, anchor: .top) }
                    .onChange(of: showChinese) { scroll.scrollTo(quiz.selection) }
                    .onChange(of: columns) { scroll.scrollTo(quiz.selection) }
                    .task {
                        guard quiz.isSubmitted else { return }
                        await Task.yield()
                        guard !Task.isCancelled else { return }
                        scroll.scrollTo(quiz.selection)
                        focusedItem = quiz.selection
                    }
                }
                Divider().overlay(theme.rule)
                footer
                    .padding(.horizontal, 14)
                    .padding(.vertical, padding)
            }
            .foregroundStyle(theme.ink)
            .modifier(StudyPanel(theme: theme))
            .onReceive(session.controls) { control in
                guard session.screen == .quiz, session.detail == nil else { return }
                handle(control, columns: columns)
            }
        }
    }

    private var questionList: some View {
        VStack(spacing: 5) {
            ForEach(quiz.questions.indices, id: \.self) { index in
                questionRow(index: index)
                    .id(WordQuiz.Selection.question(index))
            }
        }
        .padding(.horizontal, 14)
        .padding(.vertical, 8)
        .onGeometryChange(for: CGFloat.self) { $0.size.height } action: { scrollHeight = $0 }
    }

    private func titleBar(width: CGFloat) -> some View {
        let title = Text(quiz.isSubmitted ? "测验结果" : "选词填空")
            .font(WordTheme.chinese(size: min(29.6, max(20.5, 17.6 + width * 0.0095)), relativeTo: .title))
            .accessibilityAddTraits(.isHeader)
        return ViewThatFits(in: .horizontal) {
            HStack(alignment: .firstTextBaseline) {
                title
                Spacer()
                progress
                if quiz.isSubmitted || quiz.notice != nil {
                    Spacer()
                    status
                }
            }
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    title
                    Spacer()
                    progress
                }
                status
            }
        }
    }

    private var progress: some View {
        Text(verbatim: progressText)
            .font(.footnote)
            .foregroundStyle(theme.muted)
            .monospacedDigit()
            .accessibilityIdentifier("wordnet.quiz.progress")
    }

    @ViewBuilder private var status: some View {
        if quiz.isSubmitted {
            Text(quiz.passed ? "通过" : "未通过，答对 \(WordQuiz.passingScore) 句即可通过。")
                .font(.footnote)
                .foregroundStyle(quiz.passed ? theme.jade : errorInk)
        } else if let notice = quiz.notice {
            Text(verbatim: notice)
                .font(.footnote)
                .foregroundStyle(theme.muted)
        }
    }

    private func questionRow(index: Int) -> some View {
        let question = quiz.questions[index]
        let picked = quiz.answers[index]
        let selected = quiz.selection == .question(index)
        let incorrect = quiz.isSubmitted && picked != question.answer
        let border = incorrect ? errorRule : selected ? theme.jade : theme.rule.opacity(0.55)
        let background = incorrect ? errorBackground : selected ? theme.selection : theme.card
        let shape = RoundedRectangle(cornerRadius: 6)
        return Button { quiz.selectQuestion(index) } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text("\(index + 1)")
                    .font(.system(.footnote, design: .monospaced))
                    .foregroundStyle(theme.muted)
                    .frame(minWidth: 18, alignment: .leading)
                    .accessibilityHidden(true)
                VStack(alignment: .leading, spacing: 6) {
                    sentenceText(question: question, picked: picked)
                        .font(.custom("Georgia", size: 19, relativeTo: .body))
                    if showChinese {
                        Text(verbatim: question.translation)
                            .font(WordTheme.chinese(size: 15, relativeTo: .subheadline))
                            .foregroundStyle(theme.translation)
                        if let note = question.translationNote, !note.isEmpty {
                            Text("译注 · \(note)")
                                .font(.footnote)
                                .foregroundStyle(theme.muted)
                        }
                        if quiz.isSubmitted { answerGlosses(index: index, question: question, picked: picked) }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            .padding(.horizontal, 9)
            .padding(.vertical, 6)
            .frame(minHeight: 42)
            .background(background, in: shape)
            .overlay(alignment: .leading) {
                if selected || incorrect { Rectangle().fill(border).frame(width: 3) }
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(border, lineWidth: selected && incorrect ? 2 : 1) }
        }
        .buttonStyle(.plain)
        .multilineTextAlignment(.leading)
        .accessibilityLabel("第 \(index + 1) 句，\(question.before)\(quiz.isSubmitted ? question.answer : picked ?? "空白")\(question.after)")
        .accessibilityValue(quiz.isSubmitted ? reviewValue(question: question, picked: picked) : "")
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier("wordnet.quiz.question.\(index)")
        .accessibilityFocused($focusedItem, equals: .question(index))
    }

    private func sentenceText(question: WordQuiz.Question, picked: String?) -> Text {
        let before = Text(verbatim: question.before)
        let after = Text(verbatim: question.after)
        if quiz.isSubmitted {
            let answer = Text(verbatim: question.answer).bold().foregroundColor(theme.jade)
            if let picked, picked != question.answer {
                let wrong = Text(verbatim: picked).strikethrough().foregroundColor(errorInk)
                return Text("\(before)\(wrong)\u{00a0}\(answer)\(after)")
            }
            return Text("\(before)\(answer)\(after)")
        }
        let blank: Text
        if let picked {
            blank = Text(verbatim: "\u{00a0}\(picked)\u{00a0}").bold().underline(color: theme.jade).foregroundColor(theme.jade)
        } else {
            blank = Text(verbatim: String(repeating: "\u{2007}", count: 6)).underline(pattern: .dash, color: theme.muted)
        }
        return Text("\(before)\(blank)\(after)")
    }

    private func answerGlosses(index: Int, question: WordQuiz.Question, picked: String?) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 12) {
            if let picked, picked != question.answer {
                glossLabel(for: picked)
                    .foregroundStyle(errorInk)
                    .accessibilityIdentifier("wordnet.quiz.gloss.selected.\(index)")
            }
            glossLabel(for: question.answer)
                .foregroundStyle(theme.jade)
                .accessibilityIdentifier("wordnet.quiz.gloss.correct.\(index)")
        }
    }

    private func glossLabel(for word: String) -> some View {
        let term = Text(verbatim: word).bold()
        let gloss = quiz.gloss(for: word) ?? ""
        let label = gloss.isEmpty ? term : Text("\(term) · \(gloss)")
        return label
            .font(.footnote)
            .fixedSize(horizontal: false, vertical: true)
            .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func reviewValue(question: WordQuiz.Question, picked: String?) -> String {
        let result = picked == question.answer ? "正确" : "错误"
        guard showChinese else { return result }
        var parts = [result]
        if let picked, picked != question.answer {
            parts.append("所选词 \(picked)")
            if let gloss = quiz.gloss(for: picked), !gloss.isEmpty { parts.append(gloss) }
        }
        parts.append("正确词 \(question.answer)")
        if let gloss = quiz.gloss(for: question.answer), !gloss.isEmpty { parts.append(gloss) }
        return parts.joined(separator: "，")
    }

    private var bankTitle: some View {
        Text("候选词")
            .font(WordTheme.chinese(size: 16, relativeTo: .headline))
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("wordnet.quiz.bankTitle")
    }

    private var bankHint: some View {
        Text("左摇杆切题，右摇杆选词")
            .font(.caption)
            .foregroundStyle(theme.muted)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("wordnet.quiz.bankHint")
    }

    private var bankHeading: some View {
        HStack(alignment: .firstTextBaseline, spacing: 10) {
            bankTitle.fixedSize(horizontal: true, vertical: false)
            bankHint
        }
    }

    private var bankActions: some View {
        HStack(spacing: 6) {
            Button(action: quiz.clearAnswer) { WordButtonLabel("清空", key: "LB", theme: theme) }
                .buttonStyle(WordActionStyle(theme: theme))
                .accessibilityIdentifier("wordnet.quiz.clear")
                .disabled(!quiz.canClear)
            Button(action: quiz.confirmChoice) { WordButtonLabel("填入", key: "RB", theme: theme) }
                .buttonStyle(WordActionStyle(theme: theme))
                .accessibilityIdentifier("wordnet.quiz.fill")
        }
    }

    @ViewBuilder private var bankHeader: some View {
        if quiz.isSubmitted {
            bankTitle
        } else {
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) {
                    bankHeading
                    Spacer(minLength: 12)
                    bankActions
                }
                VStack(alignment: .leading, spacing: 4) {
                    ViewThatFits(in: .horizontal) {
                        bankHeading
                        VStack(alignment: .leading, spacing: 3) {
                            bankTitle
                            bankHint
                        }
                    }
                    bankActions.frame(maxWidth: .infinity, alignment: .trailing)
                }
            }
        }
    }

    private func wordBank(columns: Int, compactHeight: Bool) -> some View {
        VStack(alignment: .leading, spacing: 8) {
            bankHeader
            LazyVGrid(columns: Array(repeating: GridItem(.flexible(), spacing: 6), count: columns), spacing: 6) {
                ForEach(quiz.choices.indices, id: \.self) { index in
                    choiceButton(index: index)
                        .id(WordQuiz.Selection.choice(index))
                }
            }
        }
        .padding(.horizontal, 12)
        .padding(.vertical, compactHeight ? 6 : 12)
        .background(theme.well)
    }

    private func choiceButton(index: Int) -> some View {
        let choice = quiz.choices[index]
        let selected = index == quiz.selectedChoice && (!quiz.isSubmitted || quiz.reviewingChoices)
        let usedBy = quiz.isSubmitted ? nil : quiz.answers.firstIndex(of: choice.word)
        let marked = quiz.isSubmitted && isMarked(baseID: choice.baseID)
        return Button {
            if quiz.isSubmitted { quiz.reviewChoice(index) }
            else { quiz.fillChoice(index) }
        } label: {
            choiceLabel(index: index, selected: selected, used: usedBy != nil, marked: marked)
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(marked ? "已标记" : "")
        .accessibilityHint(quiz.isSubmitted ? "选中此词" : (usedBy.map { "已填入第 \($0 + 1) 句，可移到其他句。" } ?? "填入当前句"))
        .accessibilityIdentifier("wordnet.quiz.choice.\(index)")
        .accessibilityFocused($focusedItem, equals: .choice(index))
    }

    private func isMarked(baseID: Int) -> Bool {
        guard let word = session.library.headword(baseID)?.word else { return false }
        return session.isMarked(word)
    }

    private func choiceLabel(index: Int, selected: Bool, used: Bool, marked: Bool) -> some View {
        let choice = quiz.choices[index]
        let usedAndSelected = used && selected
        let usedInk = usedAndSelected ? quizColor(0x70492e, 0xf4d1a8) : theme.muted
        let ink = used ? usedInk : theme.ink
        let border = usedAndSelected ? quizColor(0xb7825a, 0xba8d67) : selected ? theme.jade : theme.rule
        let surface = usedAndSelected ? quizColor(0xf7e4ce, 0x523c2b)
            : selected ? theme.selection : used ? theme.well : theme.card
        return VStack(spacing: 3) {
            Text(verbatim: choice.word)
                .font(WordTheme.english(size: 19, relativeTo: .headline))
                .lineLimit(1)
                .minimumScaleFactor(0.6)
            if showChinese && !choice.gloss.isEmpty {
                Text(verbatim: choice.gloss)
                    .font(WordTheme.chinese(size: 13, relativeTo: .footnote))
                    .foregroundStyle(used ? ink : theme.translation)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .foregroundStyle(ink)
        .padding(6)
        .frame(maxWidth: .infinity, minHeight: 42)
        .background(marked ? theme.markFill : surface, in: RoundedRectangle(cornerRadius: 7))
        .overlay {
            RoundedRectangle(cornerRadius: 7)
                .strokeBorder(border,
                              style: StrokeStyle(lineWidth: selected ? 2 : 1, dash: used && !selected ? [4, 3] : []))
        }
    }

    private func quizColor(_ light: UInt32, _ dark: UInt32) -> Color {
        let value = session.isDark ? dark : light
        return Color(red: Double(value >> 16) / 255, green: Double((value >> 8) & 255) / 255,
                     blue: Double(value & 255) / 255)
    }

    private var footer: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 8) {
                chineseButton
                Spacer(minLength: 8)
                if quiz.isSubmitted {
                    reviewActions
                    Spacer(minLength: 8)
                }
                actionButtons
            }
            WordWrap(itemSpacing: 5) {
                chineseButton
                if quiz.isSubmitted { reviewActions }
                actionButtons
            }
        }
    }

    @ViewBuilder private var reviewActions: some View {
        Button(action: openDetails) { WordButtonLabel("详情", key: "A", theme: theme) }
            .buttonStyle(WordActionStyle(theme: theme))
            .accessibilityLabel("查看 \(reviewWord) 的详情")
            .accessibilityIdentifier("wordnet.quiz.details")
        WordMarkButton(session: session, marked: quiz.selectedReviewBaseID.map { isMarked(baseID: $0) } ?? false)
            .accessibilityIdentifier("wordnet.quiz.mark")
        speechButtons.speechButton
        speechButtons.rateControls
    }

    private var reviewWord: String {
        quiz.reviewingChoices ? quiz.choices[quiz.selectedChoice].word : quiz.questions[quiz.selectedQuestion].answer
    }

    private func openDetails() {
        guard let id = quiz.selectedReviewBaseID else { return }
        session.openQuizDetails(baseID: id)
    }

    private var chineseButton: some View {
        Button(action: toggleChinese) { WordButtonLabel("中文", key: "X", theme: theme) }
            .buttonStyle(WordActionStyle(theme: theme, active: showChinese))
            .accessibilityValue(showChinese ? "显示" : "隐藏")
            .accessibilityAddTraits(showChinese ? .isSelected : [])
            .accessibilityIdentifier("wordnet.quiz.chinese")
    }

    private func toggleChinese() {
        if quiz.isSubmitted { session.showChinese.toggle() }
        else { showAnswerChinese.toggle() }
    }

    private var actionButtons: some View {
        let action: (title: String, identifier: String)
        if quiz.isSubmitted {
            action = quiz.passed ? ("继续探索", "continue") : ("重试", "retry")
        } else {
            action = ("提交", "submit")
        }
        return Button(action: advance) {
            WordButtonLabel(action.title, key: "长按 Y", theme: theme, reserving: ["提交", "继续探索", "重试"])
        }
        .buttonStyle(WordActionStyle(theme: theme, accent: true, holdProgress: session.advanceHoldProgress))
        .accessibilityIdentifier("wordnet.quiz.\(action.identifier)")
    }

    private var speechButtons: WordSpeechControls {
        WordSpeechControls(session: session, text: quiz.speechText ?? "", buttonLabel: "朗读",
                           speechAccessibilityLabel: quiz.reviewingChoices ? "朗读 \(reviewWord)" : "朗读第 \(quiz.selectedQuestion + 1) 句",
                           speechIdentifier: "wordnet.quiz.speech")
    }

    private func advance() {
        if !quiz.isSubmitted { quiz.submit() }
        else if quiz.passed { session.finishRound() }
        else { session.startQuiz() }
    }

    private func speakSelection() {
        if let text = quiz.speechText { session.speak(text) }
    }

    private func handle(_ control: WordControl, columns: Int) {
        switch control {
        case let .move(dx, dy):
            if quiz.isSubmitted { quiz.moveReview(dx: dx.signum(), dy: dy.signum(), columns: columns) }
            else { quiz.moveQuestion(dy.signum()) }
        case .choice(let dx, let dy): quiz.moveChoice(dx: dx.signum(), dy: dy.signum(), columns: columns)
        case .confirm: openDetails()
        case .fill: quiz.confirmChoice()
        case .clear: quiz.clearAnswer()
        case .advance: advance()
        case .speak: speakSelection()
        case .toggleChinese: toggleChinese()
        default: break
        }
    }
}

struct StudyPanel: ViewModifier {
    let theme: WordTheme

    func body(content: Content) -> some View {
        let shape = RoundedRectangle(cornerRadius: 11)
        content
            .background {
                RadialGradient(colors: [theme.glow, theme.card], center: .top, startRadius: 0, endRadius: 560)
            }
            .clipShape(shape)
            .overlay { shape.strokeBorder(theme.rule).allowsHitTesting(false) }
            .shadow(color: theme.ink.opacity(0.12), radius: 12, y: 6)
    }
}
