import GameController
import SwiftUI

enum AppBrand {
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "SpiderWord"
}

@main
struct WordWebApp: App {
    var body: some Scene {
        #if os(macOS)
        Window(Text(verbatim: AppBrand.displayName), id: "study") {
            LibraryLoader()
                .frame(minWidth: 620, minHeight: 460)
        }
        .defaultSize(width: 1100, height: 760)
        .windowResizability(.contentMinSize)
        .commands { StudyCommands() }
        #else
        WindowGroup {
            LibraryLoader()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
        #endif
    }
}

#if os(macOS)
private struct StudyCommands: Commands {
    @FocusedObject private var session: StudySession?

    var body: some Commands {
        CommandGroup(after: .pasteboard) {
            Divider()
            Button("找词…") { session?.performTool(.search) }
                .keyboardShortcut("f")
                .disabled(session?.isExploring != true || session?.ready == true)
            Button("词汇量测试") { session?.openVocabulary() }
                .keyboardShortcut("t")
                .disabled(session?.isExploring != true)
        }
    }
}
#endif

private struct LibraryLoader: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: StudySession?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let session {
                let workspace = StudyWorkspace(session: session, scenePhase: scenePhase)
                #if os(macOS)
                workspace.focusedSceneObject(session)
                #else
                // GamepadInput handles A on press. UIKit must not also activate a button on release.
                if #available(iOS 18.0, *) {
                    workspace.handlesGameControllerEvents(matching: .gamepad)
                } else {
                    LegacyGamepadHost(workspace: workspace)
                }
                #endif
            } else if failed {
                ContentUnavailableView {
                    Label("无法读取离线词库", systemImage: "book.closed")
                } actions: {
                    Button("重新载入") {
                        failed = false
                        attempt += 1
                    }
                }
            } else {
                ProgressView("正在打开 \(AppBrand.displayName)")
            }
        }
        .task(id: attempt) {
            guard session == nil else { return }
            do {
                let library = try await Task.detached(priority: .userInitiated) {
                    try WordLibrary.load()
                }.value
                try Task.checkCancellation()
                session = StudySession(library: library, defaults: studyDefaults)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }

    private var studyDefaults: UserDefaults {
        #if DEBUG
        let environment = ProcessInfo.processInfo.environment
        if let name = environment["SPIDERWORD_TEST_DEFAULTS"], let id = UUID(uuidString: name) {
            let domain = "com.lihao.spiderword.uitest." + id.uuidString
            if let defaults = UserDefaults(suiteName: domain) {
                if environment["SPIDERWORD_RESET_TEST_DEFAULTS"] == "1" {
                    defaults.removePersistentDomain(forName: domain)
                }
                return defaults
            }
        }
        #endif
        return .standard
    }
}

#if os(iOS)
// On iOS 17, a GCEventViewController routes controller input for its child views.
private struct LegacyGamepadHost: UIViewControllerRepresentable {
    let workspace: StudyWorkspace

    func makeCoordinator() -> UIHostingController<StudyWorkspace> {
        UIHostingController(rootView: workspace)
    }

    func makeUIViewController(context: Context) -> GCEventViewController {
        let controller = GCEventViewController()
        controller.controllerUserInteractionEnabled = false
        let host = context.coordinator
        controller.addChild(host)
        host.view.frame = controller.view.bounds
        host.view.autoresizingMask = [.flexibleWidth, .flexibleHeight]
        controller.view.addSubview(host.view)
        host.didMove(toParent: controller)
        return controller
    }

    func updateUIViewController(_ controller: GCEventViewController, context: Context) {
        context.coordinator.rootView = workspace
    }
}
#endif

// AppKit routes SwiftUI key presses during a view update. Queue accepted actions
// in input order so navigation and holds can safely publish their state changes.
@MainActor
func performKeyAction(_ action: @escaping @MainActor () -> Void) -> KeyPress.Result {
    #if os(macOS)
    DispatchQueue.main.async { action() }
    #else
    action()
    #endif
    return .handled
}

private struct StudyWorkspace: View {
    @ObservedObject var session: StudySession
    let scenePhase: ScenePhase
    #if os(macOS)
    @Environment(\.appearsActive) private var windowIsActive
    #endif
    @State private var gamepad = GamepadInput()
    @FocusState private var keyboardFocused: Bool
    @State private var heldArrows: Set<KeyEquivalent> = []
    private var theme: WordTheme { WordTheme(isDark: session.isDark) }
    private var acceptsInput: Bool {
        #if os(macOS)
        scenePhase == .active && windowIsActive
        #else
        scenePhase == .active
        #endif
    }

