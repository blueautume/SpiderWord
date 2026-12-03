import SwiftUI
import UIKit

enum WordDetailCategory: String, CaseIterable, Identifiable {
    case examples, family, origin, pronunciation

    var id: Self { self }

    var label: String {
        switch self {
        case .examples: "例句"
        case .family: "词族"
        case .origin: "词源"
        case .pronunciation: "发音"
        }
    }

    var emptyLabel: String {
        switch self {
        case .examples: "暂未收录这个词的例句。"
        case .family: "暂未收录这个词的派生词。"
        case .origin: "暂未收录这个词的词源。"
        case .pronunciation: "暂未收录这个词的音标。"
        }
    }

    fileprivate func entryCount(in details: WordDetails) -> Int {
        switch self {
        case .examples: details.examples.count
        case .family: details.family.count
        case .origin: details.origin.count
        case .pronunciation: details.pronunciation.count
        }
    }
}

struct WordDetailSelection: Equatable {
    private(set) var category: WordDetailCategory = .examples
    private(set) var entry = 0

    mutating func resetEntry() {
        entry = 0
    }

    mutating func selectCategory(_ next: WordDetailCategory) {
        guard category != next else { return }
        category = next
        resetEntry()
    }

    mutating func moveCategory(_ offset: Int) {
        let categories = WordDetailCategory.allCases
        guard let index = categories.firstIndex(of: category) else { return }
        let next = (index + offset % categories.count + categories.count) % categories.count
        selectCategory(categories[next])
    }

    mutating func selectEntry(_ index: Int, for node: WordNode, in library: WordLibrary) {
        let count = category.entryCount(in: library.details(for: node.id))
        guard (0..<count).contains(index) else { return }
        entry = index
    }

    mutating func moveEntry(_ offset: Int, for node: WordNode, in library: WordLibrary) {
        selectEntry(entry + offset, for: node, in: library)
    }

    func speechText(for node: WordNode, in library: WordLibrary) -> String {
        let details = library.details(for: node.id)
        guard (0..<category.entryCount(in: details)).contains(entry) else { return "" }
        switch category {
        case .examples: return details.examples[entry].text
        case .family: return details.family[entry]
        case .origin: return ""
        case .pronunciation: return node.word
        }
    }
}

