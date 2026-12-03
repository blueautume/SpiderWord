import Combine
import GameController

@MainActor
final class GamepadInput {
    private static let stickNeutral = 0.25
    private static let stickEngage = 0.65
    private static let graphHoverEngage = 0.40
    private static let triggerNeutral: Float = 0.10
    private static let triggerEngage: Float = 0.23

    private weak var session: StudySession?
    private var controller: GCController?
    private var profile: GCExtendedGamepad?
    private var connectionObserver: AnyCancellable?
    private var contextObserver: AnyCancellable?
    private var previous: Snapshot?
    private var context: Context?
    private var leftArmed = false
    private var rightArmed = false
    private var triggerArmed = false
    private var hover = Movement.neutral
    private var repeating = Movement.neutral
    private var repeatTask: Task<Void, Never>?

    func start(session: StudySession) {
        guard self.session !== session else { return }
        stop()
        self.session = session
        let center = NotificationCenter.default
        connectionObserver = Publishers.Merge(
            center.publisher(for: .GCControllerDidConnect),
            center.publisher(for: .GCControllerDidDisconnect)
        )
        .receive(on: DispatchQueue.main)
        .sink { [weak self] _ in self?.refreshController() }
        observeContext(of: session)
        refreshController()
    }

    func stop() {
        connectionObserver?.cancel()
        connectionObserver = nil
        contextObserver?.cancel()
        contextObserver = nil
        detachController()
        session = nil
    }

    private func observeContext(of session: StudySession) {
        func changes<Value>(_ publisher: Published<Value>.Publisher) -> AnyPublisher<Void, Never> {
            publisher.dropFirst().map { _ in () }.eraseToAnyPublisher()
        }
        let quizPhaseChanges = session.$quiz.map { quiz in
            guard let quiz else { return Empty<Void, Never>().eraseToAnyPublisher() }
            return changes(quiz.$score)
        }.switchToLatest().eraseToAnyPublisher()
        contextObserver = Publishers.MergeMany([
            changes(session.$screen), changes(session.$current), changes(session.$direction), changes(session.$ready),
            changes(session.$detailID), changes(session.$isSearching), changes(session.$isShowingSources),
            changes(session.$quiz), quizPhaseChanges
        ]).sink { [weak self] in self?.invalidateContext() }
    }

    private func invalidateContext() {
        context = nil
        session?.cancelAdvanceHold(from: .gamepad)
        stopRepeat()
        if hover != .neutral { session?.selection = nil }
        hover = .neutral
    }

    private func refreshController() {
        guard let session else { return }
        let controllers = GCController.controllers()
        if let controller, controllers.contains(where: { $0 === controller }) { return }

        detachController()
        guard let next = controllers.first(where: { $0.extendedGamepad != nil }),
              let gamepad = next.extendedGamepad else { return }

        let snapshot = Snapshot(gamepad)
        controller = next
        profile = gamepad
        previous = snapshot
        resetMotion(from: snapshot, in: Context(session))
        triggerArmed = snapshot.trigger <= Self.triggerNeutral
        session.connected = true

        next.handlerQueue = .main
        gamepad.valueChangedHandler = { [weak self] gamepad, _ in
            MainActor.assumeIsolated {
                self?.receive(gamepad)
            }
        }
    }

    private func detachController() {
        profile?.valueChangedHandler = nil
        profile = nil
        controller = nil
        previous = nil
        triggerArmed = false
        invalidateContext()
        if let session, session.connected { session.connected = false }
    }

