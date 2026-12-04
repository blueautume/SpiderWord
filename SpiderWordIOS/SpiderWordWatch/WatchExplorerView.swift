import SwiftUI
import WatchKit

struct WatchExplorerView: View {
    let library: WatchLibrary
    @Binding var isDark: Bool

    @AppStorage("watch.currentNode") private var currentID = -1
    @AppStorage("watch.direction") private var direction = WatchDirection.outgoing
    @AppStorage("watch.rateTenths") private var rateTenths = 10
    @AppStorage("watch.volumeTenths") private var volumeTenths = 10
    @Environment(\.scenePhase) private var scenePhase
    @Environment(\.accessibilityReduceMotion) private var reduceMotion
    @StateObject private var speaker = WatchSpeaker()
    @State private var page = Page.words

    private enum Page: Hashable {
        case settings, words, examples
    }

    private var current: WatchNode { library.node(currentID) ?? library.start }
    private var palette: WatchPalette { WatchPalette(isDark: isDark) }
    private var rate: Double { Double(min(10, max(5, rateTenths))) / 10 }
    private var volume: Float { Float(min(10, max(0, volumeTenths))) / 10 }

    private var extendedEdges: Edge.Set {
#if DEBUG
        .all
#else
        [.leading, .bottom, .trailing]
#endif
    }

    var body: some View {
        TabView(selection: $page) {
            settings
                .ignoresSafeArea(.container, edges: extendedEdges)
                .tag(Page.settings)
                .accessibilityIdentifier("watch.settings")
            wordGrid
                .ignoresSafeArea(.container, edges: extendedEdges)
                .tag(Page.words)
                .accessibilityIdentifier("watch.words")
            examplePage
                .ignoresSafeArea(.container, edges: extendedEdges)
                .tag(Page.examples)
                .accessibilityIdentifier("watch.examples")
        }
        .tabViewStyle(.page(indexDisplayMode: .never))
        .ignoresSafeArea(.container, edges: extendedEdges)
        .background {
            palette.paper.ignoresSafeArea(.container, edges: extendedEdges)
#if !DEBUG
                .background { WatchPalette(isDark: true).paper.ignoresSafeArea() }
#endif
        }
        .foregroundStyle(palette.ink)
        .onChange(of: page) {
            speaker.stop()
            if page == .examples { prepareExampleSpeechIfNeeded() }
        }
        .onChange(of: rate) { speaker.setRate(rate) }
        .onChange(of: scenePhase, initial: true) {
            if scenePhase == .active {
                prepareExampleSpeechIfNeeded()
            } else {
                speaker.stop()
                speaker.suspendExampleSpeechPreparation()
            }
        }
    }

    private func prepareExampleSpeechIfNeeded() {
        if scenePhase == .active, volume > 0 {
            speaker.prepareExampleSpeech()
        }
    }

    private var wordGrid: some View {
        GeometryReader { geometry in
            let spacing: CGFloat = 3
            let edgeInset: CGFloat = 5
            let width = max(0, (geometry.size.width - 2 * edgeInset - spacing) / 2)
            let height = max(0, (geometry.size.height - 2 * edgeInset - spacing) / 2)
            let nodes = [current] + library.neighbors(from: current.id, direction: direction)

            KeyframeAnimator(initialValue: CGFloat(1), trigger: current.id) { scale in
                VStack(spacing: spacing) {
                    ForEach(0..<2) { row in
                        HStack(spacing: spacing) {
                            ForEach(0..<2) { column in
                                let index = row * 2 + column
                                wordTile(nodes.indices.contains(index) ? nodes[index] : nil, at: index, scale: scale)
                                    .frame(width: width, height: height)
                            }
                        }
                    }
                }
            } keyframes: { _ in
                LinearKeyframe(0.956, duration: 0.048, timingCurve: .easeOut)
                LinearKeyframe(1.015, duration: 0.095, timingCurve: .bezier(
                    startControlPoint: UnitPoint(x: 0.18, y: 0.75), endControlPoint: UnitPoint(x: 0.30, y: 1)))
                LinearKeyframe(1, duration: 0.067, timingCurve: .easeOut)
            }
            .padding(edgeInset)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("设置")) { page = .settings }
        .accessibilityAction(named: Text("例句")) { page = .examples }
    }

