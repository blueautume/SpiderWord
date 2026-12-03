import SwiftUI
import UIKit

struct WordTheme {
    let isDark: Bool

    var paper: Color { color(0xf7efdd, 0x22251f) }
    var glow: Color { color(0xfffbeb, 0x2d352b) }
    var card: Color { color(0xfffaed, 0x2b3029) }
    var ink: Color { color(0x332f26, 0xe5decc) }
    var muted: Color { color(0x6f6655, 0xb8b5a3) }
    var jade: Color { color(0x47695d, 0xadc8ac) }
    var rust: Color { color(0x9b473b, 0xe2a38d) }
    var rule: Color { color(0xbcac89, 0x51564b) }
    var selection: Color { color(0xe5eedf, 0x36473b) }
    var well: Color { color(0xf5f0de, 0x323b30) }
    var tint: Color { jade }
    var translation: Color { color(0x4d5643, 0xc3cbb7) }
    var stamp: Color { color(0xa64c3e, 0x904e3f) }
    var stampInk: Color { color(0xffefd1, 0xeed9b6) }
    var outline: Color { color(0xaf9869, 0xa18e5e).opacity(isDark ? 0.26 : 0.24) }
    var action: Color { isDark ? card : color(0xfffaec, 0).opacity(0.86) }
    var actionBorder: Color { isDark ? rule : color(0xab9879, 0).opacity(0.43) }
    var actionHover: Color { color(0xeff1df, 0x323830) }
    var actionHoverInk: Color { color(0x285344, 0xadc8ac) }
    var actionHoverBorder: Color { color(0x77998b, 0x7e9a81) }
    var actionSelected: Color { color(0xe6ecda, 0x36473b) }
    var actionSelectedInk: Color { color(0x355746, 0xadc8ac) }
    var actionSelectedBorder: Color { color(0xa4b295, 0x7e9a81) }
    var playing: Color { color(0xe4ebdd, 0x36473b) }
    var playingInk: Color { color(0x315548, 0xadc8ac) }
    var playingBorder: Color { color(0x879f90, 0x7e9a81) }
    var modeBackground: Color { isDark ? card : color(0xf9f2e2, 0).opacity(0.83) }
    var modeBorder: Color { isDark ? rule : color(0xa89977, 0).opacity(0.47) }
    var modeSelected: Color { color(0xdde8d9, 0x36473b) }
    var modeSelectedBorder: Color { color(0x9eaf94, 0x7e9a81) }
    var keyBackground: Color { isDark ? color(0, 0x20251f) : color(0xf6efdd, 0).opacity(0.79) }
    var keyBorder: Color { isDark ? color(0, 0x636757) : color(0xac9b73, 0).opacity(0.42) }
    var keyInk: Color { color(0x605b4e, 0xb8b5a3) }
    var holdFill: Color { color(0x3d4d42, 0xc9d3bc) }
    var stateOnline: Color { color(0x608872, 0x90ad8f) }
    var stateOffline: Color { color(0x99754b, 0xb68b58) }
    var markWash: Color { color(0xd3a14c, 0xdeb481).opacity(isDark ? 0.216 : 0.196) }
    var markFill: Color { color(0xede0cb, 0x4d4a3a) }
    var markRule: Color { color(0xab8352, 0xc6a475) }

    func partColor(_ part: WordPartOfSpeech) -> Color {
        switch part {
        case .noun: color(0x43675a, 0xa6c7ae)
        case .verb: color(0x8a533d, 0xdcaa92)
        case .adjective: color(0x535e80, 0xb5bfdf)
        }
    }

    static func english(size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("Georgia-Bold", size: size, relativeTo: style)
    }

    static func chinese(size: CGFloat, relativeTo style: Font.TextStyle = .body) -> Font {
        .custom("STSongti-SC-Bold", size: size, relativeTo: style)
    }

    func color(_ light: UInt32, _ dark: UInt32) -> Color {
        let rgb = isDark ? dark : light
        return Color(red: Double(rgb >> 16) / 255, green: Double((rgb >> 8) & 255) / 255,
                     blue: Double(rgb & 255) / 255)
    }
}

struct WordPaper: View {
    let theme: WordTheme