    private func receive(_ gamepad: GCExtendedGamepad) {
        guard profile === gamepad, let session, let last = previous else { return }
        let input = Snapshot(gamepad)
        previous = input
        let context = Context(session)
        // A held stick must return to center before it can act in a different screen or graph.
        if context != self.context {
            resetMotion(from: last, in: context)
        }

        if input.trigger <= Self.triggerNeutral { triggerArmed = true }
        let speak = triggerArmed && input.trigger >= Self.triggerEngage
        if speak { triggerArmed = false }
        if !input.y { session.cancelAdvanceHold(from: .gamepad) }

        if input.b && !last.b {
            session.cancelAdvanceHold(from: .gamepad)
            session.handle(.back)
            return
        }
        if input.y && !last.y && context.canAdvance {
            session.beginAdvanceHold(from: .gamepad)
            return
        }

        let up = input.up && !last.up
        let down = input.down && !last.down
        let verticalStep = (down ? 1 : 0) - (up ? 1 : 0)
        if verticalStep != 0 {
            switch context {
            case .search: session.handle(.move(0, verticalStep))
            case .inactive, .sources: break
            default: session.changeRate(-verticalStep)
            }
        }

        if input.x && !last.x { session.handle(.toggleChinese) }
        if input.leftShoulder && !last.leftShoulder {
            session.handle(.clear)
            if context != Context(session) { return }
        }

        updateLeft(input, in: context, session: session)
        if updateRight(input.right, in: context, session: session) { return }

        if input.a && !last.a {
            if context.isOpenGraph && hover == .neutral { session.selection = nil }
            session.handle(.confirm)
        }
        else if input.rightShoulder && !last.rightShoulder { session.handle(.fill) }
        else if speak { session.handle(.speak) }
    }

    private func resetMotion(from input: Snapshot, in context: Context) {
        invalidateContext()
        self.context = context
        leftArmed = input.leftMagnitude(in: context) <= Self.stickNeutral && input.horizontalDPad == 0
        rightArmed = input.right.magnitude <= Self.stickNeutral
    }

    private func updateLeft(_ input: Snapshot, in context: Context, session: StudySession) {
        let magnitude = input.leftMagnitude(in: context)
        if magnitude <= Self.stickNeutral && input.horizontalDPad == 0 {
            leftArmed = true
            stopRepeat()
        }
        guard leftArmed || repeating != .neutral else { return }

        if context.isOpenGraph {
            updateHover(input, session: session)
            return
        }
        guard context.acceptsLeftMovement else { return }
        let move = input.left.dominant(verticalOnly: context.isVerticalOnly)
        if repeating != .neutral && move != repeating { stopRepeat() }
        guard leftArmed, magnitude >= Self.stickEngage else { return }
        leftArmed = false
        session.handle(.move(move.x, move.y))
        if move.y != 0 || context == .trail { beginRepeat(move, in: context) }
    }

    private func updateHover(_ input: Snapshot, session: StudySession) {
        let next: Movement
        if input.horizontalDPad != 0 {
            next = Movement(x: input.horizontalDPad, y: 0)
        } else {
            let threshold = hover == .neutral ? Self.graphHoverEngage : Self.stickNeutral
            next = input.left.magnitude > threshold ? input.left.compass(stabilizing: hover) : .neutral
        }
        guard next != hover else { return }
        hover = next
        session.handle(.move(next.x, next.y))
    }

    private func updateRight(_ stick: Stick, in context: Context, session: StudySession) -> Bool {
        if stick.magnitude <= Self.stickNeutral { rightArmed = true }
        guard rightArmed, stick.magnitude >= Self.stickEngage else { return false }
        rightArmed = false
        if context.isOpenGraph {
            let move = stick.compass()
            session.handle(.choice(move.x, move.y))
            return true
        }
        if context.isQuizQuestion {
            let move = stick.dominant()
            session.handle(.choice(move.x, move.y))
        }
        return false
    }

    private func beginRepeat(_ direction: Movement, in context: Context) {
        stopRepeat()
        repeating = direction
        repeatTask = Task { [weak self] in
            do {
                try await Task.sleep(for: .milliseconds(340))
                while self?.repeatIfCurrent(direction, in: context) == true {
                    try await Task.sleep(for: .milliseconds(260))
                }
            } catch {}
        }
    }

    private func repeatIfCurrent(_ direction: Movement, in context: Context) -> Bool {
        guard !Task.isCancelled, let session, Context(session) == context else {
            repeating = .neutral
            return false
        }
        session.handle(.move(direction.x, direction.y))
        return true
    }

    private func stopRepeat() {
        repeatTask?.cancel()
        repeatTask = nil
        repeating = .neutral
    }
}