    var body: some View {
        ZStack {
            GeometryReader { geometry in
                let size = geometry.size
                let gutter = size.width <= 400 ? 10.7 : size.width <= 680 ? 13.3 : min(36, max(16, size.width * 0.03))
                let top = size.height <= 550 ? 8 : min(24, max(14, size.height * 0.025))
                let gap = min(13.6, max(7.2, min(size.width, size.height) * 0.0115))
                let graphPage = session.screen == .graph && session.detail == nil
                VStack(spacing: 0) {
                    WordHeader(session: session)
                        .padding(.bottom, size.height <= 550 || size.width <= 400 ? 2 : 9)
                    if graphPage || session.detail != nil {
                        WordToolbar(session: session, detailSpeechText: session.detail == nil ? nil : session.detailSpeechText)
                            .padding(.bottom, gap)
                    }
                    pageContent(viewport: size)
                }
                .frame(maxWidth: graphPage ? .infinity : 1120, maxHeight: .infinity, alignment: .top)
                .padding(.horizontal, gutter)
                .padding(.top, top)
                .padding(.bottom, size.height <= 400 ? 6 : 14)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
                .overlay {
                    Rectangle().strokeBorder(theme.rule.opacity(0.42))
                        .padding(size.width <= 680 ? 4 : 7)
                        .allowsHitTesting(false)
                        .accessibilityHidden(true)
                }
            }
            .background {
                // Keep shortcut focus outside the controls so only a focused button draws its ring.
                WordPaper(theme: theme)
                    #if os(macOS)
                    .focusable(interactions: .edit)
                    #else
                    .focusable(interactions: .activate)
                    #endif
                    .focusEffectDisabled()
                    .focused($keyboardFocused)
            }
            .allowsHitTesting(!overlayVisible)
            .accessibilityHidden(overlayVisible)
            #if os(macOS)
            .disabled(session.isSearching)
            #else
            .onKeyPress(phases: [.down, .up, .repeat], action: handleKey)
            #endif

            if session.isSearching { WordSearchView(session: session) }
            if session.isShowingTools || session.isShowingCredits { workspaceMenu }
        }
        #if os(macOS)
        .onKeyPress(phases: [.down, .up, .repeat], action: handleKey)
        #endif
        .onAppear { keyboardFocused = true }
        .onChange(of: session.screen) { restoreKeyboard() }
        .onChange(of: session.detail) { restoreKeyboard() }
        .onChange(of: session.isShowingTools) { restoreKeyboard() }
        .onChange(of: session.isShowingCredits) { restoreKeyboard() }
        .onChange(of: session.isSearching) {
            if session.isSearching {
                cancelKeys()
                #if os(macOS)
                keyboardFocused = false
                #endif
            } else { restoreKeyboard() }
        }
        .preferredColorScheme(session.isDark ? .dark : .light)
        .tint(theme.jade)
        .onChange(of: acceptsInput, initial: true) { _, active in
            if active {
                session.refreshVocabularyHistory()
                gamepad.start(session: session)
            } else {
                deactivateWorkspace()
            }
        }
        .onDisappear(perform: deactivateWorkspace)
    }

    private var overlayVisible: Bool {
        session.isSearching || session.isShowingTools || session.isShowingCredits
    }

