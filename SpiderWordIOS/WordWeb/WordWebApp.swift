import GameController
import SwiftUI

enum AppBrand {
    static let displayName = Bundle.main.object(forInfoDictionaryKey: "CFBundleDisplayName") as? String ?? "SpiderWord"
}

@main
struct WordWebApp: App {
    var body: some Scene {
        WindowGroup {
            LibraryLoader()
                .statusBarHidden(true)
                .persistentSystemOverlays(.hidden)
        }
    }
}

private struct LibraryLoader: View {
    @Environment(\.scenePhase) private var scenePhase
    @State private var session: StudySession?
    @State private var failed = false
    @State private var attempt = 0

    var body: some View {
        Group {
            if let session {
                let workspace = StudyWorkspace(session: session, scenePhase: scenePhase)
                // GamepadInput handles A on press. UIKit must not also activate a button on release.
                if #available(iOS 18.0, *) {
                    workspace.handlesGameControllerEvents(matching: .gamepad)
                } else {
                    LegacyGamepadHost(workspace: workspace)
                }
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
                session = StudySession(library: library)
            } catch {
                if !Task.isCancelled { failed = true }
            }
        }
    }
}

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

private struct StudyWorkspace: View {
    @ObservedObject var session: StudySession
    let scenePhase: ScenePhase
    @State private var gamepad = GamepadInput()
    @FocusState private var keyboardFocused: Bool
    @State private var heldArrows: Set<KeyEquivalent> = []
    private var theme: WordTheme { WordTheme(isDark: session.isDark) }

