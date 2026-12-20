import SwiftUI

struct WordSearchView: View {
    @ObservedObject var session: StudySession
    @State private var query = ""
    @State private var selection = 0
    @State private var keySelection = 0
    @State private var inputMode = InputMode.system
    @State private var hoveredID: Int?
    @State private var contentHeight: CGFloat = 240
    @FocusState private var searchFocused: Bool

    private enum InputMode {
        case system, letters, results
    }
    private static let keys = Array("abcdefghijklmnopqrstuvwxyz'-")
    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var results: [WordNode] {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? session.searchSuggestions : session.library.search(query)
    }

    var body: some View {
        GeometryReader { geometry in
            let width = min(480, geometry.size.width * 0.92)
            let top = min(104, geometry.size.height * (geometry.size.height < 420 ? 0.025 : 0.12))
            let columns = width < 400 ? 7 : 10
            ZStack(alignment: .top) {
                (session.isDark ? Color.black.opacity(0.60) : Color.brown.opacity(0.22))
                    .ignoresSafeArea()
                    .onTapGesture { session.isSearching = false }
                    .accessibilityHidden(true)
                dialog(columns: columns)
                    .frame(width: width, height: min(contentHeight, max(44, geometry.size.height - top - 8)))
                    .background(theme.paper, in: RoundedRectangle(cornerRadius: 9))
                    .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(theme.rule).allowsHitTesting(false) }
                    .shadow(color: .black.opacity(0.16), radius: 22, y: 10)
                    .padding(.top, top)
            }
            .onReceive(session.controls) { command in
                switch command {
                case let .move(x, y): move(x: x, y: y, columns: columns)
                case .confirm: confirm()
                case .toggleChinese: deleteLetter()
                #if os(iOS)
                case .fill: toggleInputMode()
                #endif
                case .back: session.isSearching = false
                default: break
                }
            }
        }
        .foregroundStyle(theme.ink)
        .accessibilityAddTraits(.isModal)
        .tint(theme.jade)
        #if os(macOS)
        .task {
            await Task.yield()
            searchFocused = true
        }
        #else
        .onAppear {
            if session.connected { inputMode = .letters }
            else { searchFocused = true }
        }
        .onChange(of: searchFocused) { _, focused in
            if focused { inputMode = .system }
        }
        #endif
        .onChange(of: query) { selection = 0 }
        .onKeyPress(.upArrow) { performKeyAction { moveResult(-1) } }
        .onKeyPress(.downArrow) { performKeyAction { moveResult(1) } }
        .onKeyPress(.escape) { performKeyAction { session.isSearching = false } }
    }

    private func dialog(columns: Int) -> some View {
        let matches = results
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(alignment: .leading, spacing: 9) {
                    HStack {
                        Text("找词")
                            .font(WordTheme.chinese(size: 20, relativeTo: .headline))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        #if os(iOS)
                        Button { toggleInputMode() } label: {
                            WordButtonLabel(inputMode == .letters ? "选结果" : "字母盘", key: "RB", theme: theme,
                                            reserving: ["选结果", "字母盘"])
                        }
                        .buttonStyle(WordActionStyle(theme: theme, active: inputMode == .letters))
                        .accessibilityIdentifier("wordnet.searchInputMode")
                        #endif
                        Button { session.isSearching = false } label: {
                            HStack(spacing: 4) {
                                #if os(iOS)
                                WordKeyCap("B", theme: theme)
                                #endif
                                Image(systemName: "xmark")
                            }
                        }
                        .buttonStyle(WordActionStyle(theme: theme, kind: .icon))
                        .accessibilityLabel("关闭找词")
                        .accessibilityIdentifier("wordnet.searchClose")
                    }.id("header")

                    searchField
                    #if os(iOS)
                    if inputMode != .system {
                        if inputMode == .letters { letterGrid(columns: columns) }
                        WordWrap(itemSpacing: 5) {
                            Button(action: confirm) {
                                WordButtonLabel(inputMode == .letters ? "输入" : "前往", key: "A", theme: theme,
                                                reserving: ["输入", "前往"])
                            }
                            .buttonStyle(WordActionStyle(theme: theme))
                            .disabled(inputMode == .results && matches.isEmpty)
                            .accessibilityIdentifier("wordnet.searchConfirm")
                            Button(action: deleteLetter) {
                                WordButtonLabel("退格", key: "X", theme: theme)
                            }
                            .buttonStyle(WordActionStyle(theme: theme))
                            .disabled(query.isEmpty)
                            .accessibilityIdentifier("wordnet.searchDelete")
                        }
                    }
                    #endif

                    VStack(spacing: 5) {
                        ForEach(Array(matches.enumerated()), id: \.element.id) { index, node in
                            resultRow(node, selected: inputMode != .letters && index == selection)
                                .id(node.id)
                        }
                        if matches.isEmpty {
                            Text("词表里没有匹配项。")
                                .foregroundStyle(theme.muted)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(.vertical, 8)
                        }
                    }
                }
                .padding(14)
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { contentHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: selection) { _, next in
                if matches.indices.contains(next) { proxy.scrollTo(matches[next].id) }
            }
            .onChange(of: inputMode) { _, next in
                if next == .results, matches.indices.contains(selection) { proxy.scrollTo(matches[selection].id) }
                else { proxy.scrollTo("header", anchor: .top) }
            }
            .onChange(of: keySelection) { _, next in
                if inputMode == .letters { proxy.scrollTo("letter-\(next)") }
            }
        }
    }

    private var searchField: some View {
        HStack {
            TextField("输入英文单词", text: $query)
                .focused($searchFocused)
                #if os(iOS)
                .textInputAutocapitalization(.never)
                .keyboardType(.asciiCapable)
                .submitLabel(.search)
                #elseif os(macOS)
                .textFieldStyle(.plain)
                #endif
                .autocorrectionDisabled()
                .onSubmit(choose)
                .accessibilityIdentifier("wordnet.searchField")
            #if os(iOS)
            Button { query = "" } label: {
                Image(systemName: "xmark.circle.fill")
                    .foregroundStyle(theme.muted)
                    .frame(minWidth: 32, minHeight: 44)
            }
            .buttonStyle(.plain)
            .disabled(query.isEmpty)
            .opacity(query.isEmpty ? 0 : 1)
            .accessibilityLabel("清除搜索")
            .accessibilityHidden(query.isEmpty)
            #endif
        }
        .padding(.horizontal, 10)
        .frame(minHeight: 45)
        .background(theme.card, in: RoundedRectangle(cornerRadius: 5))
        .overlay {
            RoundedRectangle(cornerRadius: 5)
                .strokeBorder(searchFocused ? theme.jade : theme.rule)
                .allowsHitTesting(false)
        }
    }

    private func letterGrid(columns: Int) -> some View {
        LazyVGrid(columns: Array(repeating: GridItem(.flexible(minimum: 0), spacing: 3), count: columns), spacing: 3) {
            ForEach(Self.keys.indices, id: \.self) { index in
                let letter = String(Self.keys[index])
                Button {
                    keySelection = index
                    query.append(Self.keys[index])
                } label: {
                    Text(verbatim: letter)
                        .font(.system(.callout, design: .monospaced))
                        .frame(maxWidth: .infinity, minHeight: 38)
                        .background(keySelection == index ? theme.selection : theme.card, in: RoundedRectangle(cornerRadius: 4))
                        .overlay {
                            RoundedRectangle(cornerRadius: 4)
                                .strokeBorder(keySelection == index ? theme.jade : theme.rule.opacity(0.6))
                        }
                }
                .buttonStyle(.plain)
                .accessibilityLabel("输入 \(letter)")
                .accessibilityIdentifier("wordnet.searchKey.\(letter)")
                .accessibilityAddTraits(keySelection == index ? .isSelected : [])
                .id("letter-\(index)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("字母盘")
    }

    private func resultRow(_ node: WordNode, selected: Bool) -> some View {
        let highlight = selected || hoveredID == node.id
        let marked = session.isMarked(node.word)
        let summary = session.showChinese && !node.gloss.isEmpty
            ? (node.hasPartGloss ? node.gloss : "通用简释 · \(node.gloss)") : "第 \(node.band) 档"
        return Button { session.selectSearchResult(node.id) } label: {
            HStack(spacing: 7) {
                Text(node.word)
                    .font(WordTheme.english(size: 17, relativeTo: .headline))
                    .lineLimit(1)
                    .minimumScaleFactor(0.62)
                PartBadge(part: node.partOfSpeech, theme: theme)
                Spacer(minLength: 3)
                Text(summary)
                    .font(.footnote)
                    .foregroundStyle(theme.muted)
                    .multilineTextAlignment(.trailing)
                    .lineLimit(2)
            }
            .padding(.horizontal, 10)
            .padding(.vertical, 6)
            .frame(minHeight: 44)
            .foregroundStyle(highlight ? theme.jade : theme.ink)
            .background { if marked { RoundedRectangle(cornerRadius: 5).fill(theme.markWash) } }
            .background(highlight ? theme.selection : theme.card, in: RoundedRectangle(cornerRadius: 5))
            .overlay {
                RoundedRectangle(cornerRadius: 5).strokeBorder(highlight ? theme.jade.opacity(0.65) : theme.rule.opacity(0.6))
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .onHover { hovering in
            if hovering { hoveredID = node.id } else if hoveredID == node.id { hoveredID = nil }
        }
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityValue(marked ? "已标记" : "")
        .accessibilityIdentifier("wordnet.searchResult.\(node.id)")
    }

    private func toggleInputMode() {
        searchFocused = false
        inputMode = inputMode == .letters ? .results : .letters
    }

    private func deleteLetter() {
        if !query.isEmpty { query.removeLast() }
    }

    private func move(x: Int, y: Int, columns: Int) {
        guard inputMode == .letters else { moveResult(y); return }
        let last = Self.keys.count - 1
        let currentRow = keySelection / columns
        let row = min(max(0, currentRow + y), last / columns)
        let lastColumn = min(columns - 1, last - row * columns)
        let column = min(max(0, keySelection % columns + x), lastColumn)
        keySelection = row * columns + column
    }

    private func moveResult(_ offset: Int) {
        let count = results.count
        guard offset != 0, count > 0 else { return }
        selection = (selection + offset + count) % count
    }

    private func confirm() {
        if inputMode == .letters { query.append(Self.keys[keySelection]) }
        else { choose() }
    }

    private func choose() {
        let matches = results
        guard matches.indices.contains(selection) else { return }
        session.selectSearchResult(matches[selection].id)
    }
}