    // A page moves relative to its container during a swipe. The physical display corners stay fixed.
    private static let displayCornerRadius: CGFloat = {
        let screenWidth = WKInterfaceDevice.current().screenBounds.width
        switch Int(screenWidth.rounded()) {
        case 162: return 28
        case 176: return 38.5
        case 184: return 34
        case 187: return 44
        case 198: return 42.5
        case 205: return 54
        case 208: return 50
        case 211: return 57
        default: return screenWidth * 0.23
        }
    }()

    private func wordTile(_ node: WatchNode?, at index: Int, scale: CGFloat) -> some View {
        let currentTile = index == 0
        let playing = node.map { speaker.active == .word($0.id) } ?? false
        let radius = Self.displayCornerRadius
        let corner = UnevenRoundedRectangle(
            topLeadingRadius: index == 0 ? radius : 10,
            bottomLeadingRadius: index == 2 ? radius : 10,
            bottomTrailingRadius: index == 3 ? radius : 10,
            topTrailingRadius: index == 1 ? radius : 10
        )

        return Button {
            guard let node else { return }
            if !currentTile { currentID = node.id }
            speaker.playWord(node, rate: rate, volume: volume)
        } label: {
            VStack(spacing: 6) {
                Text(verbatim: node?.word ?? "")
                    .font(.system(size: currentTile ? 22 : 20, weight: .bold, design: .serif))
                    .lineLimit(1)
                    .minimumScaleFactor(0.55)
                Text(verbatim: node?.gloss ?? "")
                    .font(.system(size: 12))
                    .foregroundStyle(palette.secondary)
                    .lineLimit(3)
                    .minimumScaleFactor(0.78)
            }
            .multilineTextAlignment(.center)
            .padding(.horizontal, 6)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, maxHeight: .infinity)
            .background(currentTile || playing ? palette.selection : palette.card, in: corner)
            .overlay {
                corner.strokeBorder(playing ? palette.accent : currentTile ? palette.accent.opacity(0.55) : palette.rule)
            }
        }
        .buttonStyle(WordTileButtonStyle(pulseScale: reduceMotion ? 1 : scale, shape: corner))
        .disabled(node == nil)
        .accessibilityHidden(node == nil)
        .accessibilityLabel(Text(verbatim: node.map { "\($0.word)，\($0.gloss)" } ?? ""))
        .accessibilityHint(currentTile ? "朗读单词" : "移到并朗读这个单词")
        .accessibilityIdentifier(currentTile ? "watch.currentWord" : "watch.neighbor.\(index)")
    }

    private var examplePage: some View {
        ScrollViewReader { scroll in
            ScrollView {
                VStack(spacing: 0) {
                    Text(verbatim: current.word)
                        .font(.system(size: 16, weight: .bold, design: .serif))
                        .lineLimit(1)
                        .minimumScaleFactor(0.62)
                        .padding(.horizontal, 20)
                        .frame(maxWidth: .infinity, minHeight: 48)
                        .accessibilityAddTraits(.isHeader)
                        .accessibilityIdentifier("watch.exampleWord")
                        .id(ExampleAnchor.word)

                    VStack(spacing: 4) {
                        let examples = library.examples(for: current)
                        if examples.isEmpty {
                            Text("暂无例句")
                                .font(.footnote)
                                .foregroundStyle(palette.secondary)
                        }
                        ForEach(Array(examples.enumerated()), id: \.offset) { index, example in
                            exampleRow(example, at: index, isLast: index == examples.count - 1)
                        }
                    }
                    .padding(.horizontal, 6)
                    .padding(.bottom, 9)
                }
            }
            .scrollIndicators(.hidden)
            .mask {
                GeometryReader { geometry in
                    let edge = min(0.05, 7 / max(1, geometry.size.height))
                    LinearGradient(stops: [
                        .init(color: .clear, location: 0),
                        .init(color: .black, location: edge),
                        .init(color: .black, location: 1 - edge),
                        .init(color: .clear, location: 1)
                    ], startPoint: .top, endPoint: .bottom)
                }
            }
            .onChange(of: page) {
                if page == .examples { scroll.scrollTo(ExampleAnchor.word, anchor: .top) }
            }
            .onChange(of: current.id) { scroll.scrollTo(ExampleAnchor.word, anchor: .top) }
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("返回词图")) { page = .words }
    }

    private enum ExampleAnchor: Hashable { case word }

    private func highlightedSentence(_ example: WatchExample) -> AttributedString {
        var sentence = AttributedString(example.text)
        for match in example.matchingRanges(for: current.word) {
            if let range = Range(match, in: sentence) {
                sentence[range].foregroundColor = palette.exampleHighlight
                sentence[range].inlinePresentationIntent = .stronglyEmphasized
            }
        }
        return sentence
    }

    private func exampleRow(_ example: WatchExample, at index: Int, isLast: Bool) -> some View {
        let playing = speaker.active == .example(example.id)
        let bottom: CGFloat = isLast ? 25 : 12
        let shape = UnevenRoundedRectangle(topLeadingRadius: 12, bottomLeadingRadius: bottom,
                                           bottomTrailingRadius: bottom, topTrailingRadius: 12)

        return Button {
            speaker.playExample(example, rate: rate, volume: volume)
        } label: {
            VStack(alignment: .leading, spacing: 3) {
                Text(highlightedSentence(example))
                    .font(.system(size: 15, weight: .semibold, design: .serif))
                    .fixedSize(horizontal: false, vertical: true)
                if !example.translation.isEmpty {
                    Text(verbatim: example.translation)
                        .font(.system(size: 12))
                        .foregroundStyle(palette.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .multilineTextAlignment(.leading)
            .padding(.horizontal, 9)
            .padding(.vertical, 8)
            .frame(maxWidth: .infinity, minHeight: 44, alignment: .leading)
            .background(playing ? palette.selection : palette.card, in: shape)
            .overlay { shape.strokeBorder(playing ? palette.accent : palette.rule) }
            .contentShape(shape)
        }
        .buttonStyle(.plain)
        .accessibilityHint("朗读英文例句")
        .accessibilityIdentifier("watch.example.\(index)")
    }

    private var settings: some View {
        GeometryReader { geometry in
            ScrollView {
                settingsRows
                    .padding(.horizontal, 14)
                    .padding(.vertical, 12)
                    .frame(minHeight: geometry.size.height)
            }
            .scrollIndicators(.hidden)
            .scrollBounceBehavior(.basedOnSize)
        }
        .accessibilityElement(children: .contain)
        .accessibilityAction(named: Text("返回词图")) { page = .words }
    }

    private var settingsRows: some View {
        VStack(spacing: 0) {
            settingRow("词图方向") {
                HStack(spacing: 0) {
                    ForEach(WatchDirection.allCases, id: \.rawValue) { option in
                        settingOption(option.label, selected: direction == option, id: "watch.direction.\(option.rawValue)") {
                            direction = option
                        }
                    }
                }
                .padding(2)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 13))
            }
            palette.rule.frame(height: 1)
            settingRow("外观") {
                HStack(spacing: 0) {
                    settingOption("浅色", selected: !isDark, id: "watch.theme.light") { isDark = false }
                    settingOption("深色", selected: isDark, id: "watch.theme.dark") { isDark = true }
                }
                .padding(2)
                .background(palette.card, in: RoundedRectangle(cornerRadius: 13))
            }
            palette.rule.frame(height: 1)
            settingRow("读速") {
                stepControl($rateTenths, in: 5...10, display: rate.formatted(.number.precision(.fractionLength(1))) + "×",
                            decrease: "减慢读速", increase: "加快读速", id: "watch.rate")
            }
            palette.rule.frame(height: 1)
            settingRow("音量") {
                stepControl($volumeTenths, in: 0...10, display: volume.formatted(.percent.precision(.fractionLength(0))),
                            decrease: "减小朗读音量", increase: "增大朗读音量", id: "watch.volume")
            }
        }
    }

    private func settingRow<Controls: View>(_ label: LocalizedStringKey, @ViewBuilder controls: () -> Controls) -> some View {
        HStack(spacing: 5) {
            Text(label)
                .font(.system(size: 13))
                .lineLimit(1)
                .minimumScaleFactor(0.78)
            Spacer(minLength: 0)
            controls()
        }
        .frame(maxHeight: .infinity)
    }

    private func settingOption(_ text: String, selected: Bool, id: String, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: text)
                .font(.system(size: 13, weight: selected ? .semibold : .regular))
                .foregroundStyle(selected ? palette.accent : palette.ink)
                .frame(minWidth: 43, minHeight: 38)
                .background(selected ? palette.selection : .clear, in: RoundedRectangle(cornerRadius: 11))
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .accessibilityAddTraits(selected ? .isSelected : [])
        .accessibilityIdentifier(id)
    }

    private func stepControl(_ value: Binding<Int>, in bounds: ClosedRange<Int>, display: String,
                             decrease: LocalizedStringKey, increase: LocalizedStringKey, id: String) -> some View {
        let current = min(bounds.upperBound, max(bounds.lowerBound, value.wrappedValue))
        return HStack(spacing: 0) {
            stepButton("−", enabled: current > bounds.lowerBound, label: decrease, id: id + ".decrease") {
                value.wrappedValue = current - 1
            }
            Text(verbatim: display)
                .font(.system(size: 12).monospacedDigit())
                .frame(minWidth: 34)
                .accessibilityIdentifier(id + ".value")
            stepButton("+", enabled: current < bounds.upperBound, label: increase, id: id + ".increase") {
                value.wrappedValue = current + 1
            }
        }
        .padding(2)
        .background(palette.card, in: RoundedRectangle(cornerRadius: 13))
    }

    private func stepButton(_ symbol: String, enabled: Bool, label: LocalizedStringKey, id: String,
                            action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Text(verbatim: symbol)
                .font(.system(size: 17))
                .foregroundStyle(palette.accent.opacity(enabled ? 1 : 0.45))
                .frame(minWidth: 32, minHeight: 38)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .disabled(!enabled)
        .accessibilityLabel(label)
        .accessibilityIdentifier(id)
    }
}

private struct WordTileButtonStyle: ButtonStyle {
    let pulseScale: CGFloat
    let shape: UnevenRoundedRectangle

    func makeBody(configuration: Configuration) -> some View {
        configuration.label
            .scaleEffect(pulseScale)
            .contentShape(shape)
    }
}

struct WatchPalette {
    let isDark: Bool

    var paper: Color { color(0xf7efdd, 0x22251f) }
    var card: Color { color(0xfffaed, 0x2b3029) }
    var ink: Color { color(0x332f26, 0xf0e9d7) }
    var secondary: Color { color(0x6f6655, 0xc1bdac) }
    var selection: Color { color(0xe0ecdc, 0x36473b) }
    var accent: Color { color(0x355746, 0xc2dac0) }
    var exampleHighlight: Color { color(0x9d3819, 0xffb481) }
    var rule: Color { color(0xd7caad, 0x4d5649) }

    private func color(_ light: UInt32, _ dark: UInt32) -> Color {
        let rgb = isDark ? dark : light
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}
