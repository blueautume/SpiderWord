import SwiftUI

struct WordHeader: View {
    @ObservedObject var session: StudySession

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var showsGraphActions: Bool {
        session.screen == .graph && session.detailID == nil && !session.ready
    }

    var body: some View {
        ViewThatFits(in: .horizontal) {
            headerRow(compact: false)
            headerRow(compact: true)
            VStack(alignment: .leading, spacing: 4) {
                identity
                headerActions(compact: true)
            }
        }
    }

    private func headerRow(compact: Bool) -> some View {
        HStack(spacing: 10) {
            identity
            Spacer(minLength: 0)
            headerActions(compact: compact)
                .fixedSize(horizontal: true, vertical: false)
        }
    }

    private var identity: some View {
        Button(action: session.goHome) {
            HStack(spacing: 9.6) {
                Canvas { context, size in
                    let points = [(0.28, 0.28), (0.72, 0.28), (0.50, 0.50), (0.28, 0.72), (0.72, 0.72)]
                        .map { CGPoint(x: $0.0 * size.width, y: $0.1 * size.height) }
                    var paths = Path()
                    paths.move(to: points[0])
                    paths.addLine(to: points[4])
                    paths.move(to: points[1])
                    paths.addLine(to: points[3])
                    context.stroke(paths, with: .color(theme.stampInk), lineWidth: 1)
                    for (index, point) in points.enumerated() {
                        let radius: CGFloat = index == 2 ? 2.4 : 1.6
                        let dot = CGRect(x: point.x - radius, y: point.y - radius, width: 2 * radius, height: 2 * radius)
                        context.fill(Path(ellipseIn: dot), with: .color(theme.stampInk))
                    }
                }
                .frame(width: 32, height: 32)
                .background(theme.stamp, in: RoundedRectangle(cornerRadius: 4.5))
                .overlay {
                    RoundedRectangle(cornerRadius: 4.5)
                        .strokeBorder(theme.color(0x8c3d32, 0xab6b54), lineWidth: 1)
                    RoundedRectangle(cornerRadius: 4)
                        .strokeBorder(theme.color(0xdb9b6a, 0xd6a17d).opacity(0.47), lineWidth: 2)
                        .padding(1)
                }
                .rotationEffect(.degrees(-4))
                .accessibilityHidden(true)

                Text("词网")
                    .font(WordTheme.chinese(size: 24.8, relativeTo: .title2))
                    .tracking(1.8)
                    .foregroundStyle(theme.ink)
                    .fixedSize()
            }
            .frame(minHeight: 44)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityLabel("词网首页")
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

            Button("深色") { session.isDark.toggle() }
                .buttonStyle(WordActionStyle(theme: theme, active: session.isDark))
                .accessibilityLabel("深色主题")
                .accessibilityAddTraits(session.isDark ? .isSelected : [])
                .accessibilityIdentifier("wordnet.theme")

            Button {
                session.isFullscreen.toggle()
            } label: {
                FullScreenGlyph()
                    .stroke(lineWidth: 1.4)
                    .frame(width: 15, height: 15)
            }
            .buttonStyle(WordActionStyle(theme: theme, kind: .icon))
            .accessibilityLabel(session.isFullscreen ? "退出全屏" : "全屏")
            .accessibilityAddTraits(session.isFullscreen ? .isSelected : [])
            .accessibilityIdentifier("wordnet.fullscreen")

            Button {
                session.isShowingSources.toggle()
            } label: {
                HStack(spacing: 3) {
                    Image(systemName: session.isShowingSources ? "chevron.down" : "chevron.right")
                        .font(.system(size: 7, weight: .semibold))
                    Text("来源")
                        .font(.system(size: 12.5))
                }
                .foregroundStyle(theme.muted)
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityLabel("数据来源")
            .accessibilityIdentifier("wordnet.sources")
            .popover(isPresented: $session.isShowingSources, attachmentAnchor: .rect(.bounds), arrowEdge: .top) {
                WordSourcePopover(session: session)
                    .presentationCompactAdaptation(.popover)
            }
        }
    }
}

private struct FullScreenGlyph: Shape {
    func path(in rect: CGRect) -> Path {
        let near: CGFloat = 0.75
        let side: CGFloat = 4.4
        var path = Path()
        for (x, dx) in [(near, 1.0), (rect.width - near, -1.0)] {
            for (y, dy) in [(near, 1.0), (rect.height - near, -1.0)] {
                path.move(to: CGPoint(x: x, y: y + dy * side))
                path.addLine(to: CGPoint(x: x, y: y))
                path.addLine(to: CGPoint(x: x + dx * side, y: y))
            }
        }
        return path
    }
}

private struct WordSourcePopover: View {
    @ObservedObject var session: StudySession
    @State private var stats = ""

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 8) {
                Text("词表来自 Paul Nation 的 BNC/COCA 代表词，采用 [CC BY-SA 4.0](https://creativecommons.org/licenses/by-sa/4.0/)。[词表来源](https://www.wgtn.ac.nz/lals/resources/paul-nations-resources/vocabulary-lists)")
                Text("词性分类采用 ECDICT、Open English WordNet、Wiktionary 等词典资料。中文简释优先显示对应词性的义项，缺失时使用原词表的通用简释。")
                Text("联想强度沿用按拼写采样的模型数据，再按词性分组。候选来自 [LLM World of Words](https://github.com/LLMWorldOfWords/LWOW)、[Linguabase](https://www.linguabase.org/) 和补全数据，少量位置采用两步间接联想。")
                Text("词义与音标主要来自 [ECDICT](https://github.com/skywind3000/ECDICT)。")
                Text("例句部分由本项目编写，其余参考 [Tatoeba（CC BY 2.0 FR）](https://tatoeba.org/en/downloads) 和 [Open English WordNet（CC BY 4.0）](https://en-word.net/downloads)。词族参考 BNC/COCA 词族和 Open English WordNet。词源参考 [DBnary](https://kaiko.getalp.org/about-dbnary/download/) 和 [Wiktionary（CC BY-SA）](https://en.wiktionary.org/)。美式发音参考 [CMUdict](https://github.com/cmusphinx/cmudict)。")
                Text("部分例句使用 [Argos Translate](https://www.argosopentech.com/argospm/index/) 本地补译。校订后的非字面译法会在例句下附注。")
                Text("朗读使用 iOS 系统英语语音。")
                if !stats.isEmpty { Text(stats).monospacedDigit() }
                DisclosureGroup("数据归属与许可证") {
                    Text(session.library.credits)
                        .padding(.top, 5)
                        .textSelection(.enabled)
                }
            }
            .font(.system(size: 12.5))
            .foregroundStyle(theme.muted)
            .tint(theme.jade)
            .frame(maxWidth: .infinity, alignment: .leading)
            .padding(13)
        }
        .frame(idealWidth: 320, maxWidth: 320, idealHeight: 338, maxHeight: 410)
        .presentationBackground(theme.sourcePanel)
        .task {
            let library = session.library
            stats = await Task.detached(priority: .utility) {
                var counts: [WordEdgeSource: Int] = [:]
                for node in library.nodes {
                    for direction in WordDirection.allCases {
                        for edge in library.edges(from: node.id, direction: direction) {
                            if let edge { counts[edge.source, default: 0] += 1 }
                        }
                    }
                }
                let sources: [WordEdgeSource] = [.observed, .estimated, .related]
                return sources.map { "\($0.label) \((counts[$0] ?? 0).formatted()) 条" }.joined(separator: " · ")
            }.value
        }
    }
}