private extension GamepadInput {
    enum Context: Equatable {
        case graph(Int, WordDirection, ready: Bool)
        case search, trail, sources, inactive
        case details(Int, canReview: Bool)
        case quiz(ObjectIdentifier, submitted: Bool)

        @MainActor
        init(_ session: StudySession) {
            if session.isShowingSources { self = .sources }
            else if session.isSearching { self = .search }
            else if let id = session.detailID {
                self = .details(id, canReview: session.screen == .graph && session.ready)
            } else {
                switch session.screen {
                case .graph: self = .graph(session.current.id, session.direction, ready: session.ready)
                case .trail: self = .trail
                case .quiz:
                    if let quiz = session.quiz { self = .quiz(ObjectIdentifier(quiz), submitted: quiz.isSubmitted) }
                    else { self = .inactive }
                }
            }
        }

        var isOpenGraph: Bool {
            if case .graph(_, _, false) = self { return true }
            return false
        }

        var isQuizQuestion: Bool {
            if case .quiz(_, false) = self { return true }
            return false
        }

        var canAdvance: Bool {
            switch self {
            case .graph, .details(_, true), .trail, .quiz: true
            default: false
            }
        }

        var acceptsLeftMovement: Bool {
            switch self {
            case .details, .trail, .quiz: true
            default: false
            }
        }

        var isVerticalOnly: Bool {
            switch self {
            case .search, .quiz: true
            default: false
            }
        }
    }

    struct Movement: Equatable {
        static let neutral = Movement(x: 0, y: 0)
        static let compass = [
            Movement(x: 0, y: -1), Movement(x: 1, y: -1), Movement(x: 1, y: 0), Movement(x: 1, y: 1),
            Movement(x: 0, y: 1), Movement(x: -1, y: 1), Movement(x: -1, y: 0), Movement(x: -1, y: -1)
        ]

        let x: Int
        let y: Int
    }

    struct Stick {
        let x: Double
        let y: Double

        init(_ input: GCControllerDirectionPad) {
            x = Double(input.xAxis.value)
            y = -Double(input.yAxis.value)
        }

        var magnitude: Double { hypot(x, y) }

        func compass(stabilizing previous: Movement = .neutral) -> Movement {
            let heading = atan2(x, -y)
            let sectorWidth = Double.pi / 4
            if previous != .neutral {
                let previousHeading = atan2(Double(previous.x), -Double(previous.y))
                let delta = heading - previousHeading
                if abs(atan2(sin(delta), cos(delta))) < sectorWidth * 0.60 { return previous }
            }
            let index = (Int((heading / sectorWidth).rounded()) + 8) % 8
            return Movement.compass[index]
        }

        func dominant(verticalOnly: Bool = false) -> Movement {
            if verticalOnly || abs(y) >= abs(x) {
                return Movement(x: 0, y: y < 0 ? -1 : (y > 0 ? 1 : 0))
            }
            return Movement(x: x < 0 ? -1 : 1, y: 0)
        }
    }

    struct Snapshot {
        let a: Bool
        let b: Bool
        let x: Bool
        let y: Bool
        let up: Bool
        let down: Bool
        let horizontalDPad: Int
        let leftShoulder: Bool
        let rightShoulder: Bool
        let left: Stick
        let right: Stick
        let trigger: Float

        init(_ gamepad: GCExtendedGamepad) {
            a = gamepad.buttonA.isPressed
            b = gamepad.buttonB.isPressed
            x = gamepad.buttonX.isPressed
            y = gamepad.buttonY.isPressed
            up = gamepad.dpad.up.isPressed
            down = gamepad.dpad.down.isPressed
            horizontalDPad = (gamepad.dpad.right.isPressed ? 1 : 0) - (gamepad.dpad.left.isPressed ? 1 : 0)
            leftShoulder = gamepad.leftShoulder.isPressed
            rightShoulder = gamepad.rightShoulder.isPressed
            left = Stick(gamepad.leftThumbstick)
            right = Stick(gamepad.rightThumbstick)
            trigger = gamepad.rightTrigger.value
        }

        func leftMagnitude(in context: Context) -> Double {
            context.isVerticalOnly ? abs(left.y) : left.magnitude
        }
    }
}
