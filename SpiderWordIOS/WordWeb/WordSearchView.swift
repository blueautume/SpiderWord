import SwiftUI

struct WordSearchView: View {
    @ObservedObject var session: StudySession
    @State private var query = ""
    @State private var selection = 0
    @State private var hoveredID: Int?
    @State private var resultsHeight: CGFloat = 48
    @FocusState private var searchFocused: Bool

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var results: [WordNode] {
        query.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? session.searchSuggestions : session.library.search(query)
    }

    var body: some View {
        GeometryReader { geometry in
            let top = min(104, geometry.size.height * 0.16)
            let maxHeight = max(44, geometry.size.height - top - 142)
            ZStack(alignment: .top) {
                (session.isDark ? Color.black.opacity(0.60) : Color.brown.opacity(0.22))
                    .ignoresSafeArea()

                VStack(alignment: .leading, spacing: 10) {
                    HStack {
                        Text("找词")
                            .font(WordTheme.chinese(size: 20, relativeTo: .headline))
                            .accessibilityAddTraits(.isHeader)
                        Spacer()
                        Button { session.isSearching = false } label: {
                            Image(systemName: "xmark")
                                .font(.body)
                                .frame(width: 32, height: 30)
                                .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(theme.rule) }
                                .frame(minWidth: 44, minHeight: 44)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        .accessibilityLabel("关闭")
                        .accessibilityIdentifier("wordnet.searchClose")
                    }
                    HStack {
                        TextField("输入英文单词", text: $query)
                            .focused($searchFocused)
                            .textInputAutocapitalization(.never)
                            .autocorrectionDisabled()
                            .keyboardType(.asciiCapable)
                            .submitLabel(.search)
                            .onSubmit(choose)
                            .accessibilityIdentifier("wordnet.searchField")
                        if !query.isEmpty {
                            Button { query = "" } label: {
                                Image(systemName: "xmark.circle.fill")
                                    .foregroundStyle(theme.muted)
                                    .frame(minWidth: 32, minHeight: 44)
                            }
                            .buttonStyle(.plain)
                            .accessibilityLabel("清除搜索")
                        }
                    }
                    .padding(.horizontal, 10)
                    .frame(minHeight: 45)
                    .background(theme.card, in: RoundedRectangle(cornerRadius: 5))
                    .overlay { RoundedRectangle(cornerRadius: 5).strokeBorder(searchFocused ? theme.jade : theme.rule) }

                    resultList
                        .frame(height: min(maxHeight, resultsHeight))
                }
                .padding(16)
                .foregroundStyle(theme.ink)
                .background(theme.paper, in: RoundedRectangle(cornerRadius: 9))
                .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(theme.rule) }
                .shadow(color: .black.opacity(0.16), radius: 22, y: 10)
                .frame(width: min(480, geometry.size.width * 0.9))
                .padding(.top, top)
            }
        }
        .accessibilityAddTraits(.isModal)
        .tint(theme.jade)
        .task { searchFocused = true }
        .onChange(of: query) { _, _ in selection = 0 }
        .onKeyPress(.upArrow) { moveSelection(-1); return .handled }
        .onKeyPress(.downArrow) { moveSelection(1); return .handled }
        .onKeyPress(.escape) { session.isSearching = false; return .handled }
        .onReceive(session.controls) { command in
            switch command {
            case let .move(_, offset): moveSelection(offset)
            case .confirm: choose()
            case .back: session.isSearching = false
            default: break
            }
        }
    }

    private var resultList: some View {
        let matches = results
        return ScrollViewReader { proxy in
            ScrollView {
                VStack(spacing: 5) {
                    ForEach(Array(matches.enumerated()), id: \.element.id) { index, node in
                        resultRow(node, selected: index == selection)
                            .id(node.id)
                    }
                    if matches.isEmpty {
                        Text("词表里没有匹配项。")
                            .foregroundStyle(theme.muted)
                            .frame(maxWidth: .infinity, alignment: .leading)
                            .padding(.vertical, 8)
                    }
                }
                .onGeometryChange(for: CGFloat.self, of: { $0.size.height }) { resultsHeight = $0 }
            }
            .scrollBounceBehavior(.basedOnSize)
            .onChange(of: selection) { _, next in
                if matches.indices.contains(next) { proxy.scrollTo(matches[next].id) }
            }
            .onChange(of: query) { _, _ in
                if let first = matches.first { proxy.scrollTo(first.id, anchor: .top) }
            }
        }
    }

    private func resultRow(_ node: WordNode, selected: Bool) -> some View {
        let highlight = selected || hoveredID == node.id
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
        .accessibilityIdentifier("wordnet.searchResult.\(node.id)")
    }

    private func moveSelection(_ offset: Int) {
        let count = results.count
        guard offset != 0, count > 0 else { return }
        selection = (selection + offset + count) % count
    }

    private func choose() {
        let matches = results
        guard matches.indices.contains(selection) else { return }
        session.selectSearchResult(matches[selection].id)
    }
}