    private var workspaceMenu: some View {
        ZStack {
            Color.black.opacity(0.28)
                .ignoresSafeArea()
                .onTapGesture { session.handle(.back) }
            VStack(alignment: .leading, spacing: 8) {
                HStack {
                    Text(session.isShowingCredits ? "数据署名" : "工具")
                        .font(WordTheme.chinese(size: 21, relativeTo: .headline))
                        .accessibilityAddTraits(.isHeader)
                    Spacer()
                    Button { session.handle(.back) } label: {
                        WordButtonLabel("关闭", key: "B", theme: theme)
                    }
                    .buttonStyle(WordActionStyle(theme: theme))
                }
                ScrollViewReader { proxy in
                    ScrollView {
                        VStack(alignment: .leading, spacing: 6) {
                            if session.isShowingCredits {
                                ForEach(Array(session.creditLines.enumerated()), id: \.offset) { index, text in
                                    Text(verbatim: String(text)).font(.footnote).textSelection(.enabled).id(index)
                                }
                            } else {
                                ForEach(Array(session.tools.enumerated()), id: \.element) { index, tool in
                                    Button { session.performTool(tool) } label: {
                                        HStack {
                                            Text(tool.rawValue)
                                            Spacer()
                                            if index == session.toolSelection { WordKeyCap("A", theme: theme) }
                                        }
                                        .padding(.horizontal, 12)
                                        .frame(height: 40)
                                        .background(index == session.toolSelection ? theme.selection : theme.card,
                                                    in: RoundedRectangle(cornerRadius: 5))
                                        .contentShape(Rectangle())
                                    }
                                    .buttonStyle(.plain)
                                    .accessibilityIdentifier("wordnet.tools." + String(describing: tool))
                                    .id(index)
                                }
                            }
                        }
                    }
                    .scrollBounceBehavior(.basedOnSize)
                    .onChange(of: session.toolSelection) { _, index in proxy.scrollTo(index) }
                }
            }
            .padding(16)
            .frame(maxWidth: 440)
            .frame(maxHeight: session.isShowingCredits ? 500 : CGFloat(session.tools.count) * 46 + 78)
            .background(theme.paper, in: RoundedRectangle(cornerRadius: 9))
            .overlay { RoundedRectangle(cornerRadius: 9).strokeBorder(theme.rule) }
            .padding(16)
            .foregroundStyle(theme.ink)
            .accessibilityAddTraits(.isModal)
        }
    }