    var body: some View {
        ZStack {
            theme.paper
            EllipticalGradient(colors: [theme.color(0xe3ce9a, 0x7e6436).opacity(theme.isDark ? 0.19 : 0.25), .clear],
                               center: UnitPoint(x: 0.11, y: 0.96), endRadiusFraction: 0.80)
            EllipticalGradient(colors: [theme.color(0xeadfc3, 0x7a7254).opacity(theme.isDark ? 0.17 : 0.55), .clear],
                               center: UnitPoint(x: 0.78, y: 0.18), endRadiusFraction: 0.70)
            EllipticalGradient(colors: [theme.glow, .clear],
                               center: UnitPoint(x: 0.48, y: 0.51), endRadiusFraction: 0.62)
        }
        .overlay {
            PaperTexture(isDark: theme.isDark)
                .equatable()
                .allowsHitTesting(false)
        }
        .ignoresSafeArea()
        .accessibilityHidden(true)
    }
}

private struct PaperTexture: View, Equatable {
    let isDark: Bool

    var body: some View {
        let flecks = isDark ? PaperFleckTiles.dark : PaperFleckTiles.light
        ZStack {
            Rectangle().fill(ImagePaint(image: Image(uiImage: flecks.second)))
            Rectangle().fill(ImagePaint(image: Image(uiImage: flecks.first)))
            Canvas { context, size in
                strokeFibers(in: context, size: size, angle: 7, pitch: 16, lightPhase: 6.5,
                             fiber: isDark ? 0x0c1a111f : 0xb1a07b14, highlight: isDark ? 0xbdb89513 : 0xfffff045)
                strokeFibers(in: context, size: size, angle: 104, pitch: 15, lightPhase: 7.5,
                             fiber: isDark ? 0x9c8b6320 : 0xb29c6b1b, highlight: isDark ? 0xcbbb8f10 : 0xfffae933)
            }
        }
        .compositingGroup()
        .opacity(0.6)
    }

    private func strokeFibers(in context: GraphicsContext, size: CGSize, angle: Double, pitch: CGFloat,
                              lightPhase: CGFloat, fiber: UInt32, highlight: UInt32) {
        let darkPath = fiberPath(size: size, angle: angle, pitch: pitch, phase: 0.5)
        let lightPath = fiberPath(size: size, angle: angle, pitch: pitch, phase: lightPhase)
        let darkColor = Color(uiColor: paperRGBA(fiber))
        let lightColor = Color(uiColor: paperRGBA(highlight))
        context.stroke(darkPath, with: .color(darkColor.opacity(0.4)), lineWidth: 2)
        context.stroke(darkPath, with: .color(darkColor), lineWidth: 1)
        context.stroke(lightPath, with: .color(lightColor.opacity(0.4)), lineWidth: 2.5)
        context.stroke(lightPath, with: .color(lightColor), lineWidth: 1)
    }

    private func fiberPath(size: CGSize, angle: Double, pitch: CGFloat, phase: CGFloat) -> Path {
        // CSS measures a gradient clockwise from up. The fibers run perpendicular to it.
        let radians = angle * .pi / 180
        let nx = CGFloat(sin(radians))
        let ny = CGFloat(-cos(radians))
        let minimum = min(0, size.width * nx) + min(0, size.height * ny)
        let maximum = max(0, size.width * nx) + max(0, size.height * ny)
        let reach = hypot(size.width, size.height)
        let tangent = CGVector(dx: -ny * reach, dy: nx * reach)
        var path = Path()
        for distance in stride(from: minimum + phase - pitch, through: maximum + pitch, by: pitch) {
            let x = nx * distance
            let y = ny * distance
            path.move(to: CGPoint(x: x - tangent.dx, y: y - tangent.dy))
            path.addLine(to: CGPoint(x: x + tangent.dx, y: y + tangent.dy))
        }
        return path
    }
}

private struct PaperFleckTiles {
    let first: UIImage
    let second: UIImage

    static let light = PaperFleckTiles(first: firstTile(0x6c694718), second: secondTile(0xae8f4b1c))
    static let dark = PaperFleckTiles(first: firstTile(0x10160f32), second: secondTile(0xad9b651b))

    private static func firstTile(_ rgba: UInt32) -> UIImage {
        tile(size: CGSize(width: 19, height: 17), center: UnitPoint(x: 0.36, y: 0.61), inner: 0.6, outer: 1.4, rgba: rgba)
    }

    private static func secondTile(_ rgba: UInt32) -> UIImage {
        tile(size: CGSize(width: 23, height: 19), center: UnitPoint(x: 0.64, y: 0.34), inner: 0.7, outer: 1.7, rgba: rgba)
    }