struct WordToolbar: View {
    @ObservedObject var session: StudySession
    var detailSpeechText: String? = nil

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var isDetail: Bool { detailSpeechText != nil }
    private var fromTrail: Bool { isDetail && session.screen == .trail }
    private var speechLabel: String {
        guard isDetail else { return "朗读 \(session.current.word)" }
        if session.detailSelection.category == .pronunciation,
           let node = session.detailID.flatMap(session.library.node) { return "朗读 \(node.word)" }
        return "朗读所选条目"
    }
    private var speech: WordSpeechControls {
        WordSpeechControls(session: session, text: detailSpeechText ?? session.current.word, speechAccessibilityLabel: speechLabel)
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

            if session.ready && !fromTrail {
                Button(action: session.openTrail) {
                    WordButtonLabel("查看词链", key: "长按 Y", theme: theme)
                }
                .buttonStyle(WordActionStyle(theme: theme, accent: true, holdProgress: session.advanceHoldProgress))
                .accessibilityIdentifier("wordnet.review")
            }

            Button {
                session.detailID = isDetail ? nil : session.current.id
            } label: {
                WordButtonLabel(isDetail ? (fromTrail ? "返回词链" : "返回词网") : "详情", key: "A", theme: theme)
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

            speech.speechButton
            speech.rateControls
        }
    }

