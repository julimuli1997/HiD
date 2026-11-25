import XCTest
@testable import HidCore

/// Drives the machine the way the app does: time moves only when the test says so, and
/// every effect is captured so a transition can be asserted on behaviour, not on internals.
final class Harness {
    var state = AppState()
    let machine: ConversationMachine

    private(set) var effects: [Effect] = []
    var clock: Date

    init(env: HidRuntimeEnvironment = HidRuntimeEnvironment(), start: Date = Date(timeIntervalSince1970: 1_700_000_000)) {
        self.machine = ConversationMachine(env: env)
        self.clock = start
        state.now = start
    }

    @discardableResult
    func send(_ action: Action) -> [Effect] {
        let produced = machine.reduce(&state, action)
        effects.append(contentsOf: produced)
        return produced
    }

    /// Advance time and deliver the periodic tick (the UI ticks at ≥10 Hz).
    func advance(_ milliseconds: Int) {
        clock = clock.addingTimeInterval(Double(milliseconds) / 1000)
        send(.tick(clock))
    }

    var turnIDs: [TurnID] { state.turns.map(\.id) }

    /// Start a turn with the microphone already granted. Throws instead of crashing so a
    /// missing behaviour produces a readable assertion failure per test.
    @discardableResult
    func startTurn(_ speaker: Speaker) throws -> TurnID {
        state.mic = .granted
        send(.tapTalk(speaker))
        return try XCTUnwrap(state.activeTurnID, "talk tap did not open a turn")
    }

    /// Bring a turn to a completed translation through the normal path.
    @discardableResult
    func completeTurn(_ speaker: Speaker, source: String, target: String) throws -> TurnID {
        let id = try startTurn(speaker)
        send(.partial(String(source.prefix(6))))
        send(.partial(source))
        send(.stopTapped)
        send(.asrFinal(turnID: id, text: source))
        send(.translationSucceeded(turnID: id, text: target))
        return id
    }
}

extension Effect {
    var isTranslationRequest: Bool {
        if case .requestTranslation = self { return true }
        return false
    }

    var isPrepareSpeech: Bool {
        if case .prepareSpeech = self { return true }
        return false
    }

    var gap: SpecGapID? {
        if case .specGap(let id) = self { return id }
        return nil
    }
}