    var body: some View {
        ZStack {
            GeometryReader { geometry in
                let size = geometry.size
                let gutter = size.width <= 400 ? 10.7 : size.width <= 680 ? 13.3 : min(36, max(16, size.width * 0.03))
                let top = size.height <= 550 ? 8 : min(24, max(14, size.height * 0.025))
                let gap = min(13.6, max(7.2, min(size.width, size.height) * 0.0115))
                let graphPage = session.screen == .graph && session.detailID == nil
                VStack(spacing: 0) {
                    WordHeader(session: session)
                        .padding(.bottom, size.height <= 550 || size.width <= 400 ? 2 : 9)
                    if graphPage || session.detailID != nil {
                        WordToolbar(session: session, detailSpeechText: session.detailID == nil ? nil : session.detailSpeechText)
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
                    .focusable(interactions: .activate)
                    .focusEffectDisabled()
                    .focused($keyboardFocused)
            }
            .allowsHitTesting(!overlayVisible)
            .accessibilityHidden(overlayVisible)
            .onKeyPress(phases: [.down, .up, .repeat], action: handleKey)

            if session.isSearching { WordSearchView(session: session) }
            if session.isShowingTools || session.isShowingCredits { workspaceMenu }
        }
        .onAppear { keyboardFocused = true }
        .onChange(of: session.screen) { restoreKeyboard() }
        .onChange(of: session.detailID) { restoreKeyboard() }
        .onChange(of: session.isShowingTools) { restoreKeyboard() }
        .onChange(of: session.isShowingCredits) { restoreKeyboard() }
        .onChange(of: session.isSearching) {
            if session.isSearching { cancelKeys() } else { restoreKeyboard() }
        }
        .preferredColorScheme(session.isDark ? .dark : .light)
        .tint(theme.jade)
        .onChange(of: scenePhase, initial: true) { _, phase in
            if phase == .active {
                gamepad.start(session: session)
            } else {
                gamepad.stop()
                cancelKeys()
                session.stopSpeech()
            }
        }
        .onDisappear {
            gamepad.stop()
            cancelKeys()
        }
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
            if let node = session.detailID.flatMap(session.library.node) {
                WordDetailView(session: session, node: node, selection: $session.detailSelection)
            } else {
                switch session.screen {
                case .graph: ExplorerView(session: session, viewportSize: viewport)
                case .trail: StudyTrailView(session: session)
                case .quiz: WordQuizView(session: session)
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
            case .escape: session.handle(.back)
            case .return: session.handle(.confirm)
            case .upArrow: session.handle(.move(0, -1))
            case .downArrow: session.handle(.move(0, 1))
            default: return .ignored
            }
            return .handled
        }
        let letter = key.characters.lowercased()
        if letter == "m" {
            if key.phase == .down { session.beginAdvanceHold(from: .markKey) }
            if key.phase == .up { session.cancelAdvanceHold(from: .markKey) }
            return .handled
        }
        let holdInput: AdvanceInput? = letter == "y" ? .keyboard : (key.key == .home ? .homeKey : nil)
        if key.phase == .up {
            heldArrows.remove(key.key)
            if let holdInput {
                session.cancelAdvanceHold(from: holdInput)
                return .handled
            }
            return .ignored
        }
        if let holdInput, holdInput == .keyboard || (session.isExploring && !session.ready) {
            if key.phase == .down { session.beginAdvanceHold(from: holdInput) }
            return .handled
        }
        if let node = session.detailID.flatMap(session.library.node) {
            guard key.phase == .down else { return .ignored }
            switch key.key {
            case .leftArrow: session.detailSelection.selectCategory(.examples)
            case .upArrow: session.detailSelection.selectCategory(.family)
            case .rightArrow: session.detailSelection.selectCategory(.origin)
            case .downArrow: session.detailSelection.selectCategory(.pronunciation)
            case .pageUp: session.detailSelection.moveEntry(-1, for: node, in: session.library)
            case .pageDown: session.detailSelection.moveEntry(1, for: node, in: session.library)
            case .escape: session.detailID = nil
            default:
                switch letter {
                case "d": session.detailID = nil
                case "r": session.speak(session.detailSpeechText)
                case "x": session.showChinese.toggle()
                default: return .ignored
                }
            }
            return .handled
        }
        let vectors: [KeyEquivalent: (Int, Int)] = [.upArrow: (0, -1), .downArrow: (0, 1),
                                                    .leftArrow: (-1, 0), .rightArrow: (1, 0)]
        if let (x, y) = vectors[key.key] {
            if session.screen == .graph {
                heldArrows.insert(key.key)
                var dx = 0, dy = 0
                for arrow in heldArrows {
                    dx += vectors[arrow]?.0 ?? 0
                    dy += vectors[arrow]?.1 ?? 0
                }
                session.handle(.move(dx, dy))
            } else if session.screen == .quiz && session.quiz?.isSubmitted != true {
                session.handle(.choice(x, y))
            } else {
                session.handle(.move(x, y))
            }
            return .handled
        }
        guard key.phase == .down else { return .ignored }
        if key.modifiers.contains(.numericPad), session.isExploring {
            let keypadSlots = ["8": 0, "2": 1, "4": 2, "6": 3, "7": 4, "9": 5, "3": 6, "1": 7]
            if let slot = keypadSlots[letter] {
                if !session.ready, session.edges[slot] != nil { session.selection = slot }
                return .handled
            }
        }
        switch key.key {
        case .return:
            if session.screen == .trail || (session.screen == .quiz && session.quiz?.isSubmitted == true) {
                session.handle(.advance)
            } else { session.handle(session.screen == .quiz ? .fill : .confirm) }
        case .escape where session.isExploring: session.back()
        case .delete, .deleteForward:
            if session.screen == .quiz { session.handle(.clear) }
            else if session.isExploring && key.key == .delete { session.back() }
            else { return .ignored }
        case .pageUp where session.screen == .quiz: session.quiz?.moveQuestion(-1)
        case .pageDown where session.screen == .quiz: session.quiz?.moveQuestion(1)
        default:
            switch letter {
            case "/" where session.isExploring && !session.ready: session.isSearching = true
            case "d" where session.screen != .quiz || session.quiz?.isSubmitted == true:
                if session.isExploring { session.detailID = session.current.id }
                else { session.handle(.confirm) }
            case "x": session.handle(.toggleChinese)
            case "r": session.handle(.speak)
            case "q", "e":
                guard session.screen != .trail else { return .ignored }
                if session.isExploring { session.setDirection(letter == "q" ? .incoming : .outgoing) }
                else { session.quiz?.moveQuestion(letter == "q" ? -1 : 1) }
            default: return .ignored
            }
        }
        return .handled
    }
}