    private static func tile(size: CGSize, center: UnitPoint, inner: CGFloat, outer: CGFloat, rgba: UInt32) -> UIImage {
        let format = UIGraphicsImageRendererFormat()
        format.opaque = false
        format.scale = 3
        return UIGraphicsImageRenderer(size: size, format: format).image { image in
            let color = paperRGBA(rgba)
            let colors = [color.cgColor, color.withAlphaComponent(0).cgColor]
            guard let gradient = CGGradient(colorsSpace: CGColorSpaceCreateDeviceRGB(), colors: colors as CFArray,
                                            locations: [0, 1]) else { return }
            let x = center.x * size.width
            let y = center.y * size.height
            let radiusRatio = max(y, size.height - y) / max(x, size.width - x)
            let context = image.cgContext
            context.translateBy(x: x, y: y)
            context.scaleBy(x: 1, y: radiusRatio)
            context.drawRadialGradient(gradient, startCenter: .zero, startRadius: inner, endCenter: .zero,
                                       endRadius: outer, options: .drawsBeforeStartLocation)
        }
    }
}

private func paperRGBA(_ rgba: UInt32) -> UIColor {
    UIColor(red: CGFloat((rgba >> 24) & 0xff) / 255, green: CGFloat((rgba >> 16) & 0xff) / 255,
            blue: CGFloat((rgba >> 8) & 0xff) / 255, alpha: CGFloat(rgba & 0xff) / 255)
}

struct WordKeyCap: View {
    let title: String
    let theme: WordTheme

    init(_ title: String, theme: WordTheme) {
        self.title = title
        self.theme = theme
    }

    var body: some View {
        Text(title)
            .font(.system(size: 11.5, weight: .medium, design: .monospaced))
            .foregroundStyle(theme.keyInk)
            .padding(.horizontal, 3.7)
            .padding(.vertical, 1.9)
            .frame(minWidth: 18)
            .background(theme.keyBackground, in: RoundedRectangle(cornerRadius: 2.7))
            .overlay { RoundedRectangle(cornerRadius: 2.7).strokeBorder(theme.keyBorder, lineWidth: 1) }
            .fixedSize()
            .accessibilityHidden(true)
    }
}

struct ReservedWidthText: View {
    let title: String
    let alternatives: [String]

    var body: some View {
        ZStack {
            ForEach(alternatives, id: \.self) { alternative in
                Text(verbatim: alternative)
                    .hidden()
                    .accessibilityHidden(true)
            }
            Text(verbatim: title)
        }
    }
}

struct WordButtonLabel: View {
    let title: String
    let key: String
    let theme: WordTheme
    let reservedTitles: [String]

    init(_ title: String, key: String, theme: WordTheme, reserving reservedTitles: [String] = []) {
        self.title = title
        self.key = key
        self.theme = theme
        self.reservedTitles = reservedTitles
    }

    var body: some View {
        HStack(spacing: 7) {
            WordKeyCap(key, theme: theme)
            ReservedWidthText(title: title, alternatives: reservedTitles)
        }
        .fixedSize(horizontal: true, vertical: false)
    }
}

struct WordActionStyle: ButtonStyle {
    enum Kind {
        case regular, mode, rate, icon
    }

    let theme: WordTheme
    var accent = false
    var active = false
    var playing = false
    var marked = false
    var holdProgress = 0.0
    var kind = Kind.regular

    func makeBody(configuration: Configuration) -> some View {
        Appearance(configuration: configuration, style: self)
    }

    private struct Appearance: View {
        let configuration: Configuration
        let style: WordActionStyle
        @Environment(\.isEnabled) private var isEnabled
        @Environment(\.isFocused) private var isFocused
        @State private var isHovered = false

        private var theme: WordTheme { style.theme }
        private var interacted: Bool { isEnabled && (isHovered || configuration.isPressed) }

        private var palette: (fill: Color, stroke: Color, ink: Color) {
            if style.accent {
                let fill = interacted ? theme.color(0x446056, 0xa5c0a0) : theme.jade
                return (fill, theme.jade, theme.card)
            }
            if style.marked { return (theme.markFill, theme.markRule, theme.ink) }
            if style.playing { return (theme.playing, theme.playingBorder, theme.playingInk) }
            if style.active {
                if style.kind == .mode { return (theme.modeSelected, theme.modeSelectedBorder, theme.actionSelectedInk) }
                return (theme.actionSelected, theme.actionSelectedBorder, theme.actionSelectedInk)
            }
            if interacted { return (theme.actionHover, theme.actionHoverBorder, theme.actionHoverInk) }
            switch style.kind {
            case .mode: return (.clear, .clear, theme.muted)
            case .rate: return (.clear, .clear, theme.jade)
            case .regular, .icon: return (theme.action, theme.actionBorder, theme.ink)
            }
        }

