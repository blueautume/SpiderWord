import SwiftUI

struct WordHeader: View {
    @ObservedObject var session: StudySession

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var showsGraphActions: Bool {
        session.screen == .graph && session.detail == nil && !session.ready
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            headerRow(compact: false)
            headerRow(compact: true)
            VStack(alignment: .leading, spacing: 4) {
                identity(compact: false)
                headerActions(compact: true)
            }
        }
    }

    private func headerRow(compact: Bool) -> some View {
        HStack(spacing: 10) {
            identity(compact: compact)
            Spacer(minLength: 0)
            headerActions(compact: compact)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private func identity(compact: Bool) -> some View {
        Button(action: session.goHome) {
            HStack(spacing: 9.6) {
                Image(.brandMark)
                    .resizable()
                    .frame(width: 32, height: 32)
                    .clipShape(.rect(cornerRadius: 4.5))
                    .overlay {
                        RoundedRectangle(cornerRadius: 4.5)
                            .strokeBorder(theme.rule.opacity(0.62), lineWidth: 1)
                    }
                    .rotationEffect(.degrees(-4))
                    .accessibilityHidden(true)

                Text(verbatim: AppBrand.displayName)
                    .font(WordTheme.chinese(size: compact ? 20 : 24.8, relativeTo: .title2))
                    .tracking(compact ? 0 : 1.8)
                    .foregroundStyle(theme.ink)
                    .fixedSize()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("返回首页")
        .accessibilityIdentifier("wordnet.home")
        .fixedSize(horizontal: true, vertical: false)
    }

    private func headerActions(compact: Bool) -> some View {
        WordWrap(itemSpacing: 6) {
            if showsGraphActions {
                Button {
                    session.isSearching = true
                } label: {
                    HStack(spacing: 7) {
                        Image(systemName: "magnifyingglass")
                            .font(.system(size: 13, weight: .medium))
                        if !compact { Text("找词") }
                    }
                }
                .buttonStyle(WordActionStyle(theme: theme, kind: compact ? .icon : .regular))
                .accessibilityLabel("找词")
                .accessibilityIdentifier("wordnet.search")

                Button(action: session.randomStart) {
                    if compact { WordKeyCap("长按 Y", theme: theme) }
                    else { WordButtonLabel("随机起点", key: "长按 Y", theme: theme) }
                }
                .buttonStyle(WordActionStyle(theme: theme, holdProgress: session.advanceHoldProgress,
                                            kind: compact ? .icon : .regular))
                .accessibilityLabel("随机起点")
                .accessibilityIdentifier("wordnet.random")
            }

            if (session.screen == .graph && session.detail == nil) || session.vocabulary != nil {
                let testing = session.vocabulary != nil
                let label = testing ? "退出测试" : "词汇量测试"
                Button {
                    if testing { session.exitVocabulary() } else { session.openVocabulary() }
                } label: {
                    HStack(spacing: 6) {
                        Image(systemName: testing ? "xmark" : "chart.bar.xaxis")
                        if !compact { Text(label) }
                    }
                }
                .buttonStyle(WordActionStyle(theme: theme, holdProgress: session.menuHoldProgress,
                                             kind: compact ? .icon : .regular))
                .accessibilityLabel(label)
                .accessibilityIdentifier(testing ? "wordnet.vocabulary.exit" : "wordnet.vocabulary.open")
                .help(testing ? "退出词汇量测试 (Esc)" : "词汇量测试 (V)")
            }

            Button { session.isDark.toggle() } label: {
                if compact { Image(systemName: session.isDark ? "sun.max" : "moon") }
                else { Text("深色") }
            }
                .buttonStyle(WordActionStyle(theme: theme, active: session.isDark, kind: compact ? .icon : .regular))
                .accessibilityLabel("深色主题")
                .accessibilityAddTraits(session.isDark ? .isSelected : [])
                .accessibilityIdentifier("wordnet.theme")
        }
    }
}

struct WordToolbar: View {
    @ObservedObject var session: StudySession
    var detailSpeechText: String? = nil

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var isDetail: Bool { detailSpeechText != nil }
    private var detailActionLabel: String {
        guard isDetail else { return session.graphTarget.id == session.current.id ? "详情" : "前往" }
        switch session.screen {
        case .graph: return "返回词网"
        case .trail: return "返回词链"
        case .quiz, .vocabulary, .vocabularyHistory: return "返回结果"
        }
    }
    private var speechLabel: String {
        guard isDetail else { return "朗读 \(session.graphTarget.word)" }
        if session.detailSelection.category == .pronunciation,
           let node = session.detail { return "朗读 \(node.word)" }
        return "朗读所选条目"
    }
    private var speech: WordSpeechControls {
        WordSpeechControls(session: session, text: detailSpeechText ?? session.graphTarget.word, speechAccessibilityLabel: speechLabel)
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 12) {
                actions.fixedSize(horizontal: true, vertical: false)
                Spacer(minLength: 0)
                metadata.fixedSize(horizontal: true, vertical: false)
            }
            VStack(alignment: .leading, spacing: 4) {
                actions.frame(maxWidth: .infinity, alignment: .leading)
                metadata.frame(maxWidth: .infinity, alignment: .trailing)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("操作")
        .zIndex(4)
    }

    private var actions: some View {
        WordWrap(itemSpacing: 7.5) {
            if !isDetail && !session.ready {
                directionPicker
                Button(action: session.back) {
                    WordButtonLabel("回退", key: "B", theme: theme)
                }
                .buttonStyle(WordActionStyle(theme: theme))
                .disabled(!session.canGoBack)
                .accessibilityIdentifier("wordnet.back")
            }

            if session.ready && session.screen == .graph {
                Button(action: session.openTrail) {
                    WordButtonLabel("查看词链", key: "长按 Y", theme: theme)
                }
                .buttonStyle(WordActionStyle(theme: theme, accent: true, holdProgress: session.advanceHoldProgress))
                .accessibilityIdentifier("wordnet.review")
            }

            Button {
                session.handle(.confirm)
            } label: {
                WordButtonLabel(detailActionLabel, key: "A", theme: theme,
                                reserving: ["详情", "前往", "返回词网", "返回词链", "返回结果"])
            }
            .buttonStyle(WordActionStyle(theme: theme, active: isDetail))
            .accessibilityAddTraits(isDetail ? .isSelected : [])
            .accessibilityIdentifier(isDetail ? "wordnet.detailDone" : "wordnet.details")

            Button {
                session.showChinese.toggle()
            } label: {
                WordButtonLabel("中文", key: "X", theme: theme)
            }
            .buttonStyle(WordActionStyle(theme: theme, active: session.showChinese))
            .accessibilityAddTraits(session.showChinese ? .isSelected : [])
            .accessibilityValue(session.showChinese ? "显示" : "隐藏")
            .accessibilityIdentifier("wordnet.chinese")

            let markTarget = session.detail?.word ?? session.graphTarget.word
            WordMarkButton(session: session, marked: session.isMarked(markTarget))
            speech.speechButton
            speech.rateControls
        }
    }

    private var directionPicker: some View {
        HStack(spacing: 2) {
            Button { session.handle(.clear) } label: {
                WordKeyCap("LB", theme: theme)
                    .frame(minWidth: 32, minHeight: 44)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("切换联想方向")
            .accessibilityIdentifier("wordnet.direction.toggle")
            ForEach(WordDirection.allCases, id: \.self) { direction in
                Button(direction.label) { session.setDirection(direction) }
                    .buttonStyle(WordActionStyle(theme: theme, active: direction == session.direction, kind: .mode))
                    .accessibilityAddTraits(direction == session.direction ? .isSelected : [])
                    .accessibilityIdentifier("wordnet.direction.\(direction.rawValue)")
            }
            .padding(.trailing, 2)
        }
        .background {
            RoundedRectangle(cornerRadius: 5.7)
                .fill(theme.modeBackground)
                .frame(height: 39)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 5.7)
                .strokeBorder(theme.modeBorder, lineWidth: 1)
                .frame(height: 39)
                .allowsHitTesting(false)
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("联想方向")
    }

    private var metadata: some View {
        WordWrap(itemSpacing: 10) {
            if isDetail {
                Text("左摇杆选条目、切分类")
            } else {
                progress
                if !session.ready { Text("左摇杆选词") }
            }
            controllerStatus
        }
        .font(.caption)
        .foregroundStyle(theme.muted)
    }

    private var progress: some View {
        let label = session.studyStatus ?? "本段 \(session.visited.count) / \(StudySession.batch) 词"
        return ReservedWidthText(title: label, alternatives: ["本段 \(StudySession.batch) / \(StudySession.batch) 词"])
            .font(.system(size: 12.2).monospacedDigit())
            .foregroundStyle(theme.muted)
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(label)
            .accessibilityIdentifier("wordnet.progress")
    }

    private var controllerStatus: some View {
        HStack(spacing: 5.6) {
            Circle()
                .fill(session.connected ? theme.stateOnline : theme.stateOffline)
                .frame(width: 6.9, height: 6.9)
                .accessibilityHidden(true)
            Text(session.connected ? "手柄已连接" : "手柄未连接")
                .font(.system(size: 12.2))
                .foregroundStyle(theme.muted)
                .accessibilityIdentifier("wordnet.controllerStatus")
        }
    }

}

struct ExplorerView: View {
    @ObservedObject var session: StudySession
    var viewportSize: CGSize? = nil
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @AccessibilityFocusState(for: .voiceOver) private var currentWordFocused: Bool

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }

    var body: some View {
        GeometryReader { geometry in
            let size = geometry.size
            let viewport = viewportSize ?? size
            let unit = min(viewport.width, viewport.height)
            let gap = min(16.6, max(6.1, unit * 0.0138))
            let cardWidth = max(0, (size.width - 2 * gap) / 3)
            let cardHeight = max(44, (size.height - 2 * gap) / 3)
            let board = graphGrid(cardWidth: cardWidth, cardHeight: cardHeight, gap: gap, viewport: viewport)
            if size.height < cardHeight * 3 + 2 * gap - 0.5 {
                ScrollView { board }
            } else {
                board
            }
        }
        .phaseAnimator(BoardPhase.allCases, trigger: session.current.id) { content, phase in
            content.opacity(!reduceMotion && phase == .switching ? 0.64 : 1)
        } animation: { phase in
            !reduceMotion && phase == .settled ? .easeOut(duration: 0.18) : nil
        }
        .task {
            await Task.yield()
            currentWordFocused = true
        }
        .onChange(of: session.current.id) { currentWordFocused = true }
    }

    private func graphGrid(cardWidth: CGFloat, cardHeight: CGFloat, gap: CGFloat, viewport: CGSize) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.fixed(cardWidth), spacing: gap), count: 3), spacing: gap) {
            // The relation scores map to the original compass slots.
            ForEach([4, 0, 5, 2, 8, 3, 7, 1, 6], id: \.self) { slot in
                graphCell(slot, viewport: viewport)
                    .frame(width: cardWidth, height: cardHeight)
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("联想词网")
        .accessibilityHint(session.direction == .incoming ? "哪些词最容易让人想到当前词" : "看到当前词，最容易联想到哪些词")
    }

    @ViewBuilder private func graphCell(_ slot: Int, viewport: CGSize) -> some View {
        if slot == 8 {
            Button { session.detail = DetailWord(session.current) } label: {
                wordCard(session.current, center: true, viewport: viewport)
            }
            .buttonStyle(GraphBranchStyle(theme: theme, selected: false, center: true, marked: session.isMarked(session.current.word)))
            #if os(iOS)
            .accessibilityElement(children: .ignore)
            #endif
            .accessibilityLabel(cardLabel(session.current))
            .accessibilityValue(session.isMarked(session.current.word) ? "已标记" : "")
            .accessibilityHint("打开单词详情")
            .accessibilityAddTraits([.isHeader, .isButton])
            .accessibilityIdentifier("wordnet.current")
            .accessibilityFocused($currentWordFocused)
        } else if !session.ready, let edge = session.edges[slot], let node = session.library.node(edge.targetID) {
            Button { session.follow(slot) } label: {
                wordCard(node, center: false, viewport: viewport)
            }
            .buttonStyle(GraphBranchStyle(theme: theme, selected: session.selection == slot, marked: session.isMarked(node.word)))
            .accessibilityLabel(cardLabel(node))
            .accessibilityValue(session.isMarked(node.word) ? "已标记" : "")
            .accessibilityHint(edgeHint(node))
            .accessibilityAddTraits(session.selection == slot ? .isSelected : [])
            .accessibilityIdentifier("wordnet.branch.\(slot)")
        } else {
            GraphCardSurface(theme: theme, interactive: false) {
                Color.clear
            }
            .accessibilityHidden(true)
        }
    }

    private func wordCard(_ node: WordNode, center: Bool, viewport: CGSize) -> some View {
        let width = viewport.width
        let height = viewport.height
        let unit = min(width, height)
        let englishSize = wordSize(center: center, width: width, height: height)
        let chineseSize = center ? min(17.6, max(14.1, width * 0.013))
            : min(15.7, max(12.2, width * 0.0122))
        let padding = width <= 680 ? 4.8 : min(13.4, max(4.5, unit * 0.012))
        return VStack(spacing: height <= 550 ? 1.9 : min(7.5, max(2.9, unit * 0.008))) {
            Text(verbatim: node.word)
                .font(WordTheme.english(size: englishSize, relativeTo: center ? .largeTitle : .title3))
                .tracking(englishSize * (center ? -0.032 : -0.018))
                .lineLimit(1)
                .minimumScaleFactor(0.25)
            if session.showChinese, !node.gloss.isEmpty {
                Text(verbatim: node.gloss)
                    .font(.custom(center ? "STSongti-SC-Bold" : "STSongti-SC-Regular",
                                  size: height <= 550 || width <= 680 && !center ? 11.8 : chineseSize, relativeTo: .body))
                    .foregroundStyle(center ? theme.translation : theme.color(0x665e4e, 0xc3cbb7))
                    .lineLimit(2)
                    .minimumScaleFactor(0.75)
            }
        }
        .multilineTextAlignment(.center)
        .padding(.horizontal, padding)
        .padding(.vertical, height <= 550 ? 2.7 : padding)
        .frame(maxWidth: .infinity, maxHeight: .infinity)
        .contentShape(Rectangle())
    }

    private func wordSize(center: Bool, width: CGFloat, height: CGFloat) -> CGFloat {
        if height <= 550 {
            return center ? min(34.4, max(17.3, height * 0.049)) : min(30.4, max(14.4, height * 0.043))
        }
        if center { return min(65.6, max(23.2, width * 0.04)) }
        if width <= 680 { return min(21.6, max(15.2, width * 0.0285)) }
        return min(42.4, max(16, width * 0.0248))
    }

    private func cardLabel(_ node: WordNode) -> String {
        session.showChinese && !node.gloss.isEmpty ? "\(node.word)，\(node.gloss)" : node.word
    }

    private func edgeHint(_ node: WordNode) -> String {
        session.direction == .incoming ? "\(node.word) → \(session.current.word)" : "\(session.current.word) → \(node.word)"
    }

    private enum BoardPhase: CaseIterable {
        case resting, switching, settled
    }
}

private struct GraphBranchStyle: ButtonStyle {
    let theme: WordTheme
    let selected: Bool
    var center = false
    let marked: Bool

    func makeBody(configuration: Configuration) -> some View {
        GraphCardSurface(theme: theme, center: center, selected: selected, pressed: configuration.isPressed, marked: marked) {
            configuration.label
        }
    }
}

private struct GraphCardSurface<Content: View>: View {
    let theme: WordTheme
    var center = false
    var selected = false
    var pressed = false
    var marked = false
    var interactive = true
    @ViewBuilder var content: Content
    @Environment(\.isFocused) private var isFocused
    @State private var isHovered = false

    private var shape: UnevenRoundedRectangle {
        if center {
            UnevenRoundedRectangle(topLeadingRadius: 9.9, bottomLeadingRadius: 7.4, bottomTrailingRadius: 10.9, topTrailingRadius: 7.7)
        } else {
            UnevenRoundedRectangle(topLeadingRadius: 5.9, bottomLeadingRadius: 4.6, bottomTrailingRadius: 6.2, topTrailingRadius: 5.0)
        }
    }

    private var branchPalette: (fill: Color, stroke: Color, ink: Color) {
        if selected || pressed {
            return (theme.selection, theme.color(0x5c8874, 0x7e9a81), theme.color(0x2f4c3f, 0xe5decc))
        }
        if isHovered {
            return (theme.color(0xf7faee, 0x323830), theme.color(0x8ca794, 0x7e9a81), theme.color(0x2f4e40, 0xe5decc))
        }
        let fill = theme.isDark ? theme.card : theme.color(0xfffbed, 0).opacity(0.95)
        let stroke = theme.isDark ? theme.rule : theme.color(0xad9d7b, 0).opacity(0.65)
        return (fill, stroke, theme.ink)
    }

    var body: some View {
        content
            .background { if marked { shape.fill(theme.markWash) } }
            .foregroundStyle(center ? theme.color(0x282e24, 0xe5decc) : branchPalette.ink)
            .background {
                if center {
                    EllipticalGradient(colors: [theme.color(0xf9f8e8, 0x3a4538), theme.color(0xf4eedc, 0x2e392f)],
                                       center: UnitPoint(x: 0.48, y: 0), endRadiusFraction: 0.90)
                        .clipShape(shape)
                } else {
                    shape.fill(branchPalette.fill)
                }
            }
            .overlay { shape.strokeBorder(center ? theme.color(0x698975, 0x7e9a81) : branchPalette.stroke, lineWidth: 1) }
            .overlay {
                if center {
                    shape.inset(by: 1).strokeBorder(theme.color(0xfffaed, 0x8fa689).opacity(theme.isDark ? 0.14 : 0.52), lineWidth: 3)
                } else if selected {
                    shape.inset(by: 1).strokeBorder(theme.color(0xfbfff3, 0xa9c5a3).opacity(theme.isDark ? 0.15 : 0.47), lineWidth: 2)
                }
            }
            .overlay {
                if interactive && !center && isFocused {
                    shape.inset(by: -3).stroke(theme.jade, lineWidth: 2)
                }
            }
            .shadow(color: theme.color(center ? 0x776b45 : 0x8a724d, 0x12160f).opacity(theme.isDark ? 0.31 : center ? 0.19 : 0.13),
                    radius: center ? 13 : selected ? 7 : 4, y: center ? 8.3 : selected ? 4 : 2.6)
            .onHover { if interactive && !center { isHovered = $0 } }
    }
}