struct WordDetailView: View {
    @ObservedObject var session: StudySession
    let node: WordNode
    @Binding var selection: WordDetailSelection
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @Environment(\.dynamicTypeSize) private var dynamicTypeSize

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }

    var body: some View {
        GeometryReader { geometry in
            let metrics = DetailMetrics(size: geometry.size)
            let sheet = RoundedRectangle(cornerRadius: 10)
            let details = session.library.details(for: node.id)

            VStack(spacing: 0) {
                header(metrics)
                    .padding(.horizontal, metrics.inset)
                    .padding(.vertical, metrics.headerInset)
                Rectangle()
                    .fill(theme.color(0xaa9a75, 0x51564b).opacity(theme.isDark ? 1 : 0.24))
                    .frame(height: 1)
                    .accessibilityHidden(true)
                detailList(details, metrics: metrics)
                    .id(selection.category)
                    .id(node.id)
            }
            .frame(maxWidth: .infinity, alignment: .topLeading)
            .background {
                EllipticalGradient(
                    colors: [theme.color(0xfbf9e8, 0x32392f), theme.card],
                    center: UnitPoint(x: 0.48, y: 0), endRadiusFraction: 0.75
                )
            }
            .clipShape(sheet)
            .overlay {
                sheet.strokeBorder(theme.color(0xa99b77, 0x51564b).opacity(theme.isDark ? 1 : 0.65), lineWidth: 1)
            }
            .shadow(color: theme.color(0x776b45, 0x10160e).opacity(theme.isDark ? 0.31 : 0.10), radius: 12, y: 7)
            .accessibilityElement(children: .contain)
            .accessibilityIdentifier("wordnet.detailSheet")
        }
        .accessibilityElement(children: .contain)
        .accessibilityIdentifier("wordnet.detailPage")
    }

    @ViewBuilder
    private func header(_ metrics: DetailMetrics) -> some View {
        if metrics.wideHeader && !dynamicTypeSize.isAccessibilitySize {
            HStack(spacing: 13) {
                title(metrics)
                    .frame(maxWidth: .infinity, alignment: .leading)
                categories(metrics)
                    .fixedSize(horizontal: true, vertical: false)
            }
        } else {
            VStack(alignment: .leading, spacing: 4) {
                title(metrics)
                categories(metrics)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func title(_ metrics: DetailMetrics) -> some View {
        ViewThatFits(in: .horizontal) {
            HStack(spacing: 10) {
                term(metrics)
                if session.showChinese && !node.gloss.isEmpty { gloss(metrics) }
            }
            .fixedSize(horizontal: true, vertical: false)

            VStack(alignment: .leading, spacing: 4) {
                term(metrics)
                if session.showChinese && !node.gloss.isEmpty { gloss(metrics) }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
        }
    }

    private func term(_ metrics: DetailMetrics) -> some View {
        HStack(spacing: 8) {
            Text(node.word)
                .font(WordTheme.english(size: metrics.termSize, relativeTo: .title))
                .tracking(-metrics.termSize * 0.032)
                .foregroundStyle(theme.color(0x282e24, 0xe5decc))
                .lineLimit(1)
                .minimumScaleFactor(0.55)
                .accessibilityAddTraits(.isHeader)
                .accessibilityIdentifier("wordnet.detailWord")
            PartBadge(part: node.partOfSpeech, theme: theme)
        }
    }

    private func gloss(_ metrics: DetailMetrics) -> some View {
        Text(node.gloss)
            .font(WordTheme.chinese(size: metrics.glossSize))
            .foregroundStyle(theme.translation)
            .fixedSize(horizontal: false, vertical: true)
            .accessibilityIdentifier("wordnet.detailGloss")
    }

    private func categories(_ metrics: DetailMetrics) -> some View {
        WordWrap(itemSpacing: 5) {
            ForEach(WordDetailCategory.allCases) { category in
                Button {
                    selection.selectCategory(category)
                } label: {
                    Text(category.label)
                }
                .buttonStyle(DetailTabStyle(theme: theme, selected: category == selection.category,
                                            inset: metrics.tabInset))
                .accessibilityAddTraits(category == selection.category ? .isSelected : [])
                .accessibilityIdentifier("wordnet.detail.\(category.rawValue)")
            }
        }
        .accessibilityElement(children: .contain)
        .accessibilityLabel("详情分类")
    }

    private func detailList(_ details: WordDetails, metrics: DetailMetrics) -> some View {
        let entries = detailEntries(details, metrics: metrics)
        return ViewThatFits(in: .vertical) {
            entries.fixedSize(horizontal: false, vertical: true)

            ScrollViewReader { proxy in
                ScrollView {
                    entries
                }
                .accessibilityIdentifier("wordnet.detailEntries")
                .onChange(of: selection.entry) { _, next in
                    withAnimation(reduceMotion ? nil : .easeOut(duration: 0.2)) {
                        proxy.scrollTo(next)
                    }
                }
            }
        }
    }

    private func detailEntries(_ details: WordDetails, metrics: DetailMetrics) -> some View {
        let count = selection.category.entryCount(in: details)
        return VStack(alignment: .leading, spacing: 6) {
            if count == 0 {
                Text(selection.category.emptyLabel)
                    .font(.callout)
                    .foregroundStyle(theme.muted)
                    .padding(.vertical, 6)
            }

            ForEach(0..<count, id: \.self) { index in
                row(index, details: details, metrics: metrics)
            }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .padding(.horizontal, metrics.inset)
        .padding(.vertical, 9)
    }

    private func row(_ index: Int, details: WordDetails, metrics: DetailMetrics) -> some View {
        let selected = index == selection.entry
        let category = selection.category
        let shape = RoundedRectangle(cornerRadius: 5.5)
        let fill = selected ? theme.color(0xedf1e4, 0x36473b)
            : theme.color(0xfffbee, 0x262c25).opacity(theme.isDark ? 0.72 : 0.45)
        let border = selected ? theme.color(0x93aa8a, 0x657e68)
            : theme.color(0xaa9b76, 0x51564b).opacity(theme.isDark ? 1 : 0.30)
        let select = { selection.selectEntry(index, for: node, in: session.library) }
        return VStack(alignment: .leading, spacing: 2.5) {
            Button(action: select) {
                VStack(alignment: .leading, spacing: 2.5) {
                    switch category {
                    case .examples: exampleContent(details.examples[index], metrics: metrics)
                    case .family: familyContent(details.family[index], all: details.family, metrics: metrics)
                    case .origin: exampleContent(details.origin[index], metrics: metrics)
                    case .pronunciation: pronunciationContent(details.pronunciation[index], metrics: metrics)
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .accessibilityAddTraits(selected ? .isSelected : [])
            .accessibilityIdentifier("wordnet.detail.entry.\(index)")

            entryMetadata(category, index: index, details: details)
        }
        .multilineTextAlignment(.leading)
        .padding(.vertical, 7)
        .padding(.leading, metrics.rowInset + 3)
        .padding(.trailing, metrics.rowInset)
        .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
        .background {
            shape.fill(fill)
                .onTapGesture(perform: select)
                .accessibilityHidden(true)
        }
        .overlay(alignment: .leading) {
            if selected {
                Rectangle().fill(theme.color(0x547c64, 0x7e9a81)).frame(width: 3).allowsHitTesting(false)
            }
        }
        .clipShape(shape)
        .overlay { shape.strokeBorder(border, lineWidth: 1).allowsHitTesting(false) }
        .id(index)
    }

    @ViewBuilder
    private func exampleContent(_ example: WordExample, metrics: DetailMetrics) -> some View {
        Text(example.text)
            .font(.custom("Georgia", size: metrics.copySize, relativeTo: .body))
            .foregroundStyle(theme.color(0x2d3429, 0xe5decc))
            .lineSpacing(4)
            .frame(minHeight: metrics.copySize * 1.37, alignment: .leading)
        if session.showChinese {
            translation(example.translation, metrics: metrics)
            if let note = example.translationNote, !note.isEmpty {
                detailNote("译注 · \(note)")
            }
        }
    }

    @ViewBuilder
    private func entryMetadata(_ category: WordDetailCategory, index: Int, details: WordDetails) -> some View {
        switch category {
        case .examples, .origin:
            let example = category == .examples ? details.examples[index] : details.origin[index]
            metadata(context: example.context, source: example.source, credit: example.credit, index: index)
        case .pronunciation:
            let pronunciation = details.pronunciation[index]
            metadata(context: nil, source: pronunciation.source, credit: pronunciation.credit, index: index)
        case .family:
            EmptyView()
        }
    }

    @ViewBuilder
    private func metadata(context: String?, source: String?, credit: String?, index: Int) -> some View {
        let link = externalSource(source)
        let showContext = context.map { !$0.isEmpty && (session.showChinese || !$0.containsHanCharacters) } ?? false
        if showContext || link != nil {
            WordWrap(itemSpacing: 10) {
                if showContext, let context { detailContext(context).allowsHitTesting(false) }
                if let link {
                    Link(destination: link) {
                        Text(credit.map { "来源 · \($0)" } ?? "查看来源")
                            .font(.caption)
                            .foregroundStyle(theme.muted)
                            .underline()
                            .frame(minHeight: 19, alignment: .leading)
                    }
                    .buttonStyle(.plain)
                    .accessibilityIdentifier("wordnet.detail.source.\(index)")
                    .contextMenu {
                        Button("复制来源链接", systemImage: "doc.on.doc") { UIPasteboard.general.url = link }
                    }
                }
            }
        }
    }

    @ViewBuilder
    private func familyContent(_ word: String, all siblings: [String], metrics: DetailMetrics) -> some View {
        let info = session.library.familyEntry(word)
        let related = info?.shape.first { $0.base == node.word }
            ?? info?.shape.first { siblings.contains($0.base) }

        Text(word)
            .font(WordTheme.english(size: metrics.familySize, relativeTo: .title3))
            .tracking(-metrics.familySize * 0.015)
            .foregroundStyle(theme.color(0x2d3429, 0xe5decc))
            .frame(minHeight: metrics.familySize * 1.18, alignment: .leading)

        let showMetadata = (info?.ipa?.isEmpty == false)
            || (session.showChinese && (info?.pos?.isEmpty == false || related != nil))
        if showMetadata {
            WordWrap(itemSpacing: 10) {
                if session.showChinese, let part = info?.pos, !part.isEmpty { detailContext(part) }
                if let ipa = info?.ipa, !ipa.isEmpty { phonetics(ipa, size: 16) }
                if session.showChinese, let related { detailContext("\(related.kind) · \(related.base)") }
            }
        }
        if let definition = info?.definition, !definition.isEmpty {
            Text(definition)
                .font(.custom("Georgia", size: 16, relativeTo: .body))
                .foregroundStyle(theme.color(0x2d3429, 0xe5decc))
                .lineSpacing(4)
                .frame(minHeight: 22, alignment: .leading)
        }
        if session.showChinese {
            translation(info?.gloss, metrics: metrics)
            if info?.definition?.isEmpty != false, info?.gloss?.isEmpty != false,
               info?.ipa?.isEmpty != false, info?.pos?.isEmpty != false {
                detailNote("暂未收录该词的释义和读音。")
            }
        }
    }

    @ViewBuilder
    private func pronunciationContent(_ pronunciation: WordPronunciation, metrics: DetailMetrics) -> some View {
        if let label = pronunciation.label, !label.isEmpty { detailContext(label) }
        if !pronunciation.ipa.isEmpty { phonetics(pronunciation.ipa, size: metrics.phoneticsSize) }
        if session.showChinese {
            translation(pronunciation.approx.map { "中文近似音 · \($0)" }, metrics: metrics)
            if let note = pronunciation.note, !note.isEmpty {
                detailNote(note)
            }
        }
    }

    @ViewBuilder
    private func translation(_ value: String?, metrics: DetailMetrics) -> some View {
        if let value, !value.isEmpty {
            Text(value)
                .font(.custom("STSongti-SC-Regular", size: metrics.translationSize, relativeTo: .body))
                .foregroundStyle(theme.color(0x455640, 0xc3cbb7))
                .lineSpacing(4)
                .frame(minHeight: metrics.translationSize * 1.45, alignment: .leading)
        }
    }

    private func phonetics(_ value: String, size: CGFloat) -> some View {
        Text("/\(value)/")
            .font(WordTheme.english(size: size))
            .foregroundStyle(theme.actionSelectedInk)
            .frame(minHeight: size * 1.25, alignment: .leading)
    }

    private func detailContext(_ value: String) -> some View {
        Text(value)
            .font(.footnote.weight(.semibold))
            .foregroundStyle(theme.muted)
            .frame(minHeight: 20, alignment: .leading)
    }

    private func detailNote(_ value: String) -> some View {
        Text(value)
            .font(.callout)
            .foregroundStyle(theme.muted)
            .lineSpacing(4)
            .frame(minHeight: 23, alignment: .leading)
    }

    private func externalSource(_ value: String?) -> URL? {
        guard let value, let url = URL(string: value), url.scheme?.lowercased() == "https", url.host != nil else {
            return nil
        }
        return url
    }
}

private struct DetailTabStyle: ButtonStyle {
    let theme: WordTheme
    let selected: Bool
    let inset: CGFloat

    func makeBody(configuration: Configuration) -> some View {
        LabelView(configuration: configuration, style: self)
    }

    private struct LabelView: View {
        let configuration: Configuration
        let style: DetailTabStyle
        @State private var hovered = false
        @Environment(\.isFocused) private var focused

        var body: some View {
            let outlined = style.selected || hovered || configuration.isPressed || focused
            let shape = RoundedRectangle(cornerRadius: 4.5)
            configuration.label
                .font(.subheadline.weight(.semibold))
                .lineLimit(1)
                .foregroundStyle(outlined ? style.theme.actionSelectedInk : style.theme.muted)
                .padding(.horizontal, style.inset)
                .frame(minWidth: 44, minHeight: 32)
                .background(style.selected ? style.theme.modeSelected : .clear, in: shape)
                .overlay { shape.strokeBorder(outlined ? style.theme.modeSelectedBorder : .clear, lineWidth: 1) }
                .frame(minHeight: 44)
                .contentShape(Rectangle())
                .onHover { hovered = $0 }
        }
    }
}

private struct DetailMetrics {
    let size: CGSize

    var wideHeader: Bool { size.width >= 520 }
    var inset: CGFloat { min(20, max(10, size.width * 0.015)) }
    var headerInset: CGFloat { size.height < 440 ? 3 : min(10, max(5, size.height * 0.01)) }
    var rowInset: CGFloat { min(14, max(9, size.width * 0.0125)) }
    var tabInset: CGFloat { min(14, max(9, size.width * 0.011)) }
    var termSize: CGFloat {
        size.height < 400 ? min(30, max(23, size.height * 0.075))
            : min(38, max(25, 19 + size.width * 0.013))
    }
    var glossSize: CGFloat { min(16, max(13.5, 12.5 + size.width * 0.0034)) }
    var copySize: CGFloat { min(20, max(17.25, 16 + size.width * 0.0028)) }
    var translationSize: CGFloat { min(17.6, max(16, 15.4 + size.width * 0.0017)) }
    var familySize: CGFloat { min(24, max(19.5, 17.6 + size.width * 0.0035)) }
    var phoneticsSize: CGFloat { min(26, max(21, 19 + size.width * 0.004)) }
}

private extension String {
    var containsHanCharacters: Bool {
        range(of: #"\p{Han}"#, options: .regularExpression) != nil
    }
}