        var body: some View {
            let rounded = RoundedRectangle(cornerRadius: (style.kind == .mode || style.kind == .rate) ? 3.7 : 5.3)
            configuration.label
                .font(style.kind == .rate ? .system(size: 16) : .system(size: 14, weight: .medium))
                .foregroundStyle(palette.ink)
                .padding(.horizontal, style.kind == .regular ? 11 : style.kind == .mode ? 8 : 0)
                .frame(minWidth: style.kind == .icon ? 39 : style.kind == .rate ? 26.4 : 0,
                       minHeight: style.kind == .rate ? 28 : style.kind == .mode ? 33 : 39)
                .background {
                    GeometryReader { geometry in
                        ZStack(alignment: .leading) {
                            palette.fill
                            if style.holdProgress > 0 {
                                theme.holdFill
                                    .frame(width: geometry.size.width * min(1, style.holdProgress))
                            }
                        }
                    }
                    .clipShape(rounded)
                }
                .overlay { rounded.strokeBorder(palette.stroke, lineWidth: 1) }
                .overlay {
                    if isFocused {
                        rounded.inset(by: -3).stroke(theme.jade, lineWidth: 2)
                    }
                }
                .frame(minWidth: 44, minHeight: 44)
                .contentShape(Rectangle())
                .opacity(isEnabled ? 1 : 0.44)
                .onHover { isHovered = $0 }
        }
    }
}

struct WordSpeechControls: View {
    @ObservedObject var session: StudySession
    let text: String
    var buttonLabel = "发音"
    var speechAccessibilityLabel: String?
    var speechIdentifier = "wordnet.speech"

    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var isPlaying: Bool {
        session.screen == .quiz && session.detailID == nil ? session.isSpeaking(on: .quiz) : session.isSpeaking(on: .word)
    }
    private var isUnavailable: Bool {
        session.screen == .quiz && session.detailID == nil ? session.speechUnavailable(on: .quiz) : session.speechUnavailable(on: .word)
    }

    var body: some View {
        HStack(spacing: 7.5) {
            speechButton
            rateControls
        }
        .fixedSize(horizontal: true, vertical: false)
    }

    var speechButton: some View {
        Button {
            session.speak(text)
        } label: {
            WordButtonLabel(buttonLabel, key: "RT", theme: theme)
        }
        .buttonStyle(WordActionStyle(theme: theme, playing: isPlaying))
        .disabled(text.isEmpty)
        .accessibilityLabel(speechAccessibilityLabel ?? buttonLabel)
        .accessibilityValue(isPlaying ? "正在播放" : isUnavailable ? "当前语音不可用" : "")
        .accessibilityIdentifier(speechIdentifier)
        .overlay(alignment: .topTrailing) {
            if isUnavailable {
                Text("当前语音不可用")
                    .font(.system(size: 12.5))
                    .foregroundStyle(theme.color(0x794539, 0xe6be9a))
                    .padding(.horizontal, 8)
                    .padding(.vertical, 5)
                    .fixedSize()
                    .background(theme.color(0xfffbed, 0x323830), in: RoundedRectangle(cornerRadius: 3.2))
                    .overlay {
                        RoundedRectangle(cornerRadius: 3.2)
                            .strokeBorder(theme.isDark ? theme.rule : theme.color(0xa48e64, 0).opacity(0.44), lineWidth: 1)
                    }
                    .offset(y: 46)
                    .accessibilityIdentifier("wordnet.speechStatus")
            }
        }
        .zIndex(1)
    }