    private var directionPicker: some View {
        HStack(spacing: 2) {
            WordKeyCap("LB", theme: theme)
                .padding(.leading, 6)
                .padding(.trailing, 1.5)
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
        WordWrap(itemSpacing: 12.8) {
            if isDetail {
                Text("左摇杆 ↕\u{FE0E} 选条目 · ↔\u{FE0E} 切换")
                    .font(.system(size: 12.8))
            } else {
                Text(session.studyStatus ?? "本段 \(session.visited.count) / \(StudySession.batch) 词")
                    .monospacedDigit()
                    .accessibilityIdentifier("wordnet.progress")
                if !session.ready {
                    HStack(spacing: 10) {
                        HStack(spacing: 3) {
                            Text("左摇杆 +")
                            WordKeyCap("A", theme: theme)
                            Text("前往")
                        }
                        Text("右摇杆 直达")
                    }
                    .font(.system(size: 12.8))
                }
            }
            HStack(spacing: 5.6) {
                Circle()
                    .fill(session.connected ? theme.stateOnline : theme.stateOffline)
                    .frame(width: 6.9, height: 6.9)
                    .accessibilityHidden(true)
                Text(session.connected ? "手柄已连接" : "等待手柄连接")
                    .accessibilityIdentifier("wordnet.controllerStatus")
            }
        }
        .font(.system(size: 12.2))
        .foregroundStyle(theme.muted)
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
            GraphCardSurface(theme: theme, center: true) {
                wordCard(session.current, center: true, viewport: viewport)
            }
            .accessibilityElement(children: .ignore)
            .accessibilityLabel(cardLabel(session.current))
            .accessibilityValue("BNC/COCA 第 \(session.current.band) 档")
            .accessibilityAddTraits(.isHeader)
            .accessibilityIdentifier("wordnet.current")
            .accessibilityFocused($currentWordFocused)
        } else if !session.ready, let edge = session.edges[slot], let node = session.library.node(edge.targetID) {
            Button { session.follow(slot) } label: {
                wordCard(node, center: false, viewport: viewport)
            }
            .buttonStyle(GraphBranchStyle(theme: theme, selected: session.selection == slot))
            .accessibilityLabel(cardLabel(node))
            .accessibilityHint(edgeHint(node, source: edge.source))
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

    private func edgeHint(_ node: WordNode, source: WordEdgeSource) -> String {
        let path = session.direction == .incoming ? "\(node.word) → \(session.current.word)" : "\(session.current.word) → \(node.word)"
        return "\(path) · \(source.label)"
    }

    private enum BoardPhase: CaseIterable {
        case resting, switching, settled
    }
}

private struct GraphBranchStyle: ButtonStyle {
    let theme: WordTheme
    let selected: Bool

    func makeBody(configuration: Configuration) -> some View {
        GraphCardSurface(theme: theme, selected: selected, pressed: configuration.isPressed) {
            configuration.label
        }
    }
}

private struct GraphCardSurface<Content: View>: View {
    let theme: WordTheme
    var center = false
    var selected = false
    var pressed = false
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