    @ViewBuilder
    private func pageContent(viewport: CGSize) -> some View {
        Group {
            if let node = session.detail {
                WordDetailView(session: session, node: node, selection: $session.detailSelection)
            } else {
                switch session.screen {
                case .graph: ExplorerView(session: session, viewportSize: viewport)
                case .trail: StudyTrailView(session: session)
                case .quiz: WordQuizView(session: session)
                case .vocabulary:
                    if let test = session.vocabulary { VocabularyTestView(session: session, test: test) }
                case .vocabularyHistory: VocabularyHistoryView(session: session)
                }
            }
        }
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)
    }

    private func cancelKeys() {
        heldArrows = []
        session.cancelAdvanceHold(from: .keyboard)
        session.cancelAdvanceHold(from: .homeKey)
        session.cancelAdvanceHold(from: .markKey)
    }

    private func deactivateWorkspace() {
        gamepad.stop()
        cancelKeys()
        session.stopSpeech()
    }

    private func restoreKeyboard() {
        cancelKeys()
        keyboardFocused = true
    }

    private func handleKey(_ key: KeyPress) -> KeyPress.Result {
        guard !session.isSearching,
              key.modifiers.intersection([.command, .control, .option]).isEmpty else { return .ignored }
        if session.isShowingTools || session.isShowingCredits {
            guard key.phase == .down else { return .ignored }
            switch key.key {
            case .escape: return performKeyAction { session.handle(.back) }
            case .return: return performKeyAction { session.handle(.confirm) }
            case .upArrow: return performKeyAction { session.handle(.move(0, -1)) }
            case .downArrow: return performKeyAction { session.handle(.move(0, 1)) }
            default: return .ignored
            }
        }
        let letter = key.characters.lowercased()
        let holdInput: AdvanceInput?
        switch (letter, key.key) {
        case ("m", _): holdInput = .markKey
        case ("y", _): holdInput = .keyboard
        case (_, .home): holdInput = .homeKey
        default: holdInput = nil
        }
        if let holdInput, holdInput != .homeKey || key.phase == .up || (session.isExploring && !session.ready) {
            return performKeyAction {
                if key.phase == .down { session.beginAdvanceHold(from: holdInput) }
                if key.phase == .up { session.cancelAdvanceHold(from: holdInput) }
            }
        }
        if key.phase == .up {
            // Only arrow releases affect workspace state. Keep native release handling.
            if Self.arrowVectors[key.key] != nil { _ = performKeyAction { heldArrows.remove(key.key) } }
            return .ignored
        }
        if let node = session.detail {
            guard key.phase == .down else { return .ignored }
            switch key.key {
            case .leftArrow: return performKeyAction { session.detailSelection.selectCategory(.examples) }
            case .upArrow: return performKeyAction { session.detailSelection.selectCategory(.family) }
            case .rightArrow: return performKeyAction { session.detailSelection.selectCategory(.origin) }
            case .downArrow: return performKeyAction { session.detailSelection.selectCategory(.pronunciation) }
            case .pageUp: return performKeyAction { session.detailSelection.moveEntry(-1, for: node, in: session.library) }
            case .pageDown: return performKeyAction { session.detailSelection.moveEntry(1, for: node, in: session.library) }
            case .escape: return performKeyAction { session.detail = nil }
            default:
                switch letter {
                case "d": return performKeyAction { session.detail = nil }
                case "a" where session.screen == .vocabulary: return performKeyAction { session.detail = nil }
                case "r": return performKeyAction { session.speak(session.detailSpeechText) }
                case "x": return performKeyAction { session.showChinese.toggle() }
                default: return .ignored
                }
            }
        }
        if let (x, y) = Self.arrowVectors[key.key] {
            return performKeyAction {
                if session.screen == .graph {
                    heldArrows.insert(key.key)
                    var dx = 0, dy = 0
                    for arrow in heldArrows {
                        dx += Self.arrowVectors[arrow]?.0 ?? 0
                        dy += Self.arrowVectors[arrow]?.1 ?? 0
                    }
                    session.handle(.move(dx, dy))
                } else if session.screen == .quiz && session.quiz?.isSubmitted != true {
                    session.handle(.choice(x, y))
                } else {
                    session.handle(.move(x, y))
                }
            }
        }
        guard key.phase == .down else { return .ignored }
        if session.vocabulary != nil {
            if key.key == .escape {
                return performKeyAction {
                    if session.screen == .vocabularyHistory { session.toggleVocabularyHistory() }
                    else { session.exitVocabulary() }
                }
            }
            if letter == "h" { return performKeyAction { session.toggleVocabularyHistory() } }
            if key.key == .return || letter == "a" { return performKeyAction { session.handle(.confirm) } }
            if letter == "b" { return performKeyAction { session.handle(.back) } }
            if session.screen == .vocabulary, session.vocabulary?.phase != .result {
                switch letter {
                case "q": return performKeyAction { session.handle(.clear) }
                case "e": return performKeyAction { session.handle(.fill) }
                default: return .ignored
                }
            }
        }
        if key.modifiers.contains(.numericPad), session.isExploring {
            let keypadSlots = ["8": 0, "2": 1, "4": 2, "6": 3, "7": 4, "9": 5, "3": 6, "1": 7]
            if let slot = keypadSlots[letter] {
                return performKeyAction {
                    if !session.ready, session.edges[slot] != nil { session.selection = slot }
                }
            }
        }
        switch key.key {
        case .return:
            return performKeyAction {
                if session.screen == .trail || (session.screen == .quiz && session.quiz?.isSubmitted == true) {
                    session.handle(.advance)
                } else { session.handle(session.screen == .quiz ? .fill : .confirm) }
            }
        case .escape where session.isExploring: return performKeyAction { session.back() }
        case .delete, .deleteForward:
            if session.screen == .quiz { return performKeyAction { session.handle(.clear) } }
            if session.isExploring && key.key == .delete { return performKeyAction { session.back() } }
            return .ignored
        case .pageUp where session.screen == .quiz: return performKeyAction { session.quiz?.moveQuestion(-1) }
        case .pageDown where session.screen == .quiz: return performKeyAction { session.quiz?.moveQuestion(1) }
        default:
            switch letter {
            case "/" where session.isExploring && !session.ready: return performKeyAction { session.isSearching = true }
            case "v" where session.isExploring: return performKeyAction { session.openVocabulary() }
            case "d" where session.screen != .quiz || session.quiz?.isSubmitted == true:
                return performKeyAction {
                    if session.isExploring { session.detail = DetailWord(session.current) }
                    else { session.handle(.confirm) }
                }
            case "x": return performKeyAction { session.handle(.toggleChinese) }
            case "r": return performKeyAction { session.handle(.speak) }
            case "q", "e":
                guard session.screen != .trail else { return .ignored }
                return performKeyAction {
                    if session.isExploring { session.setDirection(letter == "q" ? .incoming : .outgoing) }
                    else { session.quiz?.moveQuestion(letter == "q" ? -1 : 1) }
                }
            default: return .ignored
            }
        }
    }

    private static let arrowVectors: [KeyEquivalent: (Int, Int)] = [
        .upArrow: (0, -1), .downArrow: (0, 1), .leftArrow: (-1, 0), .rightArrow: (1, 0)
    ]
}