    var rateControls: some View {
        let rate = session.speechRate.formatted(.number.precision(.fractionLength(0...1)).locale(Locale(identifier: "en_US_POSIX")))
        return HStack(spacing: 2) {
            Text("语速")
                .font(.system(size: 12.8))
                .foregroundStyle(theme.muted)
                .padding(.leading, 6)
            WordKeyCap("十字键", theme: theme)
            rateButton(-1, symbol: "↓", name: "减慢语速")
            ReservedWidthText(title: "\(rate)×", alternatives: ["0.5×"])
                .font(.system(size: 12.8, weight: .semibold).monospacedDigit())
                .foregroundStyle(theme.ink)
                .frame(minWidth: 31)
                .accessibilityLabel("当前语速")
                .accessibilityValue("\(rate) 倍")
            rateButton(1, symbol: "↑", name: "加快语速")
        }
        .background {
            RoundedRectangle(cornerRadius: 5.3)
                .fill(theme.action)
                .frame(height: 39)
        }
        .overlay {
            RoundedRectangle(cornerRadius: 5.3)
                .strokeBorder(theme.actionBorder, lineWidth: 1)
                .frame(height: 39)
                .allowsHitTesting(false)
        }
        .fixedSize(horizontal: true, vertical: false)
        .accessibilityElement(children: .contain)
        .accessibilityLabel("语速")
    }

    private func rateButton(_ step: Int, symbol: String, name: String) -> some View {
        Button(symbol) { session.changeRate(step) }
            .buttonStyle(WordActionStyle(theme: theme, kind: .rate))
            .disabled(step < 0 ? session.speechRate <= 0.5 : session.speechRate >= 1)
            .accessibilityLabel(name)
            .accessibilityIdentifier(step < 0 ? "wordnet.speechSlower" : "wordnet.speechFaster")
    }
}

struct WordWrap: Layout {
    var itemSpacing: CGFloat = 6

    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        positions(width: proposal.width, subviews: subviews).size
    }

    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        let layout = positions(width: bounds.width, subviews: subviews)
        for (index, point) in layout.origins.enumerated() {
            subviews[index].place(at: CGPoint(x: bounds.minX + point.x, y: bounds.minY + point.y),
                                  anchor: .topLeading, proposal: .unspecified)
        }
    }

    private func positions(width: CGFloat?, subviews: Subviews) -> (size: CGSize, origins: [CGPoint]) {
        var x: CGFloat = 0
        var y: CGFloat = 0
        var rowHeight: CGFloat = 0
        var usedWidth: CGFloat = 0
        var origins: [CGPoint] = []
        for subview in subviews {
            let size = subview.sizeThatFits(.unspecified)
            if let width, x > 0, x + size.width > width {
                x = 0
                y += rowHeight + itemSpacing
                rowHeight = 0
            }
            origins.append(CGPoint(x: x, y: y))
            usedWidth = max(usedWidth, x + size.width)
            x += size.width + itemSpacing
            rowHeight = max(rowHeight, size.height)
        }
        return (CGSize(width: usedWidth, height: y + rowHeight), origins)
    }
}

struct PartBadge: View {
    let part: WordPartOfSpeech
    let theme: WordTheme

    var body: some View {
        let ink = theme.partColor(part)
        Text(part.label)
            .font(.caption.weight(.semibold))
            .padding(.horizontal, 5)
            .padding(.vertical, 2)
            .foregroundStyle(ink)
            .background(ink.opacity(0.08), in: RoundedRectangle(cornerRadius: 4))
            .overlay { RoundedRectangle(cornerRadius: 4).strokeBorder(ink.opacity(0.36), lineWidth: 1) }
            .fixedSize()
    }
}

struct WordMarkButton: View {
    @ObservedObject var session: StudySession
    let marked: Bool

    var body: some View {
        let theme = WordTheme(isDark: session.isDark)
        Button { session.toggleSelectedMark() } label: {
            WordButtonLabel(marked ? "取消标记" : "标记", key: "长按 LT", theme: theme,
                            reserving: ["标记", "取消标记"])
        }
        .buttonStyle(WordActionStyle(theme: theme, marked: marked, holdProgress: session.markHoldProgress))
        .accessibilityAddTraits(marked ? .isSelected : [])
        .accessibilityIdentifier("wordnet.mark")
    }
}

struct MarkedEnglishText: View {
    let text: String
    let marks: Set<String>
    @Environment(\.colorScheme) private var scheme
    private static let words = try! NSRegularExpression(pattern: #"\b[A-Za-z]+\b"#)

    init(_ text: String, marks: Set<String>) {
        self.text = text
        self.marks = marks
    }

    var body: some View {
        var result = AttributedString(text)
        if !marks.isEmpty {
            let color = WordTheme(isDark: scheme == .dark).markWash
            for match in Self.words.matches(in: text, range: NSRange(text.startIndex..., in: text)) {
                if let range = Range(match.range, in: text), marks.contains(text[range].lowercased()),
                   let marked = Range(range, in: result) {
                    result[marked].backgroundColor = color
                }
            }
        }
        return Text(result)
    }
}
